import XCTest
@testable import FileBridgeCore

final class BridgeTests: XCTestCase {
    var base: URL!, gate: Gate!, bridge: Bridge!, me = FakePresence(), code = ""
    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("fbb-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("d"), withIntermediateDirectories: true)
        try Data("hello world\n".utf8).write(to: base.appendingPathComponent("d/a.txt"))
        gate = try Gate(store: base.appendingPathComponent("s"), opener: BasicOpener(), presence: me)
        try await gate.savePlace(Place(name: "Notes", source: .path(base.path + "/d"), permission: .readWrite))
        bridge = try Bridge(file: base.appendingPathComponent("s/bridge.json"), gate: gate, presence: me, patience: 0.4)
        code = try await bridge.add("Mac").code
    }
    override func tearDown() { try? FileManager.default.removeItem(at: base) }
    func file() -> String { (try? String(contentsOf: base.appendingPathComponent("d/a.txt"), encoding: .utf8)) ?? "" }
    func post(_ j: JSONValue, code c: String? = nil, _ extra: [String: String] = [:]) async -> HTTPResponse {
        await bridge.handle(HTTPRequest(method: "POST", path: "/mcp", headers: ["authorization": "Bearer \(c ?? code)", "host": "x", "mcp-session-id": "s1"].merging(extra) { $1 }, body: j.data))
    }
    func tool(_ name: String, _ a: JSONValue, id: Int = 1) async -> String {
        let r = await post(["jsonrpc": "2.0", "id": .int(id), "method": "tools/call", "params": ["name": .string(name), "arguments": a]])
        return JSONValue.parse(r.body)?["result"]?["content"]?[0]?["text"]?.stringValue ?? "none \(r.status)"
    }
    let edit: JSONValue = ["place": "Notes", "path": "a.txt", "reason": "r", "edits": [["old": "world", "new": "mac"]]]

