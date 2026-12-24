import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum Credential: Sendable, Hashable {
    case key(String)
    /// An access token from Sign in with ChatGPT.
    case plan(String)
    var secret: String { switch self { case .key(let s), .plan(let s): s } }
    var isPlan: Bool { if case .plan = self { return true }; return false }
}

struct Turn: Sendable {
    var model: ModelInfo
    var effort: Effort?
    var system: String
    var messages: [ChatMessage]
}

struct ProviderError: Error, Hashable, Sendable {
    enum Kind: Sendable { case signIn, limit, busy, tooLong, refused, network, other }
    var kind: Kind
    var message: String
    var retryAfter: Double?
    /// True when the model does not take an effort setting, so the request can go again without it.
    var effortRejected = false
}

enum StreamPiece: Sendable, Hashable { case text(String), thinking(String), toolStarted(String) }

/// Builds requests and reads replies for one provider. Holds no state and does no networking.
protocol Provider: Sendable {
    func request(_ turn: Turn, _ credential: Credential) -> URLRequest
    func reader(_ model: ModelInfo) -> ReplyReader
    func modelsRequest(_ credential: Credential) -> URLRequest
    func models(_ json: JSONValue) -> [ModelInfo]
}

protocol ReplyReader {
    mutating func read(_ event: JSONValue) throws -> [StreamPiece]
    /// The finished message, or an error when the stream ended early.
    mutating func finish() throws -> ChatMessage
}

enum Providers {
    static func get(_ id: ProviderID) -> Provider {
        switch id { case .claude: ClaudeProvider(); case .chatgpt: OpenAIProvider(); case .gemini: GeminiProvider(); case .claudeCode: ClaudeProvider() }
    }
    static func post(_ url: String, _ headers: [String: String], _ body: JSONValue) -> URLRequest {
        var r = URLRequest(url: URL(string: url)!)
        r.httpMethod = "POST"
        r.timeoutInterval = 600
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        r.httpBody = body.data
        return r
    }
    static func get(_ url: String, _ headers: [String: String]) -> URLRequest {
        var r = URLRequest(url: URL(string: url)!)
        r.timeoutInterval = 30
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        return r
    }
    /// Same model as before means its own message can be replayed as it was.
    static func canReplay(_ m: ChatMessage, _ model: ModelInfo) -> Bool { !m.raw.isEmpty && m.model?.id == model.id && !m.stopped }

    static func error(_ status: Int, _ body: Data, retryAfter: String?, _ id: ProviderID) -> ProviderError {
        let j = JSONValue.parse(body)
        let e = j?["error"] ?? j?[0]?["error"]
        let code = e?["code"]?.stringValue ?? e?["type"]?.stringValue ?? e?["status"]?.stringValue ?? ""
        let said = e?["message"]?.stringValue ?? j?["detail"]?.stringValue ?? ""
        let low = said.lowercased()
        let wait = retryAfter.flatMap(Double.init)
        switch code {
        case "subscription_sharing_usage_limit_exceeded":
            return .init(kind: .limit, message: "Your ChatGPT plan has no usage left for this app right now. Check Usage in ChatGPT settings.")
        case "subscription_sharing_user_not_eligible":
            return .init(kind: .signIn, message: "This ChatGPT account cannot share its plan with other apps. It needs Plus or Pro. You can use an OpenAI API key instead.")
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable":
            return .init(kind: .busy, message: "OpenAI could not check your plan just now.", retryAfter: wait)
        case "insufficient_quota":
            return .init(kind: .limit, message: "This OpenAI key has no credit left.")
        default: break
        }
        switch status {
        case 400 where low.contains("effort") || low.contains("thinking") || low.contains("reasoning"):
            return .init(kind: .other, message: said, effortRejected: true)
        case 400 where low.contains("api key") || low.contains("api_key"), 401, 403:
            return .init(kind: .signIn, message: "\(id.maker) did not accept this sign-in. " + (said.isEmpty ? "Check it in Accounts." : said))
        case 400 where low.contains("too long") || low.contains("context") || low.contains("token count"), 413:
            return .init(kind: .tooLong, message: "This chat is too long for the model. Start a new chat.")
        case 429:
            return .init(kind: .busy, message: said.isEmpty ? "\(id.maker) is limiting requests." : said, retryAfter: wait)
        case 500...599:
            return .init(kind: .busy, message: "\(id.maker) is having trouble (\(status)).", retryAfter: wait)
        default:
            return .init(kind: .other, message: said.isEmpty ? "\(id.maker) answered with error \(status)." : said)
        }
    }
}

