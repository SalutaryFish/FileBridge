import XCTest
#if canImport(Glibc)
import Glibc
@testable import FileBridgeCore

/// Runs the real `fb` script from App/Linux/LinuxFiles.swift, under BusyBox as in Alpine, against the
/// real Bridge. Needs busybox and curl on PATH, and skips without them.
final class LinuxCommandTests: XCTestCase {
    var base: URL!, place: URL!, home: URL!, gate: Gate!, bridge: Bridge!, code = "", port: UInt16 = 0, sock: Int32 = -1

    static func which(_ n: String) -> String? {
        (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/\(n)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    /// The script as Linux gets it: Swift takes the indentation off and fills in the one name.
    static func script(_ path: String) throws -> String {
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../App/Linux/LinuxFiles.swift")
        let t = try String(contentsOf: src, encoding: .utf8)
        let from = try XCTUnwrap(t.range(of: "File(path: \"\(path)\", mode: 0o755, text: #\"\"\"\n"))
        let to = try XCTUnwrap(t.range(of: "\"\"\"#)", range: from.upperBound..<t.endIndex))
        return t[from.upperBound..<to.lowerBound].components(separatedBy: "\n").map { String($0.dropFirst(12)) }.joined(separator: "\n")
            .replacingOccurrences(of: "\\#(bridgeEnv)", with: "/dev/null")
    }

    override func setUp() async throws {
        guard let box = Self.which("busybox"), let curl = Self.which("curl") else { throw XCTSkip("needs busybox and curl") }
        base = FileManager.default.temporaryDirectory.appendingPathComponent("fbl-\(UUID().uuidString)")
        (place, home) = (base.appendingPathComponent("place"), base.appendingPathComponent("home"))
        let bin = base.appendingPathComponent("bin")
        for d in [place.appendingPathComponent("sub dir"), home!, bin] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        let me = FakePresence()
        gate = try Gate(store: base.appendingPathComponent("store"), opener: BasicOpener(), presence: me)
        try await gate.savePlace(Place(name: "My Notes", source: .path(place.path), permission: .readWrite, requireApproval: false))
        bridge = try Bridge(file: base.appendingPathComponent("bridge.json"), gate: gate, presence: me, patience: 0.3)
        let c = try await bridge.add("Linux")
        code = c.code
        try await bridge.setMode(c.computer.id, .auto)
        // Only BusyBox's tools and curl, like a fresh Alpine.
        for t in ["sh", "sed", "tr", "head", "wc", "cat", "rm", "mktemp", "mkdir", "dirname", "basename", "tar", "printf"] {
            try FileManager.default.createSymbolicLink(atPath: bin.path + "/" + t, withDestinationPath: box)
        }
        try FileManager.default.createSymbolicLink(atPath: bin.path + "/curl", withDestinationPath: curl)
        try Self.script("/usr/local/bin/fb").write(to: base.appendingPathComponent("fb"), atomically: true, encoding: .utf8)
        try serve()
    }
    override func tearDown() {
        if sock >= 0 { shutdown(sock, Int32(SHUT_RDWR)); close(sock) }
        if let base { try? FileManager.default.removeItem(at: base) }
    }

    /// The smallest server that will do, in place of the app's listener.
    private func serve() throws {
        sock = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_addr.s_addr = inet_addr("127.0.0.1")
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { p in
            _ = bind(sock, p, len); _ = listen(sock, 16); _ = getsockname(sock, p, &len)
        } }
        port = UInt16(bigEndian: a.sin_port)
        let (s, bridge) = (sock, bridge!)
        Thread.detachNewThread {
            while true {
                let c = accept(s, nil, nil)
                if c < 0 { return }
                Thread.detachNewThread {
                    var parser = HTTPParser(), buf = [UInt8](repeating: 0, count: 1 << 20)
                    parser.limit = HTTPParser.localLimit
                    var request: HTTPRequest?, bad = 400
                    while request == nil {
                        let n = recv(c, &buf, buf.count, 0)
                        if n <= 0 { break }
                        do { request = try parser.push(Data(buf[0..<n])) } catch { bad = (error as? HTTPParser.Bad)?.status ?? 400; break }
                    }
                    let done = DispatchSemaphore(value: 0)
                    let r = request
                    Task {
                        let out = r == nil ? HTTPResponse(status: bad) : await bridge.handle(r!, local: true)
                        out.data.withUnsafeBytes { raw in
                            var at = 0
                            while at < raw.count { let n = send(c, raw.baseAddress! + at, raw.count - at, Int32(MSG_NOSIGNAL)); if n <= 0 { break }; at += n }
                        }
                        shutdown(c, Int32(SHUT_RDWR)); close(c)
                        done.signal()
                    }
                    done.wait()
                }
            }
        }
    }

    /// Runs fb, answering each question it raises.
    @discardableResult func fb(_ a: String..., approve: Bool = true) async throws -> (code: Int32, out: String, err: String, asked: [Proposal]) {
        let p = Process(), o = base.appendingPathComponent("o"), e = base.appendingPathComponent("e")
        p.executableURL = base.appendingPathComponent("bin/sh")
        p.arguments = [base.path + "/fb"] + a
        p.currentDirectoryURL = home
        p.environment = ["PATH": base.path + "/bin", "HOME": home.path, "TMPDIR": base.path, "FB_MCP_URL": "http://127.0.0.1:\(port)/mcp", "FB_MCP_CODE": code]
        for f in [o, e] { FileManager.default.createFile(atPath: f.path, contents: nil) }
        p.standardOutput = try FileHandle(forWritingTo: o)
        p.standardError = try FileHandle(forWritingTo: e)
        try p.run()
        var asked: [Proposal] = []
        for _ in 0..<600 where p.isRunning {
            for q in await gate.proposals where !asked.contains(q) {
                asked.append(q)
                if approve { let t = try await gate.approve(q.id); await bridge.settle(q.id, .saved(t)) }
                else { try await gate.decline(q.id); await bridge.settle(q.id, .declined("not now")) }
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        if p.isRunning { p.terminate(); XCTFail("fb \(a) never ended") }
        p.waitUntilExit()
        return (p.terminationStatus, try String(contentsOf: o, encoding: .utf8), try String(contentsOf: e, encoding: .utf8), asked)
    }
    func put(_ p: String, _ d: Data) throws { try d.write(to: place.appendingPathComponent(p)) }
    func mine(_ p: String) -> Data? { try? Data(contentsOf: home.appendingPathComponent(p)) }
    func theirs(_ p: String) -> Data? { try? Data(contentsOf: place.appendingPathComponent(p)) }

    func testThereAndBack() async throws {
        let odd = "sub dir/a+b & é 100%.txt"
        try put(odd, Data("hello\n".utf8))
        var r = try await fb("help"); yes(r.out.contains("fb get") && r.code == 0)
        r = try await fb("places"); yes(r.out.contains("My Notes"), r.err)
        r = try await fb("ls", "My Notes/sub dir"); yes(r.out.contains("a+b & é 100%.txt"), r.err)

        r = try await fb("get", "My Notes/\(odd)")
        eq(r.code, 0, r.err); eq(mine("a+b & é 100%.txt"), Data("hello\n".utf8)); eq(r.asked.count, 0)
        r = try await fb("get", "My Notes/\(odd)"); eq(r.code, 1); yes(r.err.contains("already exists"))
        eq(try await fb("get", "-f", "My Notes/\(odd)").code, 0)
        r = try await fb("get", "My Notes/nope"); eq(r.code, 1); yes(r.err.contains("NOT_FOUND"))
        eq(try FileManager.default.contentsOfDirectory(atPath: base.path).filter { $0.hasPrefix("tmp.") }, [], "nothing left behind")

        // A folder, changed here and sent back.
        r = try await fb("get", "My Notes/sub dir", "work"); eq(r.code, 0, r.err)
        try Data("bye\n".utf8).write(to: home.appendingPathComponent("work/a+b & é 100%.txt"))
        try FileManager.default.createDirectory(at: home.appendingPathComponent("work/node_modules"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: home.appendingPathComponent("work/node_modules/big.js"))
        let long = String(repeating: "n", count: 120) + ".txt"
        try Data("long".utf8).write(to: home.appendingPathComponent("work/" + long))
        r = try await fb("put", "-m", "tidy & done", "-x", "node_modules", "work", "My Notes/sub dir")
        eq(r.code, 0, r.err); yes(r.out.contains("1 new, 1 changed"), r.out)
        eq(theirs(odd), Data("bye\n".utf8)); eq(theirs("sub dir/" + long), Data("long".utf8)); none(theirs("sub dir/node_modules/big.js"))

        r = try await fb("put", "work/" + long, "My Notes/x/y/l.txt"); eq(r.code, 1); yes(r.err.contains("make_folders"))
        r = try await fb("put", "-p", "work/" + long, "My Notes/x/y/l.txt"); eq(r.code, 0, r.err); eq(theirs("x/y/l.txt"), Data("long".utf8))
    }

    func testApproval() async throws {
        try put("p.txt", Data("password = hunter22\n".utf8))
        var r = try await fb("get", "My Notes/p.txt", approve: false)
        eq(r.code, 1); none(mine("p.txt")); yes(r.err.contains("DECLINED") && r.err.contains("not now"), r.err)
        r = try await fb("get", "My Notes/p.txt")
        eq(r.code, 0, r.err); eq(r.asked.map(\.reasons), [[.holdsPrivate]]); eq(mine("p.txt"), Data("password = hunter22\n".utf8))

        // Larger than one part, and nothing File-Bridge can check.
        var big = Data(count: 40_000_000)
        for i in stride(from: 0, to: big.count, by: 1_000_003) { big[i] = UInt8(truncatingIfNeeded: i / 7) }
        try put("big.bin", big)
        r = try await fb("get", "My Notes/big.bin")
        eq(r.code, 0, r.err); eq(r.asked.count, 1, "one question, however many parts"); yes(mine("big.bin") == big)
        r = try await fb("put", "big.bin", "My Notes/copy.bin")
        eq(r.code, 0, r.err); yes(theirs("copy.bin") == big)
    }

    func testOnlyLinuxGetsFiles() async throws {
        try put("a.txt", Data("x".utf8))
        let q = HTTPRequest(method: "GET", path: "/files", headers: ["authorization": "Bearer \(code)"], body: Data(), query: ["place": "My Notes", "path": "a.txt"])
        eq(await bridge.handle(q).status, 404, "not over Wi-Fi")
        eq(await bridge.handle(q, local: true).status, 200)
        var w = q; w.headers["authorization"] = "Bearer AAAA"
        eq(await bridge.handle(w, local: true).status, 401)
        w = q; w.headers["origin"] = "http://evil.example"
        eq(await bridge.handle(w, local: true).status, 403)
    }
}
#endif
