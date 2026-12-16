import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct HTTPReply: Sendable {
    var status: Int
    var headers: [String: String]
    var body: AsyncThrowingStream<Data, Error>
}

protocol Transport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPReply
}

extension Transport {
    func data(_ request: URLRequest) async throws -> (status: Int, data: Data, headers: [String: String]) {
        let r = try await send(request)
        var all = Data()
        for try await d in r.body { all.append(d) }
        try Task.checkCancellation() // a cancelled stream ends quietly, so a half reply must not pass as whole
        return (r.status, all, r.headers)
    }
}

/// Streams a response as it arrives. Keeps nothing on disk and sends no cookies.
final class WebTransport: NSObject, Transport, URLSessionDataDelegate, @unchecked Sendable {
    private struct Job {
        var start: CheckedContinuation<HTTPReply, Error>?
        var body: AsyncThrowingStream<Data, Error>.Continuation
        var stream: AsyncThrowingStream<Data, Error>
    }
    private let lock = NSLock()
    private var jobs: [Int: Job] = [:]
    private var session: URLSession!

    override init() {
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.urlCache = nil
        session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { k in
                let (stream, body) = AsyncThrowingStream<Data, Error>.makeStream()
                body.onTermination = { _ in task.cancel() }
                lock.withLock { jobs[task.taskIdentifier] = Job(start: k, body: body, stream: stream) }
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let http = response as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (k, v) in http?.allHeaderFields ?? [:] { headers["\(k)".lowercased()] = "\(v)" }
        let job = lock.withLock { () -> Job? in
            let j = jobs[dataTask.taskIdentifier]
            jobs[dataTask.taskIdentifier]?.start = nil
            return j
        }
        if let job { job.start?.resume(returning: HTTPReply(status: http?.statusCode ?? 0, headers: headers, body: job.stream)) }
        completionHandler(.allow)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        _ = lock.withLock { jobs[dataTask.taskIdentifier] }?.body.yield(data)
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let job = lock.withLock({ jobs.removeValue(forKey: task.taskIdentifier) }) else { return }
        job.start?.resume(throwing: error ?? URLError(.badServerResponse))
        job.body.finish(throwing: error)
    }
    /// A redirect could carry a key to another server, so none are followed.
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}

/// Splits a byte stream into server-sent events and returns each one's JSON.
struct EventReader {
    private var line: [UInt8] = []
    private var data = ""

    mutating func push(_ bytes: Data) -> [JSONValue] {
        var out: [JSONValue] = []
        for b in bytes {
            if b != 10 { line.append(b); continue }
            if line.last == 13 { line.removeLast() }
            let s = String(decoding: line, as: UTF8.self)
            line.removeAll(keepingCapacity: true)
            if s.isEmpty {
                if !data.isEmpty, let j = JSONValue.parse(data) { out.append(j) }
                data = ""
            } else if s.hasPrefix("data:") {
                let v = s.dropFirst(5)
                data += (data.isEmpty ? "" : "\n") + (v.first == " " ? v.dropFirst() : v)
            }
        }
        return out
    }
    /// Some servers leave off the blank line after the last event.
    mutating func end() -> [JSONValue] { push(Data("\n\n".utf8)) }
}
