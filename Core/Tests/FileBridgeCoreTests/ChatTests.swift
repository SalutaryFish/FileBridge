import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import FileBridgeCore

/// Answers requests from a script and keeps what was sent.
final class FakeWeb: Transport, @unchecked Sendable {
    var replies: [(Int, String, [String: String])]
    var sent: [URLRequest] = []
    init(_ r: [(Int, String)]) { replies = r.map { ($0.0, $0.1, [:]) } }
    func send(_ request: URLRequest) async throws -> HTTPReply {
        sent.append(request)
        let (status, text, headers) = replies.removeFirst()
        // Odd-sized chunks, so pieces split in awkward places.
        let bytes = Array(text.utf8)
        return HTTPReply(status: status, headers: headers, body: AsyncThrowingStream { c in
            for i in stride(from: 0, to: bytes.count, by: 7) { c.yield(Data(bytes[i..<min(i + 7, bytes.count)])) }
            c.finish()
        })
    }
    func body(_ i: Int) -> JSONValue { JSONValue.parse(sent[i].httpBody ?? Data()) ?? .null }
}
func sse(_ events: [JSONValue]) -> String { events.map { "event: x\r\ndata: \($0.text)\r\n\r\n" }.joined() }

actor Log { var lines: [String] = []; func add(_ s: String) { lines.append(s) } }

final class ChatTests: XCTestCase {
    var base: URL!, gate: Gate!, me = FakePresence()
    let claude = ModelInfo(provider: .claude, name: "claude-opus-5-5", title: "Opus 5.5")
    let gpt = ModelInfo(provider: .chatgpt, name: "gpt-x", title: "GPT")
    let gem = ModelInfo(provider: .gemini, name: "gemini-x", title: "Gemini")

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("fbc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base.appendingPathComponent("d"), withIntermediateDirectories: true)
        try Data("hello world\n".utf8).write(to: base.appendingPathComponent("d/a.txt"))
        gate = try Gate(store: base.appendingPathComponent("s"), opener: BasicOpener(), presence: me)
        try await gate.savePlace(Place(name: "Notes", source: .path(base.path + "/d"), permission: .readWrite, requireApproval: true))
    }
    override func tearDown() { try? FileManager.default.removeItem(at: base) }
    func file() -> String { (try? String(contentsOf: base.appendingPathComponent("d/a.txt"), encoding: .utf8)) ?? "" }

    func agent(_ web: Transport, _ decide: @escaping @Sendable (Proposal) async -> Decision = { _ in .declined("") }) -> Agent {
        Agent(gate: gate, transport: web, credential: { _ in .key("k") }, decide: decide, sleep: { _ in })
    }
    func run(_ a: Agent, _ m: ModelInfo, _ history: [ChatMessage] = [.user("hi")], mode: Mode = .auto) async throws -> (messages: [ChatMessage], text: String) {
        let log = Log(), box = Box()
        try await a.run(ChatSession(messages: history, mode: mode, model: m)) { e in
            if case .message(let x) = e { await box.add(x) }
            if case .piece(.text(let t)) = e { await log.add(t) }
        }
        return (await box.all, await log.lines.joined())
    }
    actor Box { var all: [ChatMessage] = []; func add(_ m: ChatMessage) { all.append(m) } }

    static let patchArgs: JSONValue = ["place": "Notes", "path": "a.txt", "reason": "Because", "edits": [["old": "world", "new": "phone"]]]

