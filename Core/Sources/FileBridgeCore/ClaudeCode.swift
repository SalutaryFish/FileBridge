import Foundation

// Runs the real, unmodified Claude Code in Linux as the engine of a chat, so the chat uses the plan
// the person signed in to there. File-Bridge never sees that sign-in: it starts the program, hands
// it messages, and reads what it prints. Claude Code's own tools are turned off. All it can use is
// File-Bridge's MCP server, so every file request still goes through the gate.

/// How much of a Claude plan is used, as Claude Code reports it after a reply.
struct PlanLimits: Codable, Hashable, Sendable {
    struct Window: Codable, Hashable, Sendable {
        /// From 0 to 1.
        var used: Double
        var resets: Date?
    }
    var session: Window?
    var week: Window?
    var time = Date()

    init?(_ info: JSONValue) {
        func window(_ j: JSONValue?) -> Window? {
            guard let j, let u = j["utilization"]?.doubleValue else { return nil }
            return Window(used: min(1, max(0, u)), resets: j["resetsAt"]?.doubleValue.map { Date(timeIntervalSince1970: $0) })
        }
        session = window(info["unifiedWindows"]?["five_hour"])
        week = window(info["unifiedWindows"]?["seven_day"])
        // Older versions name only the limit that is closest.
        if session == nil, week == nil, let w = window(info) {
            if info["rateLimitType"]?.stringValue?.hasPrefix("seven_day") ?? false { week = w } else { session = w }
        }
        if session == nil, week == nil { return nil }
    }
}

enum ClaudeCode {
    static let program = "/usr/local/bin/claude"
    static let signIn = "/root/.claude/.credentials.json"
    /// The name of File-Bridge's server in Claude Code's settings, and so in front of its tools' names.
    static let server = "filebridge"

    /// Short names always mean the newest model of that kind.
    static let models = [("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku")]
        .map { ModelInfo(provider: .claudeCode, name: $0.0, title: $0.1, contextSize: nil) }

    struct Start: Hashable, Sendable {
        /// Names the pipes to the app, and finds the program again to stop it.
        var key: String
        var session: UUID
        /// The session exists already, from an earlier message.
        var resume: Bool
        var model: String
        var effort: Effort
        var instructions: String
        /// A file in Linux that only root can read, so the code in it stays out of the process list.
        var config: String { "/root/.fb-chat-\(key).json" }
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Where SwiptermKit puts the app's own commands. Only a login has it on its PATH.
    static let commands = "/run/host-bin"
    /// What went wrong, in the program's own words.
    static let log = "/tmp/fb-chat.log"
    /// The shell line that runs one chat. `fb-chat-in` and `fb-chat-out` are commands of the app.
    /// `--bare` must never be added: it ignores the plan's sign-in.
    static func command(_ s: Start) -> String {
        let words = [program, "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                     "--tools", "", "--strict-mcp-config", "--mcp-config", s.config, "--allowedTools", "mcp__\(server)", "--setting-sources", "",
                     "--system-prompt", s.instructions, "--model", s.model, "--effort", s.effort.rawValue,
                     s.resume ? "--resume" : "--session-id", s.session.uuidString.lowercased()]
        return "umask 077; exec 2>\(log); cd /root; \(commands)/fb-chat-in \(s.key) | \(words.map(quote).joined(separator: " ")) | \(commands)/fb-chat-out \(s.key); rm -f \(s.config)"
    }
    static let environment = ["HOME": "/root", "USER": "root", "PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin",
                              "LANG": "C.UTF-8", "TERM": "dumb", "DISABLE_AUTOUPDATER": "1", "USE_BUILTIN_RIPGREP": "0"]
    static func config(url: String, code: String) -> Data {
        (["mcpServers": .object([server: ["type": "http", "url": .string(url), "headers": ["Authorization": .string("Bearer \(code)")]]])] as JSONValue).data
    }
    /// Ends a program that did not stop when asked.
    static func kill(_ session: UUID) -> String { "pkill -TERM -f \(session.uuidString.lowercased())" }

    // MARK: What it is told, one line each

    static func say(_ text: String) -> Data {
        line(["type": "user", "message": ["role": "user", "content": .string(text)], "parent_tool_use_id": .null, "session_id": ""])
    }
    static func interrupt(_ id: String) -> Data {
        line(["type": "control_request", "request_id": .string(id), "request": ["subtype": "interrupt"]])
    }
    private static func line(_ j: JSONValue) -> Data { j.data + Data("\n".utf8) }

