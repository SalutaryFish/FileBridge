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
    enum Tab: String, Codable, CaseIterable {
        case files = "Files", chat = "Chat", terminal = "Terminal", review = "Review", bridge = "Bridge", access = "Access", settings = "Settings"
        var icon: String {
            switch self {
            case .files: "folder"; case .chat: "bubble.left.and.text.bubble.right"; case .terminal: "terminal"; case .review: "checklist"
            case .bridge: "laptopcomputer.and.iphone"; case .access: "shield"; case .settings: "gearshape"
            }
        }
    }

    /// Something opened on top of a tab. Each tab has its own stack, so a file opened from a chat goes
    /// back to that chat, and one opened from Review goes back to Review.
    enum Screen: Hashable {
        case accounts, folder(place: UUID, path: String), file(place: UUID, path: String), look(Gate.Look, place: UUID?, path: String)
        case change(ReviewEntry.Source), task(UUID), history(Review.Filter)
        case computer(UUID), newComputer, place(UUID), newPlace, setting(SettingsPage)
    }
    /// One full screen: a tab itself, or what is on top of it.
    struct Page: Hashable { var tab: Tab; var depth: Int; var screen: Screen? }

    // Screen state
    private(set) var tab = Tab.chat
    private(set) var stacks: [Tab: [Screen]] = [:]
    /// Tabs opened so far. They stay alive, so scroll positions and half-typed text survive a switch.
    private(set) var opened: [Tab] = [.chat]
    /// The two sides of a tab: where to look on the left, and what is in front of you on the right.
    /// 0 is closed, 1 is open. In between while a finger is on it.
    var left: CGFloat = 0
    var right: CGFloat = 0
    var moreTabs = false
    /// What the Review tab shows.
    var filter = Review.Filter()
    let prefs = Prefs()
    var drafts: [UUID: String] = [:]
    var locked = true
    var setupDone = UserDefaults.standard.bool(forKey: "setupDone") { didSet { UserDefaults.standard.set(setupDone, forKey: "setupDone") } }
    var notice: String?
    /// One thing to do about the notice, like taking back what it reports.
    private(set) var offer: (notice: String, title: String, act: () -> Void)?
    /// Goes up when files changed, so what is on screen is read again.
    private(set) var version = 0

    // Data
    private(set) var accounts: [ProviderID: Accounts.Kind] = [:]
    private(set) var models: [ProviderID: [ModelInfo]] = [:]
    private(set) var sessions: [ChatSession] = []
    var currentID: UUID?
    private(set) var live: [UUID: LiveRun] = [:]
    private(set) var gateState = GateState()
    private(set) var proposals: [Proposal] = []
    /// The log as Review shows it, and the name of each task.
    private(set) var entries: [ReviewEntry] = []
    private(set) var taskNames: [UUID: String] = [:]
    /// The first line of the log that does not add up.
    private(set) var broken: Int?
    /// Why a file or folder is coloured, by place and path.
    private(set) var heat: [String: Heat] = [:]
    /// The agent that changed a file last.
    private(set) var changers: [String: String] = [:]
    /// Files picked up in Files, to be put down in another folder.
    var carrying: (place: UUID, paths: [String])?
    /// Text of a file that could not be saved, so it is not lost.
    var unsaved: [String: String] = [:]
    /// When each agent last asked for something, and for what.
    private(set) var active: [String: (time: Date, task: UUID?, place: String)] = [:]
    private(set) var limits = UserDefaults.standard.data(forKey: "planLimits").flatMap { try? JSONDecoder().decode(PlanLimits.self, from: $0) }
    private(set) var fatal: String?
    // Bridge
    private(set) var computers: [Computer] = []
    private(set) var serving = false
    private(set) var addresses: [LocalAddress] = []
    /// Shown once, right after a computer is added.
    var newCode: (id: UUID, code: String)?
    private(set) var sources: [UUID: String] = [:]
    private(set) var approving = false
    /// Parts of an edit that are left out, by proposal.
    var leftOut: [UUID: Set<Int>] = [:]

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
    @ObservationIgnored private var claude: ClaudeCodeChats!
    @ObservationIgnored private var checked = 0
    @ObservationIgnored private var refreshing = false
    @ObservationIgnored private var again = false
    @ObservationIgnored private var cooling: Task<Void, Never>?

    init() {
        store = Accounts(web: web)
        claude = ClaudeCodeChats(linux: linux)
        claude.limits = { [weak self] l in
            self?.limits = l
            UserDefaults.standard.set(try? JSONEncoder().encode(l), forKey: "planLimits")
        }
        if let t = prefs.v.start { (tab, opened) = (t, [t]) }
        presence.minutes = { [prefs] in await MainActor.run { prefs.v.faceMinutes } }
    }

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
        (left, right) = (0, 0)
        stopListening()
        localListener?.stop()
        localListener = nil
        linux.pause()
    }

    // MARK: Getting around

    var stack: [Screen] { stacks[tab] ?? [] }
    var page: Page { Page(tab: tab, depth: stack.count, screen: stack.last) }
    /// What a back swipe uncovers.
    var under: Page? { stack.isEmpty ? nil : Page(tab: tab, depth: stack.count - 1, screen: stack.dropLast().last) }
    /// Every screen that stays alive: each open tab, and what is on top of it.
    var pages: [Page] {
        opened.flatMap { t in [Page(tab: t, depth: 0, screen: nil)] + (stacks[t] ?? []).enumerated().map { Page(tab: t, depth: $0.offset + 1, screen: $0.element) } }
    }
    /// From the tab bar. The tab you are on goes back to its start.
    func go(_ t: Tab) {
        (left, right, moreTabs) = (0, 0, false)
        hideKeyboard()
        if t == tab { stacks[t] = [] }
        tab = t
        if !opened.contains(t) { opened.append(t) }
    }
    /// Opens something on top of the tab you are on.
    func push(_ s: Screen) {
        (left, right) = (0, 0)
        guard stack.last != s else { return }
        hideKeyboard()
        stacks[tab, default: []].append(s)
    }
    private func hideKeyboard() {
        for s in UIApplication.shared.connectedScenes { (s as? UIWindowScene)?.windows.forEach { $0.endEditing(true) } }
    }
    func back() { if !stack.isEmpty { stacks[tab]!.removeLast() } }
    /// Swaps what is on top, as when one decision leads to the next.
    func replace(_ s: Screen) { if stack.isEmpty { push(s) } else { stacks[tab]![stack.count - 1] = s } }
    /// One tab over, along the bar.
    func step(_ by: Int) {
        let all = prefs.v.bar
        guard let i = all.firstIndex(of: tab), all.indices.contains(i + by) else { return }
        go(all[i + by])
    }
    /// A folder in Files, with the folders above it to go back through.
    func openFolder(_ place: UUID, _ path: String) {
        if tab != .files { go(.files) }
        let parts = path.split(separator: "/").map(String.init)
        (left, right) = (0, 0)
        stacks[.files] = (0...parts.count).map { .folder(place: place, path: parts.prefix($0).joined(separator: "/")) }
    }
    /// A file or folder named in a chat, on top of that chat.
    func openAnything(_ place: UUID, _ path: String) {
        guard !path.isEmpty else { return push(.folder(place: place, path: "")) }
        Task {
            let above = path.split(separator: "/").dropLast().joined(separator: "/"), clean = path.split(separator: "/").joined(separator: "/")
            switch (try? await browse(place, above))?.entries.first(where: { $0.path == clean })?.kind {
            case .file?: push(.file(place: place, path: clean))
            case .folder?: push(.folder(place: place, path: clean))
            default: notice = "\(Files.name(path)) is not there any more."
            }
        }
    }
    /// Which sides this screen has. A side always has a button too, so nothing can only be swiped to.
    var hasLeft: Bool { stack.isEmpty ? [.chat, .review].contains(tab) : tab == .files && inFolder }
    var hasRight: Bool { stack.isEmpty ? tab == .chat : inFolder }
    /// The folders above the one on screen in Files, nearest first.
    var above: [PrefValues.Pin] {
        guard tab == .files, case .folder(let place, let path)? = stack.last, !path.isEmpty else { return [] }
        let parts = path.split(separator: "/").map(String.init)
        return (0..<parts.count).reversed().map { .init(place: place, path: parts.prefix($0).joined(separator: "/")) }
    }
    private var inFolder: Bool { switch stack.last { case .folder, .file: true; default: false } }
    func settings(_ p: SettingsPage) { push(.setting(p)) }
    /// What agents did somewhere, on top of what you were looking at.
    func history(_ change: (inout Review.Filter) -> Void) {
        var f = Review.Filter()
        change(&f)
        push(.history(f))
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
        if prefs.v.claudeCode { models[.claudeCode] = ClaudeCode.models }
        if sessions.isEmpty { addChat() } else { currentID = sessions[0].id }
        // Without a model there is nothing to chat with, so start where the computers are.
        if setupDone, prefs.v.start == nil, allModels.isEmpty { go(.bridge) }
    }
    /// Many requests can come in a second. One look at the gate covers all that came during the last one.
    func refresh() async {
        guard let gate else { return }
        if refreshing { again = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            again = false
            let state = await gate.state, waiting = await gate.proposals
            let sum = { (s: GateState) in s.snapshots.reduce(0) { $0 + ($1.undone ? 2 : 1) } }
            if sum(state) != sum(gateState) { version += 1 }
            (gateState, proposals) = (state, waiting)
            let after = checked
            let (list, names, bad) = await Task.detached {
                (Review.entries(state, waiting), Dictionary((state.tasks ?? []).map { ($0.id, $0.title) }, uniquingKeysWith: { $1 }), state.broken(after: after))
            }.value
            (entries, taskNames) = (list, names)
            broken = broken ?? bad
            checked = state.log.entries.count
            for p in proposals where sources[p.session] == nil {
                if let n = await bridge?.name(session: p.session) { sources[p.session] = n }
            }
            for id in live.keys where index(id).map({ sessions[$0].model?.provider == .claudeCode }) ?? false {
                let w = proposals.first { $0.session == id }?.id
                if w != nil { live[id]?.status = "Waiting for you" } else if live[id]?.waiting != nil { live[id]?.status = "Working" }
                live[id]?.waiting = w
            }
            warm()
        } while again
    }

    /// Works out which files and folders agents are busy with.
    private func warm() {
        var map: [String: Heat] = [:], seen: [String: (time: Date, task: UUID?, place: String)] = [:]
        let now = Date(), v = prefs.v
        func mark(_ place: UUID?, _ path: String, _ h: Heat) {
            guard let place else { return }
            var parts = path.split(separator: "/").map(String.init)
            repeat {
                let k = Self.key(place, parts.joined(separator: "/"))
                switch (h.kind, map[k]?.kind) {
                case (.waiting, .waiting?): map[k]!.count += h.count
                case (.working, _), (.waiting, .fresh?), (_, nil): map[k] = h
                default: break
                }
                if parts.isEmpty { break }
                parts.removeLast()
            } while v.marksUp
        }
        let ids = Dictionary(gateState.places.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
        if v.marks {
            for e in entries.prefix(2000) where e.state == .saved && e.agent != "You" && now.timeIntervalSince(e.time) < Double(v.freshMinutes) * 60 {
                mark(e.placeID, e.path, Heat(kind: .fresh, who: e.agent, time: e.time))
            }
            for p in proposals { mark(p.placeID, p.path, Heat(kind: .waiting, who: p.agent, count: 1, time: p.created)) }
        }
        // Someone who asked for a file in the last seconds is still at it.
        for e in gateState.log.entries.suffix(400).reversed() where e.agent != "You" {
            if seen[e.agent] == nil { seen[e.agent] = (e.time, e.task, e.place) }
            guard now.timeIntervalSince(e.time) < 20 else { continue }
            if v.marks, let p = gateState.log.path(e.seq), !p.isEmpty { mark(ids[e.place], p, Heat(kind: .working, who: e.agent, time: e.time)) }
        }
        if map != heat { heat = map }
        active = seen
        var by: [String: String] = [:]
        for e in entries where e.state == .saved { if let p = e.placeID, by[Self.key(p, e.path)] == nil { by[Self.key(p, e.path)] = e.agent } }
        changers = by
        cooling?.cancel()
        if map.values.contains(where: { $0.kind == .working }) {
            cooling = Task { [weak self] in try? await Task.sleep(nanoseconds: 8_000_000_000); if !Task.isCancelled { self?.warm() } }
        }
    }
    static func key(_ place: UUID, _ path: String) -> String { "\(place)/\(path)" }
    func heat(_ place: UUID, _ path: String) -> Heat? { heat[Self.key(place, path)] }
    func working(_ agent: String) -> Bool { active[agent].map { Date().timeIntervalSince($0.time) < 20 } ?? false }

    /// Turned on in Settings: chats can use the plan signed in to in Linux.
    func useClaudeCode(_ on: Bool) {
        prefs.v.claudeCode = on
        models[.claudeCode] = on ? ClaudeCode.models : nil
        if on, let i = index(currentID), sessions[i].model == nil { sessions[i].model = ClaudeCode.models[0] }
        if !on {
            for i in sessions.indices where sessions[i].model?.provider == .claudeCode { sessions[i].model = favourite() }
            Task { await claude.endAll() }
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

    @discardableResult func newChat() -> UUID { let id = addChat(); open(id); return id }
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
    func open(_ id: UUID) { currentID = id; if tab != .chat { go(.chat) } else { (left, right) = (0, 0); stacks[.chat] = [] } }
    func setModel(_ m: ModelInfo) {
        guard let i = index(currentID) else { return }
        sessions[i].model = m
        UserDefaults.standard.set(m.id, forKey: "model")
        save(i)
    }
    func setEffort(_ e: Effort) { if let i = index(currentID) { sessions[i].effort = e; save(i) } }
    func setMode(_ m: Mode) {
        guard let i = index(currentID) else { return }
        sessions[i].mode = m
        save(i)
        let id = sessions[i].id
        Task { await bridge?.setChat(id, mode: m) }
    }
    func rename(_ id: UUID, _ title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = index(id), !t.isEmpty { sessions[i].title = String(t.prefix(80)); save(i) }
    }
    func pin(_ id: UUID) { if let i = index(id) { sessions[i].pinned = sessions[i].pinned == true ? nil : true; save(i) } }
    /// Takes a message and what came after it out of the chat, and puts its text back in the box. Files stay as they are.
    func rewind(_ message: UUID) {
        guard let i = index(currentID), live[sessions[i].id] == nil, let n = sessions[i].messages.firstIndex(where: { $0.id == message }) else { return }
        drafts[sessions[i].id] = sessions[i].messages[n].text
        sessions[i].messages.removeSubrange(n...)
        // Claude Code keeps its own copy of the chat, which still has those messages.
        (sessions[i].linuxSession, sessions[i].linuxSeen) = (nil, nil)
        if sessions[i].messages.isEmpty { try? FileManager.default.removeItem(at: file(sessions[i].id)) } else { save(i) }
    }
    /// Asks the last message again.
    func retry() {
        guard let s = current, let m = s.messages.last(where: { $0.role == .user }) else { return }
        let draft = drafts[s.id]
        rewind(m.id)
        drafts[s.id] = draft
        send(m.text)
    }
    /// What this month's replies on an API key have cost, as far as the price is known.
    var monthCost: Double {
        guard let start = Calendar.current.dateInterval(of: .month, for: Date())?.start else { return 0 }
        return sessions.flatMap(\.messages).filter { $0.time >= start && $0.model?.provider != .claudeCode }.reduce(0) { $0 + (Price.of($1) ?? 0) }
    }
    func delete(_ id: UUID) async {
        stop(id)
        await claude.end(id)
        await bridge?.closeChat(id)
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
        guard let model = sessions[i].model else { push(.accounts); return }
        if prefs.v.budget > 0, model.provider != .claudeCode, monthCost >= Double(prefs.v.budget) {
            notice = "This month's limit of $\(prefs.v.budget) is used up. You can raise it in Settings, under Usage."
            drafts[sessions[i].id] = text
            return
        }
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
            do {
                if s.model?.provider == .claudeCode { try await self?.runClaudeCode(s) }
                else { try await agent.run(s) { [weak self] e in await self?.take(e, id) } }
            }
            catch is CancellationError { self?.cutOff(id) }
            catch { self?.cutOff(id); self?.notice = Self.words(error) }
            self?.live[id] = nil
            self?.tasks[id] = nil
            await self?.refresh()
            UIApplication.shared.endBackgroundTask(hold)
        }
    }
    /// One message on the real Claude Code in Linux.
    private func runClaudeCode(_ s: ChatSession, retried: Bool = false) async throws {
        guard let gate, let bridge, let text = s.messages.last?.text else { return }
        if linux.state == .off { live[s.id]?.status = "Starting Linux"; await startLinux() }
        for _ in 0..<240 where linux.state == .unpacking { try await Task.sleep(nanoseconds: 500_000_000) }
        guard linux.state == .running else { throw ProviderError(kind: .other, message: "Linux is not running, so Claude Code cannot start. Open the Terminal to see why.") }
        startLocal()
        await gate.beginRun(s.id, title: text, agent: ProviderID.claudeCode.title)
        await bridge.setChat(s.id, mode: s.mode)
        // It knows the chat only as far as it was there. What another model said is told to it first.
        let before = Array(s.messages.dropLast()), knows = s.linuxSession != nil && s.linuxSeen == before.count
        let session = knows ? s.linuxSession! : UUID()
        if let i = index(s.id) { sessions[i].linuxSession = session }
        live[s.id]?.status = "Starting Claude Code"
        do {
            try await claude.run(s, knows ? text : ClaudeCode.opening(text, after: before), session: session, resume: knows,
                                 address: "http://\(LinuxMachine.bridgeAddress):\(Bridge.localPort)/mcp",
                                 code: { await bridge.openChat(s.id, mode: s.mode) }, emit: { [weak self] e in await self?.take(e, s.id) })
        } catch let e as ProviderError where e.message == ClaudeCodeReader.lostSession && !retried {
            // Linux was set up again since, so its copy of the chat is gone. Start over with ours.
            var fresh = s
            (fresh.linuxSession, fresh.linuxSeen) = (nil, nil)
            return try await runClaudeCode(fresh, retried: true)
        }
        if let i = index(s.id) { sessions[i].linuxSeen = sessions[i].messages.count; save(i) }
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
        if sessions[i].linuxSession != nil { sessions[i].linuxSeen = sessions[i].messages.count }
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
        guard let gate, !approving else { return }
        approving = true
        defer { approving = false }
        do {
            answer(p.id, .saved(try await gate.approve(p.id, without: leftOut[p.id] ?? [])))
            leftOut[p.id] = nil
        } catch let e as GateError {
            // Cancelling Face ID leaves the change waiting, and so does leaving out every part. Anything else ends it.
            if e.code == .notConfirmed || e.code == .badArguments || e.code == .unknownLabel { notice = e.message } else { answer(p.id, .failed(e)); notice = e.message }
        } catch { answer(p.id, .failed(GateError(.ioFailed, error.localizedDescription))) }
        await refresh()
    }
    /// Asks once for all of them.
    func approve(_ ids: [UUID]) async {
        guard let gate, !approving, !ids.isEmpty else { return }
        approving = true
        defer { approving = false }
        do {
            var bad: [String] = []
            for (id, r) in try await gate.approve(ids) {
                switch r { case .success(let t): answer(id, .saved(t)); case .failure(let e): answer(id, .failed(e)); bad.append(e.message) }
            }
            if let first = bad.first { notice = bad.count == 1 ? first : "\(bad.count) could not be saved. \(first)" }
        } catch { notice = Self.words(error) }
        await refresh()
    }
    func decline(_ p: Proposal, note: String) async {
        try? await gate?.decline(p.id)
        answer(p.id, .declined(note))
        leftOut[p.id] = nil
        await refresh()
    }
    func decline(_ ids: [UUID]) async {
        try? await gate?.decline(ids)
        for id in ids { answer(id, .declined("")) }
        await refresh()
    }
    func undo(_ ids: Set<UUID>) async {
        guard let gate, !ids.isEmpty else { return }
        let r = await gate.undo(ids)
        notice = r.problems.isEmpty ? (r.done > 1 ? "Undid \(r.done) changes." : nil) : (r.done > 0 ? "Undid \(r.done). " : "") + "\(r.problems.count) could not be undone. \(r.problems[0])"
        await refresh()
    }
    func difference(_ id: UUID, whole: Bool) async -> [DiffLine]? { await gate?.difference(id, context: whole ? 100_000 : 2) }
    func changes(containing q: String) async -> Set<UUID> { await gate?.changes(containing: Review.words(q).plain) ?? [] }
    func changes(since t: Date) async -> Set<UUID> { await gate?.changes(since: t) ?? [] }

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

    /// Your own changes in Files. True when it worked.
    @discardableResult func own(_ work: (Gate) async throws -> Void) async -> Bool {
        guard let gate else { return false }
        var ok = true
        do { try await work(gate) } catch { notice = Self.words(error); ok = false }
        await refresh()
        return ok
    }
    /// The same, with a line that says what was done and a way to take it back.
    func tidy(_ words: String, _ work: @escaping (Gate) async throws -> Void) {
        Task {
            guard await own(work) else { return }
            version += 1
            let task = await gate?.task(of: Gate.mine)
            let ids = Set(gateState.snapshots.filter { $0.task == task && task != nil && !$0.undone }.map(\.id))
            notice = words
            if !ids.isEmpty { offer = (words, "Undo", { [weak self] in self?.notice = nil; Task { await self?.undo(ids) } }) }
        }
    }
    /// Saves a file you edited. Returns what it is now, to save it again later.
    func saveText(_ place: UUID, _ path: String, _ text: String, was sha: String) async throws -> String {
        guard let gate else { throw GateError(.notReachable, "Unlock File-Bridge first.") }
        let stamp = try await gate.ownerSave(place, path, text, was: sha)
        await refresh()
        return stamp.sha
    }
    func looking(_ look: Gate.Look, _ place: UUID?, _ path: String) async throws -> [Gate.Found] { try await gate?.looking(look, place, path) ?? [] }
    func named(_ text: String, _ place: UUID, _ path: String) async -> [FileEntry] { (try? await gate?.named(text, place, path)) ?? [] }
    func paths(_ place: UUID) async -> [String] { (try? await gate?.paths(place)) ?? [] }
    func weigh(_ place: UUID, _ path: String) async -> (files: Int, size: Int, more: Bool)? { try? await gate?.weigh(place, path) }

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
            if prefs.v.newMode != r.computer.mode { try? await bridge.setMode(r.computer.id, prefs.v.newMode) }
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
