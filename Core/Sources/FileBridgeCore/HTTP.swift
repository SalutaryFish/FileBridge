import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct HTTPRequest: Sendable {
    var method: String
    var path: String
    var headers: [String: String] // names in lower case
    var body: Data
    var query: [String: String] = [:]

    /// "a=1&b=x%20y" as names and values.
    static func query(_ s: Substring) -> [String: String] {
        var out: [String: String] = [:]
        for pair in s.split(separator: "&") {
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map {
                $0.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? ""
            }
            out[kv[0]] = kv.count > 1 ? kv[1] : ""
        }
        return out
    }
}

struct HTTPResponse: Sendable {
    var status: Int
    var headers: [String: String] = [:]
    var body = Data()

    static func json(_ status: Int, _ v: JSONValue, _ headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(status: status, headers: headers.merging(["Content-Type": "application/json"]) { $1 }, body: v.data)
    }
    /// One request per connection keeps the server simple and leaves nothing open when the app closes.
    var data: Data {
        let words = [200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
                     405: "Method Not Allowed", 413: "Content Too Large", 429: "Too Many Requests"]
        var h = headers
        h["Content-Length"] = "\(body.count)"
        h["Connection"] = "close"
        h["Cache-Control"] = "no-store"
        h["X-Content-Type-Options"] = "nosniff"
        let head = h.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)\r\n" }.joined()
        return Data("HTTP/1.1 \(status) \(words[status] ?? "Status")\r\n\(head)\r\n".utf8) + body
    }
}

/// Reads one request from bytes as they arrive.
struct HTTPParser {
    struct Bad: Error { var status: Int }
    private var buffer = Data()
    private var head: HTTPRequest?
    var limit = 8_000_000
    /// For Linux inside the app, which sends whole files. Room for the largest upload and its wrapping.
    static let localLimit = 104_000_000

    /// Nil until the whole request is here.
    mutating func push(_ d: Data) throws -> HTTPRequest? {
        buffer.append(d)
        if head == nil {
            guard let end = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if buffer.count > 32_768 { throw Bad(status: 400) }
                return nil
            }
            guard let text = String(data: buffer[buffer.startIndex..<end.lowerBound], encoding: .utf8) else { throw Bad(status: 400) }
            var lines = text.components(separatedBy: "\r\n")
            let first = lines.removeFirst().split(separator: " ")
            guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/") else { throw Bad(status: 400) }
            var h: [String: String] = [:]
            for l in lines {
                guard let c = l.firstIndex(of: ":"), c != l.startIndex else { throw Bad(status: 400) }
                let k = l[..<c].lowercased()
                // Two lengths, or a length and chunks, is how requests get smuggled.
                if h[k] != nil, k == "content-length" || k == "authorization" || k == "transfer-encoding" { throw Bad(status: 400) }
                h[k] = l[l.index(after: c)...].trimmingCharacters(in: .whitespaces)
            }
            if h["content-length"] != nil, h["transfer-encoding"] != nil { throw Bad(status: 400) }
            let target = first[1].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            head = HTTPRequest(method: String(first[0]), path: String(target[0]), headers: h, body: Data(),
                               query: target.count > 1 ? HTTPRequest.query(target[1]) : [:])
            buffer = Data(buffer[end.upperBound...])
        }
        guard var r = head else { return nil }
        if let te = r.headers["transfer-encoding"] {
            guard te.lowercased() == "chunked" else { throw Bad(status: 400) }
            guard let body = try chunks() else { return nil }
            r.body = body
            return r
        }
        let want: Int
        if let l = r.headers["content-length"] {
            guard let n = Int(l), n >= 0, l.allSatisfy(\.isNumber) else { throw Bad(status: 400) }
            want = n
        } else { want = 0 }
        if want > limit { throw Bad(status: 413) }
        guard buffer.count >= want else { return nil }
        r.body = Data(buffer.prefix(want))
        return r
    }

    private func chunks() throws -> Data? {
        if buffer.count > limit + 100_000 { throw Bad(status: 413) }
        var out = Data(), at = buffer.startIndex
        let nl = Data("\r\n".utf8)
        while true {
            guard let e = buffer.range(of: nl, in: at..<buffer.endIndex) else { return nil }
            let size = String(decoding: buffer[at..<e.lowerBound], as: UTF8.self).split(separator: ";").first.map(String.init) ?? ""
            guard let n = Int(size.trimmingCharacters(in: .whitespaces), radix: 16), n >= 0, n <= limit else { throw Bad(status: 400) }
            if n == 0 { return buffer.range(of: nl, in: e.upperBound..<buffer.endIndex) == nil ? nil : out }
            guard buffer.endIndex - e.upperBound >= n + 2 else { return nil }
            out.append(buffer[e.upperBound..<(e.upperBound + n)])
            if out.count > limit { throw Bad(status: 413) }
            at = e.upperBound + n + 2
        }
    }
}

/// Where other devices can find this one.
struct LocalAddress: Hashable, Sendable {
    enum Kind: Int, Sendable { case wifi, vpn, hotspot }
    var kind: Kind
    var ip: String

    static func all() -> [LocalAddress] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var out: [LocalAddress] = [], p = list
        while let i = p?.pointee {
            p = i.ifa_next
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: 64)
            guard getnameinfo(a, socklen_t(MemoryLayout<sockaddr_in>.size), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            if let k = kind(String(cString: i.ifa_name), String(cString: host)) { out.append(.init(kind: k, ip: String(cString: host))) }
        }
        return Array(Set(out)).sorted { ($0.kind.rawValue, $0.ip) < ($1.kind.rawValue, $1.ip) }
    }
    static func kind(_ name: String, _ ip: String) -> Kind? {
        if ip.hasPrefix("127.") || ip.hasPrefix("169.254.") { return nil }
        if name.hasPrefix("en") { return .wifi }
        if name.hasPrefix("bridge") { return .hotspot }
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("tailscale") { return .vpn }
        return nil // Mobile data and system links cannot be reached from a computer.
    }
}