    /// A chat that began with another model, told to Claude Code as text, because it was not there.
    static func soFar(_ messages: [ChatMessage], limit: Int = 24_000) -> String? {
        var parts: [String] = [], size = 0
        for m in messages.reversed() where m.role != .tool && !m.text.isEmpty {
            let t = (m.role == .user ? "Person: " : "You: ") + m.text
            if size + t.count > limit { parts.append("(Earlier messages are left out.)"); break }
            parts.append(t)
            size += t.count
        }
        return parts.isEmpty ? nil : parts.reversed().joined(separator: "\n\n")
    }
    static func opening(_ text: String, after messages: [ChatMessage]) -> String {
        guard let before = soFar(messages) else { return text }
        return "This chat started before you joined it. So far:\n\n\(before)\n\nThe person now says:\n\n\(text)"
    }
}

/// Turns what Claude Code prints into the same events the built-in agent sends.
struct ClaudeCodeReader: Sendable {
    enum Out: Sendable {
        case event(AgentEvent)
        case limits(PlanLimits)
        /// The answer is complete. With an error when it did not work out.
        case finished(ProviderError?)
    }
    let model: ModelInfo
    private var rest = Data()
    private var id: String?
    private var message: ChatMessage?
    private var open: [ToolCall] = []
    private var results: [ToolResult] = []

    init(model: ModelInfo) { self.model = model }

    mutating func push(_ d: Data) -> [Out] {
        rest.append(d)
        var out: [Out] = []
        while let n = rest.firstIndex(of: 10) {
            let line = rest[rest.startIndex..<n]
            rest = Data(rest[(n + 1)...])
            if let j = JSONValue.parse(Data(line)) { read(j, &out) }
        }
        return out
    }

    private mutating func read(_ j: JSONValue, _ out: inout [Out]) {
        // Only the main conversation. There are no subagents without tools, but they would be marked.
        if case .string? = j["parent_tool_use_id"] { return }
        switch j["type"]?.stringValue {
        case "stream_event": stream(j["event"] ?? .null, &out)
        // Its own notices, like "Not logged in", are no answer from a model. The result says the same.
        case "assistant": if j["message"]?["model"] != "<synthetic>" { assistant(j["message"] ?? .null, &out) }
        case "user":
            for b in j["message"]?["content"]?.arrayValue ?? [] where b["type"] == "tool_result" { toolResult(b, &out) }
        case "rate_limit_event": if let l = PlanLimits(j["rate_limit_info"] ?? .null) { out.append(.limits(l)) }
        case "result": finish(j, &out)
        default: break
        }
    }

