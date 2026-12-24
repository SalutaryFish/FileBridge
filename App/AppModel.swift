import Foundation
import Observation
import UIKit

/// What one chat is doing right now.
struct LiveRun {
    var started = Date()
    var text = ""
    var thinking = ""
    var status = "Thinking"
    var running: ToolCall?
    var waiting: UUID?
    var done: [ToolResult] = []
}

@MainActor @Observable
final class AppModel {
    enum Tab: String, CaseIterable { case chat = "Chat", terminal = "Terminal", bridge = "Bridge", review = "Review", access = "Access", safety = "Safety" }

    /// One full screen. Accounts sits on top of the tabs but is a place like any other. A folder or
    /// file of a place opens on top too, so a back swipe walks up through the folders.
    enum Screen: Hashable {
        case tab(Tab), accounts, folder(place: UUID, path: String), file(place: UUID, path: String)
        var isFiles: Bool { switch self { case .folder, .file: true; default: false } }
    }
    struct Spot: Hashable { var screen: Screen; var chat: UUID? }

    // Screen state
    private(set) var screen = Screen.tab(.chat)
    /// Where you came from, newest last. A swipe from the left edge walks back through it.
    private(set) var trail: [Spot] = []
    /// Screens opened so far. They stay alive, so scroll positions and half-typed text survive a switch.
    private(set) var visited: [Screen] = [.tab(.chat)]
    var drafts: [UUID: String] = [:]
    /// 0 is closed, 1 is open. In between while a finger is on it.
    var drawer: CGFloat = 0
    var locked = true
    var setupDone = UserDefaults.standard.bool(forKey: "setupDone") { didSet { UserDefaults.standard.set(setupDone, forKey: "setupDone") } }
    var notice: String?

    // Data
    private(set) var accounts: [ProviderID: Accounts.Kind] = [:]
    private(set) var models: [ProviderID: [ModelInfo]] = [:]
    private(set) var sessions: [ChatSession] = []
    var currentID: UUID?
    private(set) var live: [UUID: LiveRun] = [:]
    private(set) var gateState = GateState()
    private(set) var proposals: [Proposal] = []
    private(set) var fatal: String?
    // Bridge
    private(set) var computers: [Computer] = []
    private(set) var serving = false
    private(set) var addresses: [LocalAddress] = []
    /// Shown once, right after a computer is added.
    var newCode: (id: UUID, code: String)?
    private(set) var sources: [UUID: String] = [:]
    private(set) var approving: UUID?

    @ObservationIgnored private var unlocking = false
    @ObservationIgnored private let web = WebTransport()
    @ObservationIgnored private let store: Accounts
    @ObservationIgnored private var gate: Gate?
    let linux = LinuxMachine()
    @ObservationIgnored private var bridge: Bridge?
    @ObservationIgnored private var localListener: BridgeListener?
    @ObservationIgnored private var listener: BridgeListener?
    @ObservationIgnored private var wantsBridge = false
    @ObservationIgnored private var login: ChatGPTLogin?
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var answers: [UUID: CheckedContinuation<Decision, Never>] = [:]
    @ObservationIgnored private let folder = URL.applicationSupportDirectory.appending(path: "FileBridge")
    @ObservationIgnored private let presence = FaceID()

    init() { store = Accounts(web: web) }

    // MARK: Start and lock

    func unlock() async {
        guard locked, !unlocking else { return }
        unlocking = true
        defer { unlocking = false }
        guard await presence.confirm("Open File-Bridge") else { return }
        if gate == nil { await load() }
        locked = false
        if wantsBridge { startBridge() }
        if linux.state == .running { startLocal(); linux.resume() }
    }
    /// iOS freezes the app soon after it leaves the screen, so the bridge closes cleanly and reopens after unlock.
    func lock() {
        locked = true
        drawer = 0
        stopListening()
        localListener?.stop()
        localListener = nil
        linux.pause()
    }

    // MARK: Getting around

