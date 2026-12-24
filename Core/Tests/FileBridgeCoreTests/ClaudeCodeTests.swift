import XCTest
@testable import FileBridgeCore

/// The lines are what Claude Code 2.1.347 printed, cut down to what is read.
final class ClaudeCodeTests: XCTestCase {
    private func read(_ lines: [String]) -> (events: [AgentEvent], limits: PlanLimits?, end: ProviderError??) {
        var r = ClaudeCodeReader(model: ClaudeCode.models[0]), events: [AgentEvent] = [], limits: PlanLimits?, end: ProviderError??
        // In odd pieces, as a pipe would hand them over.
        let all = Data((lines.joined(separator: "\n") + "\n").utf8)
        for i in stride(from: 0, to: all.count, by: 37) {
            for o in r.push(all[i..<min(i + 37, all.count)]) {
                switch o { case .event(let e): events.append(e); case .limits(let l): limits = l; case .finished(let e): end = .some(e) }
            }
        }
        return (events, limits, end)
    }
    func testAnswerWithATool() throws {
        let r = read([
            #"{"type":"system","subtype":"init","session_id":"s","tools":["mcp__filebridge__inspect"]}"#,
            #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"tool_use","id":"t1","name":"mcp__filebridge__inspect","input":{}}},"parent_tool_use_id":null}"#,
            #"{"type":"assistant","message":{"id":"m1","role":"assistant","content":[{"type":"thinking","thinking":"Look first."}],"usage":{"input_tokens":2,"cache_creation_input_tokens":1088,"cache_read_input_tokens":0,"output_tokens":1}},"parent_tool_use_id":null}"#,
            #"{"type":"assistant","message":{"id":"m1","role":"assistant","content":[{"type":"tool_use","id":"t1","name":"mcp__filebridge__inspect","input":{"place":"Notes"}}]},"parent_tool_use_id":null}"#,
            #"{"type":"stream_event","event":{"type":"message_delta","delta":{"stop_reason":"tool_use"},"usage":{"input_tokens":2,"cache_creation_input_tokens":80,"cache_read_input_tokens":1088,"output_tokens":24}},"parent_tool_use_id":null}"#,
            #"{"type":"stream_event","event":{"type":"message_stop"},"parent_tool_use_id":null}"#,
            #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed","resetsAt":1798143600,"rateLimitType":"five_hour","unifiedWindows":{"five_hour":{"utilization":0.31,"resetsAt":1798143600},"seven_day":{"utilization":0.22,"resetsAt":1798614000}}}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"tool_use_id":"t1","type":"tool_result","content":[{"type":"text","text":"a.txt"}]}]},"parent_tool_use_id":null}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"One file."}},"parent_tool_use_id":null}"#,
            #"{"type":"assistant","message":{"id":"m2","role":"assistant","content":[{"type":"text","text":"One file."}],"usage":{"input_tokens":2,"output_tokens":2}},"parent_tool_use_id":null}"#,
            #"{"type":"stream_event","event":{"type":"message_stop"},"parent_tool_use_id":null}"#,
            #"{"type":"result","subtype":"success","is_error":false,"result":"One file.","session_id":"s"}"#,
        ])
        var names: [String] = [], messages: [ChatMessage] = []
        for e in r.events {
            switch e {
            case .piece(.toolStarted(let n)): names.append("start \(n)")
            case .piece(.text(let t)): names.append("text \(t)")
            case .toolRunning(let c): names.append("run \(c.name)")
            case .toolDone(let t): names.append("done \(t.text)")
            case .message(let m): names.append("message \(m.role)"); messages.append(m)
            default: names.append("?")
            }
        }
        eq(names, ["start inspect", "message assistant", "run inspect", "done a.txt", "message tool", "text One file.", "message assistant"])
        eq(messages[0].thinking, "Look first."); eq(messages[0].calls.first?.input["place"], "Notes")
        eq(messages[0].usage, Usage(input: 1170, output: 24, cached: 1088)); eq(messages[1].results.first?.callID, "t1"); eq(messages[2].text, "One file.")
        eq(r.limits?.session?.used, 0.31); eq(r.limits?.week?.resets, Date(timeIntervalSince1970: 1798614000))
        yes(r.end != nil && r.end! == nil, "finished without an error")
    }
    func testProblems() {
        let out = read([#"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}"#])
        eq(out.end??.kind, .signIn)
        let notice = read([#"{"type":"assistant","message":{"id":"m","model":"<synthetic>","content":[{"type":"text","text":"Not logged in · Please run /login"}]}}"#,
                           #"{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}"#])
        eq(notice.events.count, 0, "a notice is not a reply"); eq(notice.end??.kind, .signIn)
        eq(read([#"{"type":"result","subtype":"error_during_execution","is_error":true,"errors":["No conversation found with session ID: 1"]}"#]).end??.message, ClaudeCodeReader.lostSession)
        eq(ClaudeCodeReader.problem("You've hit your session limit · resets 3pm").kind, .limit)
        yes(read([#"{"type":"result","subtype":"error_during_execution"}"#]).end??.kind == .other)
        eq(PlanLimits(["utilization": .number(0.9), "rateLimitType": "seven_day"])?.week?.used, 0.9); none(PlanLimits(["status": "allowed"]))
    }
    func testCommand() throws {
        let id = UUID(), a = ClaudeCode.command(.init(key: "k1", session: id, resume: false, model: "opus", effort: .low, instructions: "It's yours"))
        yes(a.contains("'--tools' ''")); yes(a.contains("'It'\\''s yours'")); yes(a.contains("'--session-id' '\(id.uuidString.lowercased())'"))
        // A program started directly does not have the app's commands on its PATH.
        yes(a.contains("/run/host-bin/fb-chat-in k1 | ") && a.contains(" | /run/host-bin/fb-chat-out k1;"))
        no(a.contains("bare")); no(a.contains("dangerously"))
        yes(ClaudeCode.command(.init(key: "k1", session: id, resume: true, model: "opus", effort: .low, instructions: "")).contains("'--resume'"))
        for d in [ClaudeCode.say("two\nlines"), ClaudeCode.interrupt("r")] { eq(d.filter { $0 == 10 }.count, 1) }
        eq(JSONValue.parse(ClaudeCode.config(url: "http://x/mcp", code: "c"))?["mcpServers"]?["filebridge"]?["headers"]?["Authorization"], "Bearer c")
        eq(ClaudeCode.opening("Next", after: []), "Next")
        let o = ClaudeCode.opening("Next", after: [.user("First"), ChatMessage(role: .assistant, text: "Answer")])
        yes(o.contains("Person: First\n\nYou: Answer") && o.hasSuffix("Next"))
    }
    func testPipes() async {
        let p = ChatPipes(), out = await p.open("k")
        let lines = await p.input("k")!
        let program = Task {
            for await d in lines { await p.printed("k", Data("got ".utf8) + d) }
            await p.ended("k")
        }
        await p.send("k", Data("a".utf8)); await p.send("k", Data("b".utf8)); await p.close("k")
        var got = ""
        for await d in out { got += String(decoding: d, as: UTF8.self) }
        await program.value
        eq(got, "got agot b")
        none(await p.input("k"))
    }

    /// A chat on Claude Code reaches files as that chat, with that chat's mode, and only from Linux in the app.
    func testChatLine() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("fbc-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base.appendingPathComponent("d"), withIntermediateDirectories: true)
        try Data("hello world\n".utf8).write(to: base.appendingPathComponent("d/a.txt"))
        let me = FakePresence(), gate = try Gate(store: base.appendingPathComponent("s"), opener: BasicOpener(), presence: me), chat = UUID()
        try await gate.savePlace(Place(name: "Notes", source: .path(base.path + "/d"), permission: .readWrite, requireApproval: false))
        let bridge = try Bridge(file: base.appendingPathComponent("s/bridge.json"), gate: gate, presence: me, patience: 0.3)
        let code = await bridge.openChat(chat, mode: .manual)
        func post(_ j: JSONValue, _ path: String = "/mcp", local: Bool = true) async -> HTTPResponse {
            await bridge.handle(HTTPRequest(method: "POST", path: path, headers: ["authorization": "Bearer \(code)", "host": "x", "mcp-session-id": "zz"], body: j.data), local: local)
        }
        let edit: JSONValue = ["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "patch", "arguments":
            ["place": "Notes", "path": "a.txt", "reason": "r", "edits": [["old": "world", "new": "mac"]]]]]
        await gate.beginRun(chat, title: "Say mac", agent: "Claude Code")
        yes(String(decoding: await post(edit).body, as: UTF8.self).contains("WAITING_FOR_APPROVAL"))
        let p = try need(await gate.proposals.first)
        eq(p.session, chat); eq(p.agent, "Claude Code"); eq(await gate.state.tasks?.last?.title, "Say mac")
        // The answer reaches the program when it asks again.
        await bridge.settle(p.id, .saved(try await gate.approve(p.id)))
        yes(String(decoding: await post(edit).body, as: UTF8.self).contains("Saved a.txt"))
        await bridge.setChat(chat, mode: .auto)
        yes(String(decoding: await post(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": "patch", "arguments":
            ["place": "Notes", "path": "a.txt", "reason": "r", "edits": [["old": "mac", "new": "pc"]]]]]).body, as: UTF8.self).contains("Saved a.txt"))
        eq(await post([:], "/files").status, 404)
        eq(await post(["jsonrpc": "2.0", "id": 1, "method": "ping"], local: false).status, 401, "never over Wi-Fi")
        await bridge.closeChat(chat)
        eq(await post(["jsonrpc": "2.0", "id": 1, "method": "ping"]).status, 401)
    }
}