    func claudeToolTurn() -> String {
        let j = Self.patchArgs.text, half = j.index(j.startIndex, offsetBy: 20)
        return sse([
            ["type": "message_start", "message": ["usage": ["input_tokens": 10, "cache_read_input_tokens": 90]]],
            ["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": "", "signature": ""]],
            ["type": "content_block_delta", "index": 0, "delta": ["type": "thinking_delta", "thinking": "hmm"]],
            ["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "SIG"]],
            ["type": "content_block_stop", "index": 0],
            ["type": "content_block_start", "index": 1, "content_block": ["type": "text", "text": ""]],
            ["type": "ping"],
            ["type": "content_block_delta", "index": 1, "delta": ["type": "text_delta", "text": "On it. ✨"]],
            ["type": "content_block_stop", "index": 1],
            ["type": "content_block_start", "index": 2, "content_block": ["type": "tool_use", "id": "t1", "name": "patch", "input": [:]]],
            ["type": "content_block_delta", "index": 2, "delta": ["type": "input_json_delta", "partial_json": .string(String(j[..<half]))]],
            ["type": "content_block_delta", "index": 2, "delta": ["type": "input_json_delta", "partial_json": .string(String(j[half...]))]],
            ["type": "content_block_stop", "index": 2],
            ["type": "message_delta", "delta": ["stop_reason": "tool_use"], "usage": ["output_tokens": 5]],
            ["type": "message_stop"],
        ])
    }
    func claudeText(_ t: String) -> String {
        sse([["type": "message_start", "message": ["usage": ["input_tokens": 1]]],
             ["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]],
             ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": .string(t)]],
             ["type": "content_block_stop", "index": 0],
             ["type": "message_delta", "delta": ["stop_reason": "end_turn"], "usage": ["output_tokens": 2]], ["type": "message_stop"]])
    }

    func testClaudeEditsAFileAfterApproval() async throws {
        let web = FakeWeb([(200, claudeToolTurn()), (200, claudeText("Done."))])
        let g = gate!
        let r = try await run(agent(web) { p in
            do { return .saved(try await g.approve(p.id)) } catch { return .failed(error as! GateError) }
        }, claude)
        eq(file(), "hello phone\n")
        eq(r.text, "On it. ✨Done.")
        eq(r.messages.map(\.role), [.assistant, .tool, .assistant])
        eq(r.messages[0].usage, Usage(input: 100, output: 5, cached: 90))
        eq(r.messages[1].results[0].decision, "Approved")
        // Second request: signed thinking goes back untouched, the result follows its call.
        let m = try need(web.body(1)["messages"]?.arrayValue)
        eq(m[1]["content"]?[0], ["type": "thinking", "thinking": "hmm", "signature": "SIG"])
        eq(m[1]["content"]?[2]?["input"], Self.patchArgs)
        eq(m[2]["content"]?[0]?["tool_use_id"], "t1")
        eq(web.body(0)["output_config"], ["effort": "medium"])
        eq(web.sent[0].value(forHTTPHeaderField: "x-api-key"), "k")
        yes(web.body(0)["temperature"] == nil)
    }

    func testDeclineAndPlan() async throws {
        var web = FakeWeb([(200, claudeToolTurn()), (200, claudeText("OK."))])
        var r = try await run(agent(web) { _ in .declined("not now") }, claude)
        eq(file(), "hello world\n")
        yes(r.messages[1].results[0].text.contains("not now") && r.messages[1].results[0].isError)
        web = FakeWeb([(200, claudeToolTurn()), (200, claudeText("Plan."))])
        r = try await run(agent(web), claude, mode: .plan)
        yes(r.messages[1].results[0].text.hasPrefix("PLAN_MODE"))
    }

    func testOpenAI() async throws {
        let call: JSONValue = ["type": "function_call", "id": "fc_1", "status": "completed", "call_id": "c1", "name": "inspect", "arguments": "{\"place\":\"Notes\",\"path\":\"a.txt\"}"]
        let web = FakeWeb([
            (200, sse([["type": "response.created"],
                       ["type": "response.output_item.done", "output_index": 0, "item": ["type": "reasoning", "id": "rs_1", "summary": [], "encrypted_content": "ENC"]],
                       ["type": "response.output_item.added", "output_index": 1, "item": call],
                       ["type": "response.output_item.done", "output_index": 1, "item": call],
                       ["type": "response.completed", "response": ["usage": ["input_tokens": 3, "output_tokens": 4]]]])),
            (200, sse([["type": "response.output_text.delta", "delta": "It says hello."],
                       ["type": "response.output_item.done", "output_index": 0, "item": ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": "It says hello."]]]],
                       ["type": "response.completed", "response": ["usage": ["input_tokens": 3, "output_tokens": 4]]]])),
        ])
        let r = try await run(agent(web), gpt)
        eq(r.messages.last?.text, "It says hello.")
        let b = web.body(1), input = try need(b["input"]?.arrayValue)
        eq(input[1], ["type": "reasoning", "summary": [], "encrypted_content": "ENC"])
        eq(input[3]["call_id"], "c1")
        yes(input[3]["output"]?.stringValue?.contains("hello world") ?? false)
        eq(b["store"], false); eq(b["stream"], true); eq(b["reasoning"], ["effort": "medium"])
        // A ChatGPT plan rejects these outright.
        for k in ["previous_response_id", "max_output_tokens", "temperature", "metadata"] { yes(b[k] == nil, k) }
    }

    func testGemini() async throws {
        let web = FakeWeb([
            (200, sse([["candidates": [["content": ["role": "model", "parts": [["text": "Let me ", "thought": false], ["text": "look."]]]]]],
                       ["candidates": [["content": ["role": "model", "parts": [["functionCall": ["id": "g1", "name": "inspect", "args": ["place": "Notes", "path": "a.txt"]], "thoughtSignature": "TS"]]], "finishReason": "STOP"]],
                        "usageMetadata": ["promptTokenCount": 8, "candidatesTokenCount": 2, "thoughtsTokenCount": 3]]])),
            (200, sse([["candidates": [["content": ["role": "model", "parts": [["text": "Hi."]]], "finishReason": "STOP"]]]])),
        ])
        let r = try await run(agent(web), gem)
        eq(r.messages[0].usage, Usage(input: 8, output: 5))
        eq(r.messages[0].text, "Let me look.")
        let c = try need(web.body(1)["contents"]?.arrayValue)
        eq(c[1]["parts"]?[1]?["thoughtSignature"], "TS")
        eq(c[2]["parts"]?[0]?["functionResponse"]?["id"], "g1")
        eq(web.body(0)["generationConfig"], ["thinkingConfig": ["thinkingLevel": "medium"]])
    }

    func testSwitchingModelsMidChat() async throws {
        // History made by Claude, with a tool call, then continued elsewhere.
        var web = FakeWeb([(200, claudeToolTurn()), (200, claudeText("OK."))])
        let history = [ChatMessage.user("hi")] + (try await run(agent(web), claude)).messages + [.user("and now?")]
        web = FakeWeb([(200, sse([["candidates": [["content": ["parts": [["text": "Yo"]]], "finishReason": "STOP"]]]]))])
        _ = try await run(agent(web), gem, history)
        let t = web.body(0).text
        no(t.contains("SIG") || t.contains("functionResponse")); yes(t.contains("[Called patch"))
        web = FakeWeb([(200, sse([["type": "response.completed", "response": [:]]]))])
        _ = try await run(agent(web), gpt, history)
        yes(web.body(0).text.contains("\"type\":\"function_call\"")); no(web.body(0).text.contains("SIG"))
        web = FakeWeb([(200, claudeText("x"))])
        _ = try await run(agent(web), ModelInfo(provider: .claude, name: "claude-haiku-5-5", title: "Haiku"), history)
        no(web.body(0).text.contains("SIG"))
    }

    func testRetriesAndErrors() async throws {
        var web = FakeWeb([(529, "{\"error\":{\"type\":\"overloaded_error\",\"message\":\"busy\"}}"), (200, claudeText("x").replacingOccurrences(of: "end_turn", with: "end_turn")), ])
        _ = try await run(agent(web), claude)
        eq(web.sent.count, 2)
        web = FakeWeb([(400, "{\"error\":{\"type\":\"invalid_request_error\",\"message\":\"This model does not support the effort parameter\"}}"), (200, claudeText("x"))])
        _ = try await run(agent(web), claude)
        yes(web.body(1)["output_config"] == nil)
        web = FakeWeb([(401, "{\"error\":{\"type\":\"authentication_error\",\"message\":\"invalid x-api-key\"}}")])
        do { _ = try await run(agent(web), claude); XCTFail() } catch let e as ProviderError { eq(e.kind, .signIn) }
        // A stream that stops halfway is never treated as a finished answer.
        web = FakeWeb([(200, sse([["type": "message_start"]])), (200, claudeText("x"))])
        _ = try await run(agent(web), claude)
        eq(web.sent.count, 2)
        web = FakeWeb([(429, "{\"error\":{\"code\":\"subscription_sharing_usage_limit_exceeded\",\"message\":\"m\"}}")])
        do { _ = try await run(agent(web), gpt); XCTFail() } catch let e as ProviderError { eq(e.kind, .limit) }
    }

    func testModelLists() {
        eq(ClaudeProvider().models(["data": [["id": "claude-opus-5-5", "display_name": "Claude Opus 5.5"]]]).map(\.title), ["Opus 5.5"])
        eq(OpenAIProvider().models(["models": [["slug": "a", "display_name": "A", "visibility": "list"], ["slug": "b", "visibility": "hide"]]]).map(\.name), ["a"])
        eq(OpenAIProvider().models(["data": [["id": "gpt-6-old", "created": 1], ["id": "gpt-6.2-astra", "created": 9], ["id": "gpt-6-tts"], ["id": "whisper-1"], ["id": "gpt-6-2026-01-01"]]]).map(\.name), ["gpt-6.2-astra", "gpt-6-old"])
        eq(GeminiProvider().models(["models": [["name": "models/gemini-3.8-flash", "displayName": "Gemini 3.8 Flash", "inputTokenLimit": 1000, "supportedGenerationMethods": ["generateContent"]],
                                               ["name": "models/gemini-3.8-flash-image", "supportedGenerationMethods": ["generateContent"]],
                                               ["name": "models/text-embedding", "supportedGenerationMethods": ["embedContent"]]]]).map(\.title), ["3.8 Flash"])
    }

    func testOpenCallsAreClosed() {
        var s = ChatSession(messages: [.user("a"), ChatMessage(role: .assistant, calls: [ToolCall(id: "x", name: "patch", input: [:])])])
        s.closeOpenCalls(); s.closeOpenCalls()
        eq(s.messages.count, 3); eq(s.messages[2].results[0].callID, "x")
    }

    // MARK: Sign in with ChatGPT

    func jwt(_ claims: JSONValue) -> String {
        let h: JSONValue = ["alg": "RS256", "kid": "1"]
        return [h.data, claims.data, Data([1])].map(Hash.base64url).joined(separator: ".")
    }

    func testSignInFlow() async throws {
        let s = ChatGPTSignIn(appName: "File-Bridge", hostID: "h 1&", clientID: nil, port: 5555)
        let q = URLComponents(url: s.authorizeURL, resolvingAgainstBaseURL: false)!.queryItems!
        func v(_ n: String) -> String? { q.first { $0.name == n }?.value }
        eq(v("client_id"), "dynamic_agent_client"); eq(v("ext_agent_host_id"), "h 1&")
        eq(v("redirect_uri"), "http://127.0.0.1:5555/auth/callback")
        eq(v("code_challenge"), Hash.base64url(Hash.sha256(Data(s.verifier.utf8))))
        yes((43...128).contains(s.verifier.count))

        none(try s.callback("GET /favicon.ico HTTP/1.1"))
        none(try s.callback("GET /auth/callback?code=x&state=wrong&client_id=oaiapp_1 HTTP/1.1"))
        XCTAssertThrowsError(try s.callback("GET /auth/callback?error=access_denied&state=\(s.state) HTTP/1.1"))
        XCTAssertThrowsError(try s.callback("GET /auth/callback?code=x&state=\(s.state) HTTP/1.1"))
        let back = try need(try s.callback("GET /auth/callback?code=abc&state=\(s.state)&client_id=oaiapp_1&scope=x HTTP/1.1"))
        eq(back.code, "abc"); eq(back.clientID, "oaiapp_1")

        let good: JSONValue = ["iss": "https://auth.openai.com", "aud": "oaiapp_1", "nonce": .string(s.nonce), "exp": .int(Int(Date().timeIntervalSince1970) + 600), "sub": "u1", "email": "a@b.c"]
        func reply(_ c: JSONValue) -> FakeWeb {
            FakeWeb([(200, (["access_token": "AT", "refresh_token": "RT", "expires_in": 100, "scope": .string(ChatGPTSignIn.scopes), "id_token": .string(jwt(c))] as JSONValue).text)])
        }
        let web = reply(good)
        let t = try await s.exchange(code: "abc", clientID: "oaiapp_1", web) { _ in }
        yes(t.canUsePlan); eq(t.email, "a@b.c"); eq(t.subject, "u1")
        yes(String(decoding: web.sent[0].httpBody!, as: UTF8.self).contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A5555%2Fauth%2Fcallback"))
        for (k, bad) in [("nonce", "zzz"), ("aud", "other"), ("iss", "https://evil")] as [(String, JSONValue)] {
            var c = good; c[k] = bad
            do { _ = try await s.exchange(code: "abc", clientID: "oaiapp_1", reply(c)) { _ in }; XCTFail(k) } catch {}
        }
        var old = good; old["exp"] = 5
        do { _ = try await s.exchange(code: "abc", clientID: "oaiapp_1", reply(old)) { _ in }; XCTFail("expired") } catch {}

        let n = try await ChatGPTSignIn.refresh(t, FakeWeb([(200, "{\"access_token\":\"A2\",\"refresh_token\":\"R2\",\"expires_in\":9}")]))
        eq(n.access, "A2"); eq(n.refresh, "R2"); yes(n.canUsePlan)
        do { _ = try await ChatGPTSignIn.refresh(t, FakeWeb([(400, "{}")])); XCTFail() } catch let e as SignInError { yes(e.mustSignInAgain) }
        do { _ = try await ChatGPTSignIn.refresh(t, FakeWeb([(503, "")])); XCTFail() } catch let e as SignInError { no(e.mustSignInAgain) }

        let again = ChatGPTSignIn(appName: "File-Bridge", hostID: "h", clientID: "oaiapp_1", port: 6000)
        no(again.authorizeURL.absoluteString.contains("agent_name_hint"))
        XCTAssertThrowsError(try again.callback("GET /auth/callback?code=x&state=\(again.state)&client_id=oaiapp_2 HTTP/1.1"))
    }

    /// Checks the key builder against OpenSSL.
    func testPublicKey() throws {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["sh", "-c", "openssl genrsa 2048 2>/dev/null | tee \(base.path)/k.pem | openssl rsa -noout -modulus 2>/dev/null; openssl rsa -in \(base.path)/k.pem -RSAPublicKey_out -outform DER 2>/dev/null | od -An -v -tx1 | tr -d ' \\n'"]
        p.standardOutput = out
        try p.run(); p.waitUntilExit()
        let lines = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").map(String.init)
        func bytes(_ h: String) -> Data { Data(stride(from: 0, to: h.count, by: 2).map { i in
            let a = h.index(h.startIndex, offsetBy: i); return UInt8(h[a..<h.index(a, offsetBy: 2)], radix: 16)! }) }
        let n = bytes(String(lines[0].dropFirst("Modulus=".count)))
        let j = try need(JWT(jwt(["sub": "x"])))
        let key = j.publicKey(from: ["keys": [["kid": "1", "kty": "RSA", "n": .string(Hash.base64url(n)), "e": "AQAB"]]])
        eq(key, bytes(lines[1]))
    }

    /// The real networking code against a real local server that sends its reply in slow pieces.
    func testStreamingOverHTTP() async throws {
        let py = """
        import http.server,time,sys
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self,*a): pass
            def do_GET(self):
                if self.path=='/go': self.send_response(302); self.send_header('Location','/x'); self.end_headers(); return
                self.send_response(200); self.send_header('Content-Type','text/event-stream'); self.end_headers()
                for i in range(5):
                    self.wfile.write(b'data: {"n":%d}\\n\\n'%i); self.wfile.flush(); time.sleep(0.15)
        import threading,os; threading.Timer(20,lambda:os._exit(0)).start()
        s=http.server.ThreadingHTTPServer(('127.0.0.1',0),H); print(s.server_port,flush=True); s.serve_forever()
        """
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env"); p.arguments = ["python3", "-c", py]; p.standardOutput = out
        var env = ProcessInfo.processInfo.environment; env["PYTHONUNBUFFERED"] = "1"; p.environment = env
        try p.run(); defer { kill(p.processIdentifier, SIGKILL) }
        let port = String(decoding: out.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let web = WebTransport()
        let r = try await web.send(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!))
        var ev = EventReader(), seen: [Int] = [], first: Date?
        for try await d in r.body { for e in ev.push(d) { first = first ?? Date(); seen.append(e["n"]?.intValue ?? -1) } }
        eq(seen, [0, 1, 2, 3, 4])
        yes(Date().timeIntervalSince(try need(first)) > 0.4, "arrives in pieces")
        eq(try await web.data(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/go")!)).status, 302)
        let job = Task { try await web.data(URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!)) }
        try await Task.sleep(nanoseconds: 200_000_000); job.cancel()
        do { _ = try await job.value; XCTFail("should stop") } catch {}
    }
}