// MARK: - Claude

struct ClaudeProvider: Provider {
    static let version = "2026-10-21"
    private func headers(_ c: Credential) -> [String: String] { ["x-api-key": c.secret, "anthropic-version": Self.version] }

    func request(_ t: Turn, _ c: Credential) -> URLRequest {
        var msgs: [JSONValue] = t.messages.compactMap { m in
            switch m.role {
            case .user: return m.text.isEmpty ? nil : ["role": "user", "content": [["type": "text", "text": .string(m.text)]]]
            case .tool:
                return ["role": "user", "content": .array(m.results.map {
                    ["type": "tool_result", "tool_use_id": .string($0.callID), "content": .string($0.text), "is_error": .bool($0.isError)]
                })]
            case .assistant:
                if Providers.canReplay(m, t.model) { return ["role": "assistant", "content": .array(m.raw)] }
                var parts: [JSONValue] = m.text.isEmpty ? [] : [["type": "text", "text": .string(m.text)]]
                parts += m.calls.map { ["type": "tool_use", "id": .string($0.id), "name": .string($0.name), "input": $0.input] }
                return parts.isEmpty ? nil : ["role": "assistant", "content": .array(parts)]
            }
        }
        // Cache everything up to the newest message, so long chats stay cheap.
        if let last = msgs.indices.last, case .array(var parts)? = msgs[last]["content"], let p = parts.indices.last {
            parts[p]["cache_control"] = ["type": "ephemeral"]
            msgs[last]["content"] = .array(parts)
        }
        var body: JSONValue = [
            "model": .string(t.model.name), "max_tokens": 32000, "stream": true,
            "system": [["type": "text", "text": .string(t.system), "cache_control": ["type": "ephemeral"]]],
            "messages": .array(msgs),
            "tools": .array(Tools.all.map { ["name": .string($0.name), "description": .string($0.about), "input_schema": $0.schema] }),
        ]
        if let e = t.effort { body["output_config"] = ["effort": .string(e.rawValue)] }
        return Providers.post("https://api.anthropic.com/v1/messages", headers(c), body)
    }
    func modelsRequest(_ c: Credential) -> URLRequest { Providers.get("https://api.anthropic.com/v1/models?limit=100", headers(c)) }
    func models(_ j: JSONValue) -> [ModelInfo] {
        (j["data"]?.arrayValue ?? []).compactMap { m in
            guard let id = m["id"]?.stringValue else { return nil }
            let name = m["display_name"]?.stringValue ?? id
            return ModelInfo(provider: .claude, name: id, title: name.replacingOccurrences(of: "Claude ", with: ""), contextSize: m["max_input_tokens"]?.intValue)
        }
    }
    func reader(_ model: ModelInfo) -> ReplyReader { Reader(model: model) }

    struct Reader: ReplyReader {
        let model: ModelInfo
        var blocks: [Int: JSONValue] = [:]
        var inputs: [Int: String] = [:]
        var usage = Usage()
        var stop: String?

