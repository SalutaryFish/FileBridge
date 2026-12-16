import Foundation

enum AgentEvent: Sendable {
    case piece(StreamPiece)
    /// A partial reply was thrown away because the request is being sent again.
    case restarted(String)
    case message(ChatMessage)
    case toolRunning(ToolCall)
    case waiting(ToolCall, Proposal)
    case toolDone(ToolResult)
}

/// What the person did with a change that needed approval.
enum Decision: Sendable {
    case saved(String)
    case failed(GateError)
    case declined(String)
}

/// Runs one message to its end: ask the model, run its tools through the gate, repeat.
struct Agent: Sendable {
    var gate: Gate
    var transport: Transport
    /// Asked again on every request, so an expired sign-in can renew itself.
    var credential: @Sendable (ProviderID) async throws -> Credential
    var decide: @Sendable (Proposal) async -> Decision
    var sleep: @Sendable (Double) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1e9)) }
    var maxSteps = 60

    func run(_ session: ChatSession, emit: @Sendable (AgentEvent) async -> Void) async throws {
        guard let model = session.model else { throw ProviderError(kind: .signIn, message: "Choose a model first.") }
        var messages = session.messages
        await gate.beginRun(session.id)
        for _ in 0..<maxSteps {
            let turn = Turn(model: model, effort: session.effort, system: Tools.instructions(session.mode), messages: messages)
            let reply = try await ask(turn, emit)
            messages.append(reply)
            await emit(.message(reply))
            if reply.calls.isEmpty { return }

            var results: [ToolResult] = []
            for call in reply.calls {
                try Task.checkCancellation()
                await emit(.toolRunning(call))
                var r = ToolResult(callID: call.id, name: call.name, text: "", isError: false)
                switch await gate.call(call.name, call.input, session: session.id, agent: model.provider.title, mode: session.mode) {
                case .done(let t): r.text = t
                case .refused(let e): (r.text, r.isError) = ("\(e.code.rawValue): \(e.message)", true)
                case .ask(let p):
                    await emit(.waiting(call, p))
                    switch await decide(p) {
                    case .saved(let t): (r.text, r.decision) = (t, "Approved")
                    case .failed(let e): (r.text, r.isError) = ("\(e.code.rawValue): \(e.message)", true)
                    case .declined(let note):
                        (r.isError, r.decision) = (true, "Declined")
                        r.text = "DECLINED: The person said no to this change." + (note.isEmpty ? "" : " They said: \(note)")
                    }
                }
                try Task.checkCancellation()
                results.append(r)
                await emit(.toolDone(r))
            }
            let m = ChatMessage(role: .tool, results: results)
            messages.append(m)
            await emit(.message(m))
        }
        throw ProviderError(kind: .other, message: "Stopped after \(maxSteps) steps. Send a message to carry on.")
    }

    private func ask(_ first: Turn, _ emit: @Sendable (AgentEvent) async -> Void) async throws -> ChatMessage {
        var turn = first, tries = 0
        let id = turn.model.provider, provider = Providers.get(id)
        while true {
            var heard = false
            do {
                let reply = try await transport.send(provider.request(turn, try await credential(id)))
                guard reply.status == 200 else {
                    var body = Data()
                    for try await d in reply.body where body.count < 100_000 { body.append(d) }
                    throw Providers.error(reply.status, body, retryAfter: reply.headers["retry-after"], id)
                }
                var events = EventReader(), reader = provider.reader(turn.model)
                for try await d in reply.body {
                    for e in events.push(d) { for p in try reader.read(e) { heard = true; await emit(.piece(p)) } }
                }
                for e in events.end() { for p in try reader.read(e) { await emit(.piece(p)) } }
                try Task.checkCancellation()
                return try reader.finish()
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                let e = error as? ProviderError ?? ProviderError(kind: .network, message: "No connection to \(id.maker). \(error.localizedDescription)")
                if e.effortRejected, turn.effort != nil { turn.effort = nil; continue }
                tries += 1
                guard e.kind == .busy || e.kind == .network, tries <= 3, (e.retryAfter ?? 0) <= 60 else { throw e }
                if heard || tries > 0 { await emit(.restarted(e.message)) }
                try await sleep(e.retryAfter ?? pow(2, Double(tries)))
            }
        }
    }
}
