import Foundation

/// Runs chats on the real Claude Code in Linux. It signs in with whatever the person set up there in the
/// Terminal; File-Bridge never sees that. See ClaudeCode.swift for what it is told and what it may use.
///
/// Starting it takes a few seconds, so it stays open between messages and only the first one waits.
@MainActor
final class ClaudeCodeChats {
    private final class Program {
        let key = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        let session: UUID, model: String, effort: Effort
        var turn: AsyncThrowingStream<AgentEvent, Error>.Continuation?
        var stopping = false
        var used = Date()
        init(session: UUID, model: String, effort: Effort) { (self.session, self.model, self.effort) = (session, model, effort) }
    }
    private let linux: LinuxMachine
    private var programs: [UUID: Program] = [:]
    /// The plan's limits, reported after each reply.
    var limits: (PlanLimits) -> Void = { _ in }

    init(linux: LinuxMachine) { self.linux = linux }

    /// Sends one message and hands over what comes back until the answer is complete.
    func run(_ s: ChatSession, _ text: String, session: UUID, resume: Bool, address: String, code: () async -> String,
             emit: (AgentEvent) async -> Void) async throws {
        guard let model = s.model else { return }
        guard await linux.exists(ClaudeCode.program) else {
            throw ProviderError(kind: .signIn, message: "Claude Code is not in Linux yet. Open the Terminal and choose Install Claude Code.")
        }
        let p: Program
        if let old = programs[s.id], old.model == model.name, old.effort == s.effort, old.session == session { p = old } else {
            await end(s.id)
            // Each takes a few hundred megabytes, so only the newest stays open.
            for id in programs.filter({ $0.value.turn == nil }).map(\.key) { await end(id) }
            p = Program(session: session, model: model.name, effort: s.effort)
            try await start(p, s, resume, address, await code())
            programs[s.id] = p
        }
        let (events, turn) = AsyncThrowingStream.makeStream(of: AgentEvent.self)
        (p.turn, p.stopping, p.used) = (turn, false, Date())
        await linux.pipes.send(p.key, ClaudeCode.say(text))
        try await withTaskCancellationHandler {
            for try await e in events { await emit(e) }
        } onCancel: {
            Task { @MainActor [weak self] in await self?.interrupt(s.id, p) }
        }
        if p.stopping { throw CancellationError() }
    }

    private func start(_ p: Program, _ s: ChatSession, _ resume: Bool, _ address: String, _ code: String) async throws {
        let start = ClaudeCode.Start(key: p.key, session: p.session, resume: resume, model: p.model, effort: p.effort, instructions: Tools.instructions(s.mode))
        try await linux.write(start.config, ClaudeCode.config(url: address, code: code))
        let printed = await linux.pipes.open(p.key), chat = s.id, model = s.model!
        let ended = try await linux.spawn("/bin/sh", ["-c", ClaudeCode.command(start)], ClaudeCode.environment)
        // However it ends, the chat hears about it. Without this, a program that never got going would leave it waiting.
        Task { [linux, key = p.key] in await ended(); await linux.pipes.ended(key) }
        Task { [weak self] in
            var reader = ClaudeCodeReader(model: model)
            for await d in printed { self?.take(reader.push(d), p) }
            // It ended by itself. Its own last words say why.
            let why = await self?.linux.read(ClaudeCode.log).map { String(decoding: $0.suffix(400), as: UTF8.self) } ?? ""
            p.turn?.finish(throwing: ClaudeCodeReader.problem(why.trimmingCharacters(in: .whitespacesAndNewlines)))
            p.turn = nil
            if self?.programs[chat] === p { self?.programs[chat] = nil }
        }
    }
    private func take(_ all: [ClaudeCodeReader.Out], _ p: Program) {
        for o in all {
            switch o {
            case .event(let e): p.turn?.yield(e)
            case .limits(let l): limits(l)
            case .finished(let problem):
                if let problem, !p.stopping { p.turn?.finish(throwing: problem) } else { p.turn?.finish() }
                p.turn = nil
            }
        }
    }

    private func interrupt(_ chat: UUID, _ p: Program) async {
        guard p.turn != nil else { return }
        p.stopping = true
        await linux.pipes.send(p.key, ClaudeCode.interrupt(UUID().uuidString))
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        if p.stopping, p.turn != nil { await end(chat) }
    }
    /// Closes the program of one chat.
    func end(_ chat: UUID) async {
        guard let p = programs.removeValue(forKey: chat) else { return }
        let busy = p.turn != nil
        p.turn?.finish()
        p.turn = nil
        await linux.pipes.close(p.key)
        if busy { _ = try? await linux.spawn("/bin/sh", ["-c", ClaudeCode.kill(p.session)], ClaudeCode.environment) }
    }
    func endAll() async { for id in Array(programs.keys) { await end(id) } }
}