        mutating func read(_ e: JSONValue) throws -> [StreamPiece] {
            let i = e["index"]?.intValue ?? 0
            switch e["type"]?.stringValue {
            case "message_start":
                let u = e["message"]?["usage"]
                usage.input = ["input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"].reduce(0) { $0 + (u?[$1]?.intValue ?? 0) }
                usage.cached = u?["cache_read_input_tokens"]?.intValue
            case "content_block_start":
                guard let b = e["content_block"] else { break }
                blocks[i] = b
                if b["type"]?.stringValue == "tool_use" { inputs[i] = ""; return [.toolStarted(b["name"]?.stringValue ?? "")] }
                if let t = b["text"]?.stringValue, !t.isEmpty { return [.text(t)] }
            case "content_block_delta":
                guard let d = e["delta"] else { break }
                func grow(_ key: String) -> String {
                    let s = d[key]?.stringValue ?? ""
                    let was = blocks[i]?[key]?.stringValue ?? ""
                    blocks[i]?[key] = .string(was + s)
                    return s
                }
                switch d["type"]?.stringValue {
                case "text_delta": return [.text(grow("text"))]
                case "thinking_delta": return [.thinking(grow("thinking"))]
                case "signature_delta": _ = grow("signature")
                case "input_json_delta": inputs[i, default: ""] += d["partial_json"]?.stringValue ?? ""
                default: break
                }
            case "content_block_stop":
                if let s = inputs[i], !s.isEmpty { blocks[i]?["input"] = JSONValue.parse(s) ?? [:] }
            case "message_delta":
                stop = e["delta"]?["stop_reason"]?.stringValue ?? stop
                usage.output = e["usage"]?["output_tokens"]?.intValue ?? usage.output
            case "error":
                let kind = e["error"]?["type"]?.stringValue
                throw ProviderError(kind: kind == "overloaded_error" || kind == "api_error" || kind == "rate_limit_error" ? .busy : .other,
                                    message: e["error"]?["message"]?.stringValue ?? "Claude stopped with an error.")
            default: break
            }
            return []
        }
        mutating func finish() throws -> ChatMessage {
            guard let stop else { throw ProviderError(kind: .network, message: "The connection dropped before Claude finished.") }
            var m = ChatMessage(role: .assistant, model: model, usage: usage)
            m.raw = blocks.keys.sorted().map { blocks[$0]! }
            for b in m.raw {
                switch b["type"]?.stringValue {
                case "text": m.text += b["text"]?.stringValue ?? ""
                case "thinking": m.thinking += b["thinking"]?.stringValue ?? ""
                case "tool_use": m.calls.append(ToolCall(id: b["id"]?.stringValue ?? "", name: b["name"]?.stringValue ?? "", input: b["input"] ?? [:]))
                default: break
                }
            }
            switch stop {
            case "max_tokens":
                // The last tool call may be cut in half, so none of them run.
                m.calls = []; m.raw = []
                m.text += (m.text.isEmpty ? "" : "\n\n") + "(The reply hit its length limit.)"
            case "model_context_window_exceeded": throw ProviderError(kind: .tooLong, message: "This chat is too long for the model. Start a new chat.")
            case "refusal": throw ProviderError(kind: .refused, message: "Claude declined to answer this.")
            default: break
            }
            return m
        }
    }
}

// MARK: - OpenAI

struct OpenAIProvider: Provider {
    private func headers(_ c: Credential) -> [String: String] { ["Authorization": "Bearer " + c.secret] }