    var tab: Tab? { if case .tab(let t) = screen { return t }; return nil }
    private var spot: Spot { Spot(screen: screen, chat: currentID) }
    private func show(_ s: Spot) {
        if s.chat.map({ index($0) != nil }) ?? false { currentID = s.chat }
        screen = s.screen
        if !visited.contains(s.screen) { visited.append(s.screen) }
        // Folders and files you left behind close, so the next visit shows them as they are now.
        visited.removeAll { v in v.isFiles && v != screen && !trail.contains { $0.screen == v } }
    }
    func go(_ s: Screen, chat: UUID? = nil) {
        let next = Spot(screen: s, chat: chat ?? currentID)
        drawer = 0
        guard next != spot else { return }
        trail.append(spot)
        if trail.count > 40 { trail.removeFirst() }
        show(next)
    }
    func go(_ t: Tab) { go(.tab(t)) }
    /// The screen a back swipe would show, skipping chats that were deleted.
    var previous: Spot? {
        trail.last { s in s != spot && (s.chat == nil || s.chat == currentID || index(s.chat) != nil) }
    }
    func back() {
        guard let p = previous, let i = trail.lastIndex(of: p) else { return }
        trail.removeSubrange(i...)
        show(p)
    }
    func step(_ by: Int) {
        let all = Tab.allCases
        guard let t = tab, let i = all.firstIndex(of: t), all.indices.contains(i + by) else { return }
        go(all[i + by])
    }
    private func load() async {
        Files.clearOldCopies()
        do {
            let chats = folder.appending(path: "chats")
            try FileManager.default.createDirectory(at: chats, withIntermediateDirectories: true)
            gate = try Gate(store: folder.appending(path: "gate"), own: folder, opener: DeviceOpener(), presence: presence)
            bridge = try Bridge(file: folder.appending(path: "gate/bridge.json"), gate: gate!, presence: presence) { [weak self] in await self?.bridgeChanged() }
            computers = await bridge!.computers
            sessions = try FileManager.default.contentsOfDirectory(at: chats, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "json" }
                .compactMap { try? JSONDecoder().decode(ChatSession.self, from: Data(contentsOf: $0)) }
                .map { var s = $0; s.closeOpenCalls(); return s }
                .sorted { $0.updated > $1.updated }
        } catch {
            fatal = "The saved rules could not be read, so agents stay locked out. \(error.localizedDescription)"
        }
        accounts = await store.kinds()
        await refresh()
        for p in accounts.keys { await loadModels(p) }
        if sessions.isEmpty { addChat() } else { currentID = sessions[0].id }
        // Without a key there is nothing to chat with, so start where the computers are.
        if setupDone, accounts.isEmpty { show(Spot(screen: .tab(.bridge), chat: currentID)) }
    }
    func refresh() async {
        guard let gate else { return }
        gateState = await gate.state
        proposals = await gate.proposals
        for p in proposals where sources[p.session] == nil {
            if let n = await bridge?.name(session: p.session) { sources[p.session] = n }
        }
    }

    // MARK: Accounts

    var allModels: [ModelInfo] { ProviderID.allCases.flatMap { models[$0] ?? [] } }

    private func loadModels(_ p: ProviderID) async {
        guard let c = try? await store.credential(p), let list = try? await fetch(p, c) else { return }
        models[p] = list
        if let i = index(currentID), sessions[i].model == nil { sessions[i].model = favourite() }
    }
    private func fetch(_ p: ProviderID, _ c: Credential) async throws -> [ModelInfo] {
        let api = Providers.get(p)
        let r: (status: Int, data: Data, headers: [String: String])
        do { r = try await web.data(api.modelsRequest(c)) }
        catch { throw ProviderError(kind: .network, message: "No connection to \(p.maker). Check your internet and try again.") }
        guard r.status == 200, let j = JSONValue.parse(r.data) else { throw Providers.error(r.status, r.data, retryAfter: nil, p) }
        let list = api.models(j)
        guard !list.isEmpty else { throw ProviderError(kind: .other, message: "\(p.maker) accepted the sign-in but listed no chat models for it.") }
        return list
    }