    private mutating func stream(_ e: JSONValue, _ out: inout [Out]) {
        switch e["type"]?.stringValue {
        case "content_block_start":
            if e["content_block"]?["type"] == "tool_use" { out.append(.event(.piece(.toolStarted(Self.plain(e["content_block"]?["name"]?.stringValue ?? ""))))) }
        case "content_block_delta":
            if let t = e["delta"]?["text"]?.stringValue, !t.isEmpty { out.append(.event(.piece(.text(t)))) }
            if let t = e["delta"]?["thinking"]?.stringValue, !t.isEmpty { out.append(.event(.piece(.thinking(t)))) }
        case "message_delta": message?.usage = Self.usage(e["usage"])
        case "message_stop": flush(&out)
        default: break
        }
    }
    /// Each block of a reply comes as a message of its own, with the same ID.
    private mutating func assistant(_ m: JSONValue, _ out: inout [Out]) {
        if m["id"]?.stringValue != id { flush(&out); id = m["id"]?.stringValue }
        var now = message ?? ChatMessage(role: .assistant, model: model, usage: Self.usage(m["usage"]))
        for b in m["content"]?.arrayValue ?? [] {
            switch b["type"]?.stringValue {
            case "text": now.text += b["text"]?.stringValue ?? ""
            case "thinking": now.thinking += b["thinking"]?.stringValue ?? ""
            case "tool_use":
                now.calls.append(ToolCall(id: b["id"]?.stringValue ?? UUID().uuidString, name: Self.plain(b["name"]?.stringValue ?? ""), input: b["input"] ?? [:]))
            default: break
            }
        }
        message = now
    }
    private mutating func flush(_ out: inout [Out]) {
        guard let m = message else { return }
        message = nil
        guard !m.text.isEmpty || !m.thinking.isEmpty || !m.calls.isEmpty else { return }
        out.append(.event(.message(m)))
        open += m.calls
        if let c = m.calls.first { out.append(.event(.toolRunning(c))) }
    }
    private mutating func toolResult(_ b: JSONValue, _ out: inout [Out]) {
        flush(&out)
        guard let id = b["tool_use_id"]?.stringValue, let call = open.first(where: { $0.id == id }) else { return }
        let text = b["content"]?.stringValue ?? (b["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
        let r = ToolResult(callID: id, name: call.name, text: text, isError: b["is_error"]?.boolValue ?? false,
                           decision: text.hasPrefix("DECLINED") ? "Declined" : nil)
        results.append(r)
        out.append(.event(.toolDone(r)))
        if results.count == open.count {
            out.append(.event(.message(ChatMessage(role: .tool, results: results))))
            (open, results) = ([], [])
        } else if let next = open.first(where: { c in !results.contains { $0.callID == c.id } }) { out.append(.event(.toolRunning(next))) }
    }
    private mutating func finish(_ j: JSONValue, _ out: inout [Out]) {
        flush(&out)
        id = nil
        (open, results) = ([], [])
        guard j["is_error"]?.boolValue ?? false || j["subtype"] != "success" else { out.append(.finished(nil)); return }
        let said = [j["result"]?.stringValue].compactMap { $0 } + (j["errors"]?.arrayValue ?? []).compactMap(\.stringValue)
        out.append(.finished(Self.problem(said.joined(separator: " "))))
    }

    /// `mcp__filebridge__inspect` is `inspect` everywhere else.
    static func plain(_ name: String) -> String { name.components(separatedBy: "__").last ?? name }
    private static func usage(_ u: JSONValue?) -> Usage? {
        guard let u else { return nil }
        let cached = u["cache_read_input_tokens"]?.intValue ?? 0
        return Usage(input: (u["input_tokens"]?.intValue ?? 0) + (u["cache_creation_input_tokens"]?.intValue ?? 0) + cached,
                     output: u["output_tokens"]?.intValue ?? 0, cached: cached)
    }
    static let lostSession = "Claude Code no longer has this chat."
    static func problem(_ said: String) -> ProviderError {
        let low = said.lowercased()
        if low.contains("/login") || low.contains("not logged in") || low.contains("log in again") || low.contains("login expired") || low.contains("authentication_error") || low.contains("invalid api key") {
            return ProviderError(kind: .signIn, message: "Claude Code is not signed in. Open the Terminal, type claude, and sign in there.")
        }
        if low.contains("no conversation found") { return ProviderError(kind: .other, message: lostSession) }
        if low.contains("limit") && (low.contains("hit your") || low.contains("reached") || low.contains("resets")) {
            return ProviderError(kind: .limit, message: "Your Claude plan has no usage left right now. \(said.prefix(160))")
        }
        return ProviderError(kind: .other, message: said.isEmpty ? "Claude Code stopped without an answer." : "Claude Code: \(said.prefix(300))")
    }
}

/// Joins the app to the two commands Claude Code is piped through in Linux.
actor ChatPipes {
    private var inputs: [String: AsyncStream<Data>.Continuation] = [:]
    private var waiting: [String: AsyncStream<Data>] = [:]
    private var outputs: [String: AsyncStream<Data>.Continuation] = [:]

    /// Opens both ways. The stream is what the program prints, and ends when it does.
    func open(_ key: String) -> AsyncStream<Data> {
        let (a, ain) = AsyncStream.makeStream(of: Data.self), (b, bin) = AsyncStream.makeStream(of: Data.self)
        (waiting[key], inputs[key], outputs[key]) = (a, ain, bin)
        return b
    }
    func send(_ key: String, _ d: Data) { inputs[key]?.yield(d) }
    /// Ends the program's input, so it finishes what it is doing and stops.
    func close(_ key: String) { inputs.removeValue(forKey: key)?.finish(); waiting[key] = nil }

    /// For `fb-chat-in`: everything the app sends. Handed out once.
    func input(_ key: String) -> AsyncStream<Data>? { waiting.removeValue(forKey: key) }
    /// For `fb-chat-out`.
    func printed(_ key: String, _ d: Data) { outputs[key]?.yield(d) }
    func ended(_ key: String) { outputs.removeValue(forKey: key)?.finish(); close(key) }
}