    func request(_ t: Turn, _ c: Credential) -> URLRequest {
        var input: [JSONValue] = []
        for m in t.messages {
            switch m.role {
            case .user: if !m.text.isEmpty { input.append(["role": "user", "content": [["type": "input_text", "text": .string(m.text)]]]) }
            case .tool:
                input += m.results.map { ["type": "function_call_output", "call_id": .string($0.callID), "output": .string($0.text)] }
            case .assistant:
                if Providers.canReplay(m, t.model) { input += m.raw; continue }
                if !m.text.isEmpty { input.append(["role": "assistant", "content": [["type": "output_text", "text": .string(m.text)]]]) }
                input += m.calls.map { ["type": "function_call", "call_id": .string($0.id), "name": .string($0.name), "arguments": .string($0.input.text)] }
            }
        }
        // Nothing is stored at OpenAI, so reasoning comes back encrypted and is sent again next turn.
        var body: JSONValue = [
            "model": .string(t.model.name), "instructions": .string(t.system), "input": .array(input),
            "stream": true, "store": false, "include": ["reasoning.encrypted_content"],
            "tools": .array(Tools.all.map {
                ["type": "function", "name": .string($0.name), "description": .string($0.about), "parameters": $0.schema, "strict": false]
            }),
        ]
        if let e = t.effort { body["reasoning"] = ["effort": .string(e.rawValue)] }
        return Providers.post("https://api.openai.com/v1/responses", headers(c), body)
    }
    func modelsRequest(_ c: Credential) -> URLRequest { Providers.get("https://api.openai.com/v1/models", headers(c)) }
    func models(_ j: JSONValue) -> [ModelInfo] {
        // A ChatGPT plan gets a short list with names. An API key gets every model there is.
        if let list = j["models"]?.arrayValue {
            return list.compactMap { m in
                guard let slug = m["slug"]?.stringValue, m["visibility"]?.stringValue == "list" else { return nil }
                return ModelInfo(provider: .chatgpt, name: slug, title: m["display_name"]?.stringValue ?? slug, contextSize: m["context_window"]?.intValue)
            }
        }
        let skip = ["audio", "realtime", "image", "tts", "transcribe", "search", "embedding", "instruct", "moderation", "gpt-3", "gpt-4"]
        return (j["data"]?.arrayValue ?? [])
            .sorted { ($0["created"]?.intValue ?? 0) > ($1["created"]?.intValue ?? 0) }
            .compactMap { $0["id"]?.stringValue }
            .filter { id in id.hasPrefix("gpt-") && !skip.contains { id.contains($0) } && id.range(of: "-\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) == nil }
            .map { ModelInfo(provider: .chatgpt, name: $0, title: $0.replacingOccurrences(of: "gpt-", with: "GPT-"), contextSize: nil) }
    }
    func reader(_ model: ModelInfo) -> ReplyReader { Reader(model: model) }

    struct Reader: ReplyReader {
        let model: ModelInfo
        var items: [Int: JSONValue] = [:]
        var usage = Usage()
        var ended = false, cut = false, refused = false

        mutating func read(_ e: JSONValue) throws -> [StreamPiece] {
            switch e["type"]?.stringValue {
            case "response.output_text.delta": return [.text(e["delta"]?.stringValue ?? "")]
            case "response.refusal.delta": refused = true; return [.text(e["delta"]?.stringValue ?? "")]
            case "response.reasoning_summary_text.delta": return [.thinking(e["delta"]?.stringValue ?? "")]
            case "response.output_item.added":
                if e["item"]?["type"]?.stringValue == "function_call" { return [.toolStarted(e["item"]?["name"]?.stringValue ?? "")] }
            case "response.output_item.done":
                // IDs point at stored items. Nothing is stored, so they must not be sent back.
                if var item = e["item"] { item["id"] = nil; item["status"] = nil; items[e["output_index"]?.intValue ?? items.count] = item }
            case "response.completed", "response.incomplete":
                ended = true
                cut = e["type"] == "response.incomplete"
                usage.input = e["response"]?["usage"]?["input_tokens"]?.intValue ?? 0
                usage.output = e["response"]?["usage"]?["output_tokens"]?.intValue ?? 0
                usage.cached = e["response"]?["usage"]?["input_tokens_details"]?["cached_tokens"]?.intValue
            case "response.failed", "error":
                let err = e["response"]?["error"] ?? e["error"] ?? e
                let code = err["code"]?.stringValue ?? ""
                throw ProviderError(kind: code.contains("rate_limit") || code == "server_error" ? .busy : code.contains("context_length") ? .tooLong : .other,
                                    message: err["message"]?.stringValue ?? "ChatGPT stopped with an error.")
            default: break
            }
            return []
        }
        mutating func finish() throws -> ChatMessage {
            guard ended else { throw ProviderError(kind: .network, message: "The connection dropped before ChatGPT finished.") }
            var m = ChatMessage(role: .assistant, model: model, usage: usage)
            m.raw = items.keys.sorted().map { items[$0]! }
            for it in m.raw {
                switch it["type"]?.stringValue {
                case "message":
                    for c in it["content"]?.arrayValue ?? [] { m.text += c["text"]?.stringValue ?? c["refusal"]?.stringValue ?? "" }
                case "reasoning":
                    for c in it["summary"]?.arrayValue ?? [] { m.thinking += c["text"]?.stringValue ?? "" }
                case "function_call":
                    m.calls.append(ToolCall(id: it["call_id"]?.stringValue ?? "", name: it["name"]?.stringValue ?? "",
                                            input: JSONValue.parse(it["arguments"]?.stringValue ?? "") ?? [:]))
                default: break
                }
            }
            if cut {
                m.calls = []; m.raw = []
                m.text += (m.text.isEmpty ? "" : "\n\n") + "(The reply hit its length limit.)"
            }
            return m
        }
    }
}

// MARK: - Gemini

struct GeminiProvider: Provider {
    private func headers(_ c: Credential) -> [String: String] { ["x-goog-api-key": c.secret] }
    private let base = "https://generativelanguage.googleapis.com/v1beta/models"

    func request(_ t: Turn, _ c: Credential) -> URLRequest {
        let contents: [JSONValue] = t.messages.compactMap { m in
            switch m.role {
            case .user: return m.text.isEmpty ? nil : ["role": "user", "parts": [["text": .string(m.text)]]]
            case .tool:
                return ["role": "user", "parts": .array(m.results.map { r in
                    var f: JSONValue = ["name": .string(r.name), "response": [r.isError ? "error" : "result": .string(r.text)]]
                    if !r.callID.hasPrefix("local-") { f["id"] = .string(r.callID) }
                    return ["functionResponse": f]
                })]
            case .assistant:
                if Providers.canReplay(m, t.model) { return ["role": "model", "parts": .array(m.raw)] }
                // Calls made by another model have no signature here, so they are told as text instead.
                let told = m.calls.map { "[Called \($0.name) with \($0.input.text)]" }
                let text = ([m.text] + told).filter { !$0.isEmpty }.joined(separator: "\n")
                return text.isEmpty ? nil : ["role": "model", "parts": [["text": .string(text)]]]
            }
        }
        var body: JSONValue = [
            "systemInstruction": ["parts": [["text": .string(t.system)]]],
            "contents": .array(retell(contents, t)),
            "tools": [["functionDeclarations": .array(Tools.all.map {
                ["name": .string($0.name), "description": .string($0.about), "parameters": $0.schema]
            })]],
        ]
        if let e = t.effort { body["generationConfig"] = ["thinkingConfig": ["thinkingLevel": .string(e.rawValue)]] }
        return Providers.post("\(base)/\(t.model.name):streamGenerateContent?alt=sse", headers(c), body)
    }
    /// Results must follow a real functionCall. Where the call was told as text, the result is too.
    private func retell(_ contents: [JSONValue], _ t: Turn) -> [JSONValue] {
        var out: [JSONValue] = []
        for c in contents {
            let parts = c["parts"]?.arrayValue ?? []
            let called = out.last?["parts"]?.arrayValue?.contains { $0["functionCall"] != nil } ?? false
            if parts.contains(where: { $0["functionResponse"] != nil }), !called {
                let text = parts.compactMap { $0["functionResponse"]?["response"]?.text }.joined(separator: "\n")
                out.append(["role": "user", "parts": [["text": .string("[Tool results]\n" + text)]]])
            } else { out.append(c) }
        }
        return out
    }
    func modelsRequest(_ c: Credential) -> URLRequest { Providers.get("\(base)?pageSize=1000", headers(c)) }
    func models(_ j: JSONValue) -> [ModelInfo] {
        let skip = ["image", "tts", "embedding", "live", "audio", "robotics", "computer-use", "banana", "learnlm", "gemma", "-latest", "-1.", "-2.0"]
        return (j["models"]?.arrayValue ?? []).compactMap { m -> ModelInfo? in
            guard let full = m["name"]?.stringValue,
                  (m["supportedGenerationMethods"]?.arrayValue ?? []).contains("generateContent") else { return nil }
            let id = full.replacingOccurrences(of: "models/", with: "")
            guard id.hasPrefix("gemini-"), !skip.contains(where: { id.contains($0) }) else { return nil }
            return ModelInfo(provider: .gemini, name: id, title: (m["displayName"]?.stringValue ?? id).replacingOccurrences(of: "Gemini ", with: ""),
                             contextSize: m["inputTokenLimit"]?.intValue)
        }.sorted { $0.name.compare($1.name, options: .numeric) == .orderedDescending }
    }
    func reader(_ model: ModelInfo) -> ReplyReader { Reader(model: model) }

    struct Reader: ReplyReader {
        let model: ModelInfo
        var parts: [JSONValue] = []
        var usage = Usage()
        var stop: String?

        mutating func read(_ e: JSONValue) throws -> [StreamPiece] {
            if let err = e["error"] { throw ProviderError(kind: .other, message: err["message"]?.stringValue ?? "Gemini stopped with an error.") }
            if let b = e["promptFeedback"]?["blockReason"]?.stringValue { throw ProviderError(kind: .refused, message: "Gemini declined to answer this (\(b)).") }
            if let u = e["usageMetadata"] {
                usage.input = u["promptTokenCount"]?.intValue ?? usage.input
                usage.output = (u["candidatesTokenCount"]?.intValue ?? 0) + (u["thoughtsTokenCount"]?.intValue ?? 0)
            }
            guard let c = e["candidates"]?[0] else { return [] }
            var out: [StreamPiece] = []
            for p in c["content"]?["parts"]?.arrayValue ?? [] {
                let thought = p["thought"]?.boolValue ?? false
                if let t = p["text"]?.stringValue, !t.isEmpty { out.append(thought ? .thinking(t) : .text(t)) }
                if let f = p["functionCall"] { out.append(.toolStarted(f["name"]?.stringValue ?? "")) }
                // Join plain text pieces. Anything carrying a signature stays exactly as it came.
                if let t = p["text"]?.stringValue, p["thoughtSignature"] == nil, let last = parts.last, let was = last["text"]?.stringValue,
                   last["thoughtSignature"] == nil, (last["thought"]?.boolValue ?? false) == thought {
                    parts[parts.count - 1]["text"] = .string(was + t)
                } else { parts.append(p) }
            }
            if let r = c["finishReason"]?.stringValue { stop = r }
            return out
        }
        mutating func finish() throws -> ChatMessage {
            guard let stop else { throw ProviderError(kind: .network, message: "The connection dropped before Gemini finished.") }
            var m = ChatMessage(role: .assistant, model: model, usage: usage)
            m.raw = parts
            for (n, p) in parts.enumerated() {
                if let t = p["text"]?.stringValue { if p["thought"]?.boolValue == true { m.thinking += t } else { m.text += t } }
                if let f = p["functionCall"] {
                    let id = f["id"]?.stringValue
                    m.calls.append(ToolCall(id: id ?? "local-\(m.id.uuidString)-\(n)", name: f["name"]?.stringValue ?? "", input: f["args"] ?? [:], madeUpID: id == nil))
                }
            }
            switch stop {
            case "STOP", "FINISH_REASON_UNSPECIFIED": break
            case "MAX_TOKENS":
                m.calls = []; m.raw = []
                m.text += (m.text.isEmpty ? "" : "\n\n") + "(The reply hit its length limit.)"
            case "MALFORMED_FUNCTION_CALL", "UNEXPECTED_TOOL_CALL": throw ProviderError(kind: .busy, message: "Gemini sent a broken tool call.")
            default: throw ProviderError(kind: .refused, message: "Gemini stopped early (\(stop)).")
            }
            return m
        }
    }
}