    /// Returns what went wrong, or nil when connected. A key is only saved once it has worked.
    func connect(_ p: ProviderID, key raw: String) async -> String? {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let list = try await fetch(p, .key(key))
            try await store.saveKey(p, key)
            await connected(p, list)
            return nil
        } catch { return Self.words(error) }
    }
    func signInWithChatGPT() async -> String? {
        do {
            let l = ChatGPTLogin(web: web)
            login = l
            defer { login = nil }
            let t = try await l.run(hostID: store.hostID(), clientID: store.savedClient())
            guard t.canUsePlan else { return "You are signed in, but did not allow plan use. Try again and allow it, or use an API key." }
            let list = try await fetch(.chatgpt, .plan(t.access))
            try await store.saveTokens(t)
            await connected(.chatgpt, list)
            return nil
        } catch { return Self.words(error) }
    }
    private func connected(_ p: ProviderID, _ list: [ModelInfo]) async {
        models[p] = list
        accounts = await store.kinds()
        if let i = index(currentID), sessions[i].model == nil { sessions[i].model = favourite(p) }
    }
    func signOut(_ p: ProviderID) async {
        await store.signOut(p)
        models[p] = nil
        accounts = await store.kinds()
        for i in sessions.indices where sessions[i].model?.provider == p { sessions[i].model = favourite() }
    }
    private func favourite(_ p: ProviderID? = nil) -> ModelInfo? {
        if p == nil, let id = UserDefaults.standard.string(forKey: "model"), let m = allModels.first(where: { $0.id == id }) { return m }
        let pool = p.map { models[$0] ?? [] } ?? allModels
        return pool.first { $0.name.contains("opus") } ?? pool.first
    }
    static func words(_ e: Error) -> String {
        (e as? ProviderError)?.message ?? (e as? SignInError)?.message ?? (e as? GateError)?.message ?? e.localizedDescription
    }

    // MARK: Chats

    private func index(_ id: UUID?) -> Int? { sessions.firstIndex { $0.id == id } }
    var current: ChatSession? { index(currentID).map { sessions[$0] } }

    func newChat() { open(addChat()) }
    @discardableResult private func addChat() -> UUID {
        if let s = sessions.first(where: { $0.messages.isEmpty }) {
            if currentID == nil { currentID = s.id }
            return s.id
        }
        do {
            var s = ChatSession()
            s.model = current?.model ?? favourite()
            s.effort = current?.effort ?? .medium
            s.mode = current?.mode ?? .manual
            sessions.insert(s, at: 0)
            if currentID == nil { currentID = s.id }
            return s.id
        }
    }
    func open(_ id: UUID) { go(.tab(.chat), chat: id) }
    func setModel(_ m: ModelInfo) {
        guard let i = index(currentID) else { return }
        sessions[i].model = m
        UserDefaults.standard.set(m.id, forKey: "model")
        save(i)
    }
    func setEffort(_ e: Effort) { if let i = index(currentID) { sessions[i].effort = e; save(i) } }
    func setMode(_ m: Mode) { if let i = index(currentID) { sessions[i].mode = m; save(i) } }
    func delete(_ id: UUID) async {
        stop(id)
        sessions.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: file(id))
        try? await gate?.forgetSession(id)
        await refresh()
        drafts[id] = nil
        if currentID == id { currentID = nil; currentID = sessions.first?.id ?? addChat() }
    }
    private func file(_ id: UUID) -> URL { folder.appending(path: "chats/\(id.uuidString).json") }
    private func save(_ i: Int) {
        guard !sessions[i].messages.isEmpty else { return }
        do { try JSONEncoder().encode(sessions[i]).write(to: file(sessions[i].id), options: [.atomic, .completeFileProtection]) }
        catch { notice = "This chat could not be saved. \(error.localizedDescription)" }
    }

    func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let i = index(currentID), !text.isEmpty, live[sessions[i].id] == nil, let gate else { return }
        guard sessions[i].model != nil else { go(.accounts); return }
        sessions[i].closeOpenCalls()
        if sessions[i].messages.isEmpty { sessions[i].title = String(text.prefix(48)) }
        sessions[i].messages.append(.user(text))
        sessions[i].updated = Date()
        let s = sessions.remove(at: i)
        sessions.insert(s, at: 0)
        save(0)
        start(s, gate)
    }
    private func start(_ s: ChatSession, _ gate: Gate) {
        let id = s.id
        live[id] = LiveRun()
        notice = nil
        let store = self.store
        let agent = Agent(gate: gate, transport: web, credential: { try await store.credential($0) },
                          decide: { [weak self] p in await self?.wait(for: p) ?? .declined("") })
        let hold = UIApplication.shared.beginBackgroundTask(withName: "Agent run")
        tasks[id] = Task { [weak self] in
            do { try await agent.run(s) { [weak self] e in await self?.take(e, id) } }
            catch is CancellationError { self?.cutOff(id) }
            catch { self?.cutOff(id); self?.notice = Self.words(error) }
            self?.live[id] = nil
            self?.tasks[id] = nil
            await self?.refresh()
            UIApplication.shared.endBackgroundTask(hold)
        }
    }
    private func take(_ e: AgentEvent, _ id: UUID) async {
        guard let i = index(id) else { return }
        switch e {
        case .piece(.text(let t)): live[id]?.text += t; live[id]?.status = "Writing"
        case .piece(.thinking(let t)): live[id]?.thinking += t; live[id]?.status = "Thinking"
        case .piece(.toolStarted(let n)): live[id]?.status = Self.doing(n)
        case .restarted(let why): live[id]?.text = ""; live[id]?.thinking = ""; live[id]?.status = "Trying again. \(why)"
        case .message(let m):
            sessions[i].messages.append(m)
            sessions[i].updated = Date()
            live[id]?.text = ""; live[id]?.thinking = ""; live[id]?.status = "Thinking"
            live[id]?.done = []; live[id]?.running = nil
            save(i)
            await refresh()
        case .toolRunning(let c): live[id]?.running = c; live[id]?.status = Self.doing(c.name)
        case .waiting(_, let p): live[id]?.waiting = p.id; live[id]?.status = "Waiting for you"; await refresh()
        case .toolDone(let r): live[id]?.running = nil; live[id]?.waiting = nil; live[id]?.done.append(r)
        }
    }
    /// Keeps whatever was already on screen when a reply is stopped.
    private func cutOff(_ id: UUID) {
        guard let i = index(id) else { return }
        if let t = live[id]?.text, !t.isEmpty {
            sessions[i].messages.append(ChatMessage(role: .assistant, text: t, model: sessions[i].model, stopped: true))
        }
        // Some tools may have finished before Stop. Their real results are kept.
        if let last = sessions[i].messages.last, last.role == .assistant, !last.calls.isEmpty, let done = live[id]?.done, !done.isEmpty {
            let rest = last.calls.filter { c in !done.contains { $0.callID == c.id } }
            sessions[i].messages.append(ChatMessage(role: .tool, results: done + rest.map {
                ToolResult(callID: $0.id, name: $0.name, text: "Stopped before this finished. Nothing was changed.", isError: true)
            }))
        }
        sessions[i].closeOpenCalls()
        save(i)
    }
    static func doing(_ tool: String) -> String {
        switch tool {
        case "inspect": "Reading"; case "find": "Looking for files"; case "search": "Searching"; case "diff": "Comparing"
        case "patch": "Preparing a change"; case "copy": "Copying"; case "move": "Moving"; case "mkdir": "Making a folder"
        case "delete": "Asking to delete"; default: "Working"
        }
    }
    func stop(_ id: UUID) {
        tasks[id]?.cancel()
        for p in proposals where p.session == id { Task { await decline(p, note: "") } }
    }

    // MARK: Approvals

    private func wait(for p: Proposal) async -> Decision {
        if Task.isCancelled {
            try? await gate?.decline(p.id)
            return .declined("")
        }
        return await withCheckedContinuation { answers[p.id] = $0 }
    }
    private func answer(_ id: UUID, _ d: Decision) {
        answers.removeValue(forKey: id)?.resume(returning: d)
        Task { await bridge?.settle(id, d) }
    }

    func approve(_ p: Proposal) async {
        guard let gate, approving == nil else { return }
        approving = p.id
        defer { approving = nil }
        do { answer(p.id, .saved(try await gate.approve(p.id))) }
        catch let e as GateError {
            // Cancelling Face ID leaves the change waiting. Anything else ends it.
            if e.code == .notConfirmed { notice = e.message } else { answer(p.id, .failed(e)) }
        } catch { answer(p.id, .failed(GateError(.ioFailed, error.localizedDescription))) }
        await refresh()
    }
    func decline(_ p: Proposal, note: String) async {
        try? await gate?.decline(p.id)
        answer(p.id, .declined(note))
        await refresh()
    }

    // MARK: Access and safety

    // MARK: Your files

    /// For the file viewer: you see a place as it is, without the agents' rules or masks.
    func browse(_ place: UUID, _ path: String) async throws -> (entries: [FileEntry], more: Bool) {
        guard let gate else { throw GateError(.notReachable, "Unlock File-Bridge first.") }
        return try await gate.browse(place, path)
    }
    func look(_ place: UUID, _ path: String) async throws -> (data: Data, stamp: FileStamp) {
        guard let gate else { throw GateError(.notReachable, "Unlock File-Bridge first.") }
        return try await gate.look(place, path)
    }

    func act(_ work: (Gate) async throws -> String?) async {
        guard let gate else { return }
        do { if let m = try await work(gate) { notice = m } } catch { notice = Self.words(error) }
        await refresh()
        // Pausing or changing rules drops waiting changes, so their chats must hear about it.
        for id in Array(answers.keys) where !proposals.contains(where: { $0.id == id }) {
            answer(id, .failed(GateError(.expired, "The rules changed, so this change was dropped.")))
        }
        await bridge?.reconcile(Set(proposals.map(\.id)))
    }

    // MARK: Bridge

    private func bridgeChanged() async {
        let before = proposals.count
        await refresh()
        computers = await bridge?.computers ?? []
        if await bridge?.shut ?? false, serving {
            setBridge(false)
            notice = "Someone tried too many wrong codes, so the bridge was stopped."
        }
        if proposals.count > before { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
    }
    func setBridge(_ on: Bool) {
        wantsBridge = on
        if on { startBridge() } else { stopListening() }
    }
    private func startBridge() {
        guard let bridge, listener == nil else { return }
        do {
            let l = try BridgeListener(handle: { await bridge.handle($0) }, ended: { why in
                Task { @MainActor [weak self] in self?.setBridge(false); self?.notice = why }
            })
            l.start()
            listener = l
            serving = true
            Task { await bridge.reopen() }
            findAddresses()
            UIApplication.shared.isIdleTimerDisabled = true
        } catch {
            wantsBridge = false
            notice = "The bridge could not start. \(error.localizedDescription)"
        }
    }
    private func stopListening() {
        listener?.stop()
        listener = nil
        serving = false
        UIApplication.shared.isIdleTimerDisabled = false
    }
    // MARK: Linux

    private static let linuxName = "Linux on this iPhone"

    func startLinux() async {
        guard linux.state == .off else { return }
        var env: [String: String] = [:]
        if let code = await linuxCode() {
            startLocal()
            // Inside Linux, 127.0.0.1 is Linux itself. This address reaches the phone's 127.0.0.1.
            env["FB_MCP_URL"] = "http://\(LinuxMachine.bridgeAddress):\(Bridge.localPort)/mcp"
            env["FB_MCP_CODE"] = code
        }
        await linux.start(env: env)
    }
    /// Linux connects to File-Bridge like a computer would, so the same rules and approvals apply.
    private func linuxCode() async -> String? {
        guard let bridge else { return nil }
        let known = await bridge.computers.first { $0.name == Self.linuxName }
        if known != nil, let d = Keychain.get("linux-code") { return String(decoding: d, as: UTF8.self) }
        do {
            if let known { try await bridge.remove(known.id) }
            let r = try await bridge.add(Self.linuxName)
            try Keychain.set("linux-code", Data(r.code.utf8))
            computers = await bridge.computers
            await refresh()
            return r.code
        } catch {
            notice = "Linux starts without your places. \(Self.words(error))"
            return nil
        }
    }
    private func startLocal() {
        guard localListener == nil, let bridge else { return }
        do {
            let l = try BridgeListener(local: true, handle: { await bridge.handle($0, local: true) }, ended: { why in
                Task { @MainActor [weak self] in self?.localListener = nil; self?.notice = why }
            })
            l.start()
            localListener = l
        } catch { notice = "Linux cannot reach your places. \(error.localizedDescription)" }
    }

    func findAddresses() { addresses = LocalAddress.all() }
    func addComputer(_ name: String) async -> Bool {
        guard let bridge else { return false }
        do {
            let r = try await bridge.add(name)
            newCode = (r.computer.id, r.code)
            computers = await bridge.computers
            await refresh()
            setBridge(true)
            return true
        } catch { notice = Self.words(error); return false }
    }
    func removeComputer(_ id: UUID) async {
        do { try await bridge?.remove(id) } catch { notice = Self.words(error) }
        if newCode?.id == id { newCode = nil }
        computers = await bridge?.computers ?? []
        await refresh()
    }
    func setMode(_ id: UUID, _ m: Mode) async {
        do { try await bridge?.setMode(id, m) } catch { notice = Self.words(error) }
        computers = await bridge?.computers ?? []
    }
    func installedApps() -> Result<[InstalledApp], GateError> {
        do { return .success(try DeviceFiles().installedApps()) }
        catch { return .failure(error as? GateError ?? GateError(.notReachable, error.localizedDescription)) }
    }
}