    func testHandshake() async throws {
        let r = await post(["jsonrpc": "2.0", "id": "a", "method": "initialize", "params": ["protocolVersion": "2025-06-18", "clientInfo": ["name": "claude-code"]]])
        let j = try need(JSONValue.parse(r.body))
        eq(j["id"], "a"); eq(j["result"]?["protocolVersion"], "2025-06-18"); eq(r.headers["Mcp-Session-Id"], "s1")
        eq(await post(["jsonrpc": "2.0", "method": "notifications/initialized"]).status, 202)
        let l = JSONValue.parse(await post(["jsonrpc": "2.0", "id": 2, "method": "tools/list"]).body)
        eq(l?["result"]?["tools"]?.arrayValue?.compactMap { $0["name"]?.stringValue }, ["inspect", "find", "search", "diff", "patch", "copy", "move", "mkdir", "delete"])
        eq(await bridge.computers[0].client, "claude-code")
        eq(JSONValue.parse(await post(["jsonrpc": "2.0", "id": 3, "method": "resources/list"]).body)?["error"]?["code"], -32601)
    }
    func testCodes() async throws {
        eq(await post([:], code: "AAAA-AAAA-AAAA").status, 401)
        eq(await post(["jsonrpc": "2.0", "id": 1, "method": "ping"], code: code.lowercased().replacingOccurrences(of: "-", with: " ")).status, 200)
        eq(await post(["id": 1], ["origin": "http://evil.example"]).status, 403)
        let saved = try String(contentsOf: base.appendingPathComponent("s/bridge.json"), encoding: .utf8)
        no(saved.contains(code) || saved.contains(code.replacingOccurrences(of: "-", with: "")))
        me.answer = false
        do { _ = try await bridge.add("PC"); XCTFail() } catch {}
        for _ in 0..<19 { _ = await post([:], code: "BBBB-BBBB-BBBB") }
        eq(await post(["jsonrpc": "2.0", "id": 1, "method": "ping"]).status, 429)
        await bridge.reopen()
        eq(await post(["jsonrpc": "2.0", "id": 1, "method": "ping"]).status, 200)
        try await bridge.remove(await bridge.computers[0].id)
        eq(await post(["jsonrpc": "2.0", "id": 1, "method": "ping"]).status, 401)
    }
    func testApproveWhileWaiting() async throws {
        yes(await tool("inspect", ["place": "Notes", "path": "a.txt"]).contains("hello world"))
        async let answer = tool("patch", edit)
        try await Task.sleep(nanoseconds: 100_000_000)
        let p = try need(await gate.proposals.first)
        eq(p.agent, "Mac"); eq(await bridge.name(session: p.session), "Mac")
        await bridge.settle(p.id, .saved(try await gate.approve(p.id)))
        yes(await answer.hasPrefix("Saved")); eq(file(), "hello mac\n")
    }
    func testApproveLater() async throws {
        yes(await tool("patch", edit).hasPrefix("WAITING_FOR_APPROVAL"))
        yes(await tool("patch", edit).hasPrefix("WAITING_FOR_APPROVAL"))
        eq(await gate.proposals.count, 1, "asking again must not add a second one")
        let p = try need(await gate.proposals.first)
        await bridge.settle(p.id, .saved(try await gate.approve(p.id)))
        yes(await tool("patch", edit).hasPrefix("Saved"))
        yes(await tool("patch", edit).hasPrefix("EDIT_MISMATCH"), "a third call is a new request")
    }
    func testCancelAndRemove() async throws {
        async let a = tool("patch", edit, id: 7)
        try await Task.sleep(nanoseconds: 100_000_000)
        _ = await post(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": 7]])
        yes(await a.hasPrefix("DECLINED")); eq(await gate.proposals.count, 0)
        async let b = tool("patch", edit, id: 8)
        try await Task.sleep(nanoseconds: 100_000_000)
        try await bridge.remove(await bridge.computers[0].id)
        yes(await b.hasPrefix("PROPOSAL_EXPIRED")); eq(await gate.proposals.count, 0); eq(file(), "hello world\n")
    }
    func testPauseAnswersWaiting() async throws {
        async let a = tool("patch", edit)
        try await Task.sleep(nanoseconds: 100_000_000)
        try await gate.setPaused(true)
        await bridge.reconcile(Set(await gate.proposals.map(\.id)))
        yes(await a.hasPrefix("PROPOSAL_EXPIRED"))
        yes(await tool("inspect", [:]).hasPrefix("BRIDGE_PAUSED"))
    }
    func testParser() throws {
        func run(_ s: String, step: Int) throws -> HTTPRequest? {
            var p = HTTPParser(), out: HTTPRequest?
            let b = Array(s.utf8)
            for i in stride(from: 0, to: b.count, by: step) { out = try p.push(Data(b[i..<min(i + step, b.count)])) ?? out }
            return out
        }
        for step in [1, 3, 1000] {
            let a = try need(try run("POST /mcp?x=1 HTTP/1.1\r\nHost: h\r\nContent-Length: 5\r\n\r\nhello", step: step))
            eq(a.path, "/mcp"); eq(a.body, Data("hello".utf8))
            let c = try need(try run("POST /mcp HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nhel\r\n2;x\r\nlo\r\n0\r\n\r\n", step: step))
            eq(c.body, Data("hello".utf8))
        }
        none(try run("POST / HTTP/1.1\r\nContent-Length: 9\r\n\r\nhello", step: 4))
        for bad in ["junk\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: -1\r\n\r\n", "POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n",
                    "POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\nab", "POST / HTTP/1.1\r\nContent-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\na",
                    "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n"] {
            XCTAssertThrowsError(try run(bad, step: 1000), bad)
        }
    }
    func testAddresses() {
        eq(LocalAddress.kind("en0", "192.168.1.4"), .wifi); eq(LocalAddress.kind("utun4", "100.80.1.2"), .vpn)
        none(LocalAddress.kind("pdp_ip0", "10.1.1.1")); none(LocalAddress.kind("lo0", "127.0.0.1")); _ = LocalAddress.all()
    }
}
