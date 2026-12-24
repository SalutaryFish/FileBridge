import Foundation

/// How much an agent may do without asking. It never loosens the rules of a place.
enum Mode: String, Codable, Sendable, CaseIterable {
    case manual, acceptEdits, plan, auto
    var title: String {
        switch self { case .manual: "Manual"; case .acceptEdits: "Accept edits"; case .plan: "Plan"; case .auto: "Auto" }
    }
    var detail: String {
        switch self {
        case .manual: "Asks before every change"
        case .acceptEdits: "Saves edits, asks before new files"
        case .plan: "Reads only, then writes a plan"
        case .auto: "Asks only when a rule says so"
        }
    }
}

enum AskReason: String, Codable, Hashable, Sendable {
    case placeRule, manual, newFile, delete, preferences, privateValue, suspicious, manyFiles
    case moves, overwrite, otherPlace, unhides, holdsPrivate, unchecked
    var text: String {
        switch self {
        case .placeRule: "This place always asks"
        case .manual: "Manual mode asks for every change"
        case .newFile: "This creates a new file"
        case .delete: "Deleting always asks"
        case .preferences: "This is an app's settings file"
        case .privateValue: "The edit writes a private value back"
        case .suspicious: "A file read earlier contained text posing as instructions"
        case .manyFiles: "More than 5 files changed in this run"
        case .moves: "This moves or renames something"
        case .overwrite: "This replaces a whole file. A copy is kept"
        case .otherPlace: "This goes to another place"
        case .unhides: "This edit would stop a private value from being hidden"
        case .holdsPrivate: "Linux would get passwords or other private values unhidden"
        case .unchecked: "File-Bridge cannot check this kind of file for private values"
        }
    }
}

struct Proposal: Identifiable, Hashable, Sendable {
    let id: UUID
    let session: UUID
    let agent: String
    let placeID: UUID
    let placeName: String
    let path: String
    let kind: ChangeKind
    let format: FileFormat
    /// Built from masked text, so private values never show on screen.
    let diff: [DiffLine]
    let note: String
    let reasons: [AskReason]
    let created: Date
    let before: Data?
    let beforeSHA: String?
    let after: Data?
    /// For a copy, move, new folder or upload: what it will do, and what is needed to work that out again.
    var plan: Plan? = nil
    var args: JSONValue = [:]
    var upload: Upload? = nil
    var asked = ""
    /// For a hand-over: the files as they were, and why each one needs a yes.
    var handing: [FileEntry] = []
    var details: [String] = []
    /// Folders to make first, for a new file.
    var folders: [String] = []
    var task: UUID? = nil

    /// What the approval card lists when there is more to say than a diff.
    var lines: [String] { plan?.lines ?? details }
    /// Where it goes, when that is somewhere else.
    var destination: String? {
        guard let plan, kind == .copy || kind == .move else { return nil }
        return "\(plan.toName)/\(plan.to)"
    }
    /// Asked with Face ID.
    var question: String {
        switch kind {
        case .handOver: "Give Linux \(path.isEmpty ? "everything" : path) from \(placeName), private values included"
        default: "\(kind.verb) \(path) in \(placeName)" + (destination.map { " to \($0)" } ?? "")
        }
    }
    static func == (a: Proposal, b: Proposal) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

enum Outcome: Sendable {
    case done(String)
    case ask(Proposal)
    case refused(GateError)
}

/// Confirms the owner is holding the phone. The app answers with Face ID.
protocol Presence: Sendable {
    func confirm(_ reason: String) async -> Bool
    /// For approving a change. The app may let one check stand for a few minutes, if the owner chose that.
    func confirmChange(_ reason: String) async -> Bool
}
extension Presence {
    func confirmChange(_ reason: String) async -> Bool { await confirm(reason) }
}

/// What the gate remembers about one chat.
struct SessionGuard: Codable, Sendable {
    var masker = Masker()
    /// Where hidden instructions were seen. Once set, every change in this chat needs approval.
    var suspicious: String?
    var changed: Set<String> = []
    var task: UUID?
}

struct GateState: Codable, Sendable {
    var places: [Place] = []
    var paused = false
    var log = AuditLog()
    var snapshots: [Snapshot] = []
    var guards: [UUID: SessionGuard] = [:]
    /// Oldest first. Nil in what versions before 0.6 saved.
    var tasks: [TaskInfo]?
    /// How long the log was at the last save, so that lines cut off its end are missed.
    var logLines: Int?

    /// The first line of the log that does not add up, or nil. `after` skips lines checked before.
    func broken(after: Int = 0) -> Int? {
        log.firstBroken(after: after) ?? ((logLines ?? 0) > log.entries.count ? log.entries.count + 1 : nil)
    }
}

/// The only way to a file. Every request, from the chat or anywhere else, passes through `call`.
actor Gate {
    var state: GateState
    private var pending: [UUID: Proposal] = [:]
    var grants: [UUID: Grant] = [:]
    private let store: URL
    private let opener: PlaceOpening
    private let presence: Presence
    let maxText = 60_000
    /// File-Bridge's own data. No place can reach it, or an agent could rewrite its own rules.
    let own: String
    /// How many lines of the log are on disk already.
    private var logged: Int
    private let logURL: URL

    init(store: URL, own: URL? = nil, opener: PlaceOpening, presence: Presence) throws {
        self.store = store
        self.opener = opener
        self.presence = presence
        try FileManager.default.createDirectory(at: store.appendingPathComponent("copies"), withIntermediateDirectories: true)
        self.own = try SafeFiles(root: (own ?? store).path).root.lowercased()
        let file = store.appendingPathComponent("gate.json")
        // Never start from empty rules because the saved ones could not be read.
        var saved = FileManager.default.fileExists(atPath: file.path) ? try JSONDecoder().decode(GateState.self, from: Data(contentsOf: file)) : GateState()
        // Before 0.6 the log was part of gate.json. It moves to its own file with the next save.
        let lines = store.appendingPathComponent("log.jsonl"), moved = FileManager.default.fileExists(atPath: lines.path)
        if moved { saved.log = AuditLog(lines: try Data(contentsOf: lines)) }
        logURL = lines
        logged = moved ? saved.log.entries.count : 0
        state = saved
    }

    /// The log goes first: something that was not written down did not happen.
    private func save() throws {
        if state.log.entries.count > logged {
            let new = try state.log.lines(from: logged)
            if FileManager.default.fileExists(atPath: logURL.path) {
                let f = try FileHandle(forWritingTo: logURL)
                defer { try? f.close() }
                try f.seekToEnd()
                try f.write(contentsOf: new)
            } else { try Self.write(new, to: logURL) }
            logged = state.log.entries.count
        }
        var rest = state
        rest.log = AuditLog()
        (rest.logLines, state.logLines) = (logged, logged)
        try Self.write(try JSONEncoder().encode(rest), to: store.appendingPathComponent("gate.json"))
    }
    private static func write(_ d: Data, to url: URL) throws {
        #if os(iOS)
        try d.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try d.write(to: url, options: [.atomic])
        #endif
    }
    private func copyURL(_ sha: String) -> URL { store.appendingPathComponent("copies/\(sha)") }

    // What the other files of the gate need: copies of files, the record of changes, and the log.
    func keep(_ d: Data, _ sha: String) throws { try Self.write(d, to: copyURL(sha)) }
    func kept(_ sha: String) throws -> Data { try Data(contentsOf: copyURL(sha)) }
    /// Saved before anything is touched, so a crash halfway still leaves something to undo.
    func record(_ s: Snapshot) throws { state.snapshots.append(s); try save() }
    func record(at i: Int) throws { state.snapshots[i].time = Date(); try save() }
    func unrecord(_ id: UUID) { state.snapshots.removeAll { $0.id == id }; try? save() }
    func wait(_ p: Proposal) { pending[p.id] = p }
    func log(_ session: UUID, _ agent: String, _ action: String, _ place: String, _ path: String, _ result: String) throws {
        state.log.add(session: session, task: task(of: session), agent: agent, action: action, place: place, path: path, result: result)
        try save()
    }
    func task(of session: UUID) -> UUID? { state.guards[session]?.task }

    // MARK: Owner's controls

    var proposals: [Proposal] { pending.values.sorted { $0.created < $1.created } }

    /// Stopping is always instant. Starting again needs Face ID.
    func setPaused(_ on: Bool) async throws {
        if !on, state.paused, !(await presence.confirm("Let agents use files again")) {
            throw GateError(.notConfirmed, "Not confirmed. Agents are still paused.")
        }
        state.paused = on
        if on { pending = [:]; grants = [:] }
        state.log.add(session: nil, agent: "You", action: on ? "pause" : "resume", place: "", path: "", result: "OK")
        try save()
    }

    /// Tightening a rule is instant. Loosening one, or opening a new place, needs Face ID.
    func savePlace(_ p: Place) async throws { try await savePlaces([p]) }
    /// Several at once are asked about once.
    func savePlaces(_ all: [Place]) async throws {
        for p in all {
            guard !p.name.trimmingCharacters(in: .whitespaces).isEmpty else { throw GateError(.badArguments, "Give this place a name.") }
            if state.places.contains(where: { $0.id != p.id && $0.name.lowercased() == p.name.lowercased() }) {
                throw GateError(.badArguments, "Another place is already called \(p.name).")
            }
        }
        let looser = all.filter { p in state.places.first { $0.id == p.id }.map { p.isLooser(than: $0) } ?? (p.permission != .off) }
        if let p = looser.first {
            let new = !state.places.contains { $0.id == p.id }
            guard await presence.confirm(looser.count > 1 ? "Let agents do more in \(looser.count) places" : new ? "Let agents use \(p.name)" : "Loosen the rules for \(p.name)") else {
                throw GateError(.notConfirmed, "Not confirmed. Nothing changed.")
            }
        }
        for p in all {
            let old = state.places.firstIndex { $0.id == p.id }
            if let old { state.places[old] = p } else { state.places.append(p) }
            pending = pending.filter { $0.value.placeID != p.id }
            state.log.add(session: nil, agent: "You", action: old == nil ? "add place" : "change rules", place: p.name, path: "", result: "OK")
        }
        try save()
    }
    func removePlace(_ id: UUID) throws {
        guard let p = state.places.first(where: { $0.id == id }) else { return }
        state.places.removeAll { $0.id == id }
        pending = pending.filter { $0.value.placeID != id }
        state.log.add(session: nil, agent: "You", action: "remove place", place: p.name, path: "", result: "OK")
        try save()
    }
    // MARK: The owner's own look

    /// What one folder of a place holds, for the owner's file viewer. The owner sees all the place
    /// reaches, whatever the agents' rules say, and nothing is masked or logged: it never leaves
    /// the phone. Links are still never followed, and File-Bridge's own data stays closed.
    func browse(_ placeID: UUID, _ path: String) throws -> (entries: [FileEntry], more: Bool) {
        let place = try ownersPlace(placeID)
        let p = try SafeFiles.normal(path)
        let (files, root) = try openFiles(place, p)
        defer { root.close() }
        let found = try files.list(p, depth: 1, limit: 5000) { [own] in
            let f = (files.root + "/" + $0).lowercased()
            return f == own || f.hasPrefix(own + "/")
        }
        return (found.entries.sorted { ($0.kind == .folder ? 0 : 1, $0.path.lowercased()) < ($1.kind == .folder ? 0 : 1, $1.path.lowercased()) }, found.more)
    }
    /// One file of a place as it is on disk, for the owner's file viewer. See `browse`.
    func look(_ placeID: UUID, _ path: String, limit: Int = 200_000_000) throws -> (data: Data, stamp: FileStamp) {
        let place = try ownersPlace(placeID)
        let p = try SafeFiles.normal(path)
        let (files, root) = try openFiles(place, p)
        defer { root.close() }
        return try files.read(p, limit: limit)
    }
    private func ownersPlace(_ id: UUID) throws -> Place {
        guard let place = state.places.first(where: { $0.id == id }) else {
            throw GateError(.unknownPlace, "This place was removed.")
        }
        return place
    }

    /// Things worth a line in the log that are not file requests, like a computer connecting.
    func record(_ agent: String, _ action: String, _ place: String, _ result: String) {
        state.log.add(session: nil, agent: agent, action: action, place: place, path: "", result: result)
        try? save()
    }
    func forgetName(_ seq: Int) throws {
        state.log.forget(seq)
        try Self.write(state.log.lines(from: 0), to: logURL)
        logged = state.log.entries.count
    }
    func forgetSession(_ id: UUID) throws {
        state.guards[id] = nil
        pending = pending.filter { $0.value.session != id }
        try save()
    }
    /// A new message starts a new run, so the count of changed files starts over.
    /// `title` is what the person asked. Without one, the first reason the agent gives becomes the title.
    func beginRun(_ session: UUID, title: String = "", agent: String = "") {
        let t = TaskInfo(session: session, agent: agent, title: String(title.prefix(120)))
        state.guards[session, default: .init()].changed = []
        state.guards[session]?.task = t.id
        var all = state.tasks ?? []
        // A task nothing was done in leaves no trace.
        if let last = all.last, last.session == session, !state.log.entries.suffix(50).contains(where: { $0.task == last.id }) { all.removeLast() }
        all.append(t)
        if all.count > 2000 { all.removeFirst(all.count - 2000) }
        state.tasks = all
    }
    /// Every request belongs to a task, even when nobody announced one.
    func named(_ session: UUID, _ agent: String, _ reason: String?) {
        if task(of: session) == nil { beginRun(session, agent: agent) }
        guard let r = reason, !r.isEmpty, let id = task(of: session), let i = state.tasks?.lastIndex(where: { $0.id == id }), state.tasks![i].title.isEmpty else { return }
        state.tasks![i].title = String(r.prefix(120))
    }

    // MARK: Tools

    func call(_ tool: String, _ args: JSONValue, session: UUID, agent: String, mode: Mode) -> Outcome {
        var place: Place?
        var path = ""
        named(session, agent, args["reason"]?.stringValue)
        do {
            guard !state.paused else { throw GateError(.paused, "The person has paused file access. Wait until they resume it.") }
            guard let spec = Tools.all.first(where: { $0.name == tool }) else { throw GateError(.unknownTool, "There is no tool called \(tool).") }
            try spec.check(args)
            guard let name = args["place"]?.stringValue, !name.isEmpty else {
                if tool == "inspect" { return finish(.done(describePlaces()), session, agent, tool, nil, "") }
                throw GateError(.badArguments, "`place` is needed.")
            }
            let found = try openPlace(name)
            place = found
            path = args["path"]?.stringValue ?? ""
            path = try SafeFiles.normal(path)
            if !path.isEmpty {
                if found.isDenied(path) { throw GateError(.excluded, "The rules for \(found.name) block \(path).") }
            }
            let (files, root) = try openFiles(found, path)
            defer { root.close() }
            let out: Outcome
            switch tool {
            case "inspect":
                // Its own tool now. Agents that connected before still ask this way.
                if let text = args["search"]?.stringValue, !text.isEmpty {
                    out = .done(try search(files, found, path, ["pattern": .string(text), "offset": args["offset"] ?? 0], session))
                } else { out = .done(try inspect(files, found, path, args, session)) }
            case "find": out = .done(try find(files, found, path, args, session))
            case "search": out = .done(try search(files, found, path, args, session))
            case "copy", "move", "mkdir":
                let kind: ChangeKind = tool == "copy" ? .copy : tool == "move" ? .move : .folder
                out = try change(kind, found, path, args, session: session, agent: agent, mode: mode)
            case "diff":
                let p = try propose(files, found, path, args, session, agent, mode, deleting: false)
                out = .done("Nothing was saved. This is what would change:\n" + Diff.plain(p.diff))
            default:
                if tool == "delete", found.permission == .readWrite, !found.allowDelete {
                    throw GateError(.deleteOff, "Deleting is turned off for \(found.name).")
                }
                guard found.permission == .readWrite else { throw GateError(.readOnly, "\(found.name) is read only.") }
                guard mode != .plan else { throw GateError(.planMode, "Plan mode is on. Describe the change instead of making it.") }
                let p = try propose(files, found, path, args, session, agent, mode, deleting: tool == "delete")
                if p.reasons.isEmpty { out = .done(try commit(p)) } else {
                    pending[p.id] = p
                    out = .ask(p)
                }
            }
            if tool == "copy" || tool == "move" { path += " → " + (args["to_place"]?.stringValue.map { $0 + "/" } ?? "") + (args["to"]?.stringValue ?? "") }
            return finish(out, session, agent, tool, found, path)
        } catch let e as GateError {
            return finish(.refused(e), session, agent, tool, place, path)
        } catch {
            return finish(.refused(GateError(.ioFailed, error.localizedDescription)), session, agent, tool, place, path)
        }
    }

    func finish(_ o: Outcome, _ session: UUID, _ agent: String, _ tool: String, _ place: Place?, _ path: String) -> Outcome {
        let result = switch o {
        case .done: "OK"
        case .ask: "ASKED"
        case .refused(let e): e.code.rawValue
        }
        state.log.add(session: session, task: task(of: session), agent: agent, action: tool, place: place?.name ?? "", path: path, result: result)
        do { try save() } catch {
            // A read that cannot be logged is not handed over.
            if case .ask(let p) = o { pending[p.id] = nil }
            return .refused(GateError(.ioFailed, "The log could not be saved, so the request was stopped."))
        }
        return o
    }

    private func describePlaces() -> String {
        let open = state.places.filter { $0.permission != .off }
        if open.isEmpty { return "No places are open. Ask the person to add one in the Access tab." }
        return open.map { p in
            "\(p.name): \(p.permission.title.lowercased())"
                + (p.permission == .readWrite ? (p.requireApproval ? ", every change needs approval" : "") + (p.allowDelete ? ", deleting allowed" : ", no deleting") : "")
                + (p.allowed == ["**"] ? "" : ", only \(p.allowed.joined(separator: ", "))")
        }.joined(separator: "\n")
    }

    func isOwn(_ full: String) -> Bool {
        let f = full.lowercased()
        return f == own || f.hasPrefix(own + "/")
    }
    func openFiles(_ place: Place, _ path: String) throws -> (SafeFiles, OpenRoot) {
        let root = try opener.open(place.source)
        do {
            let files = try SafeFiles(root: root.path)
            if isOwn(files.root + (path.isEmpty ? "" : "/" + path)) {
                throw GateError(.excluded, "File-Bridge's own data is never open to agents.")
            }
            return (files, root)
        } catch { root.close(); throw error }
    }

    func readText(_ files: SafeFiles, _ path: String, _ session: UUID) throws -> (raw: Data, stamp: FileStamp, format: FileFormat, text: String, masked: String) {
        let (raw, stamp) = try files.read(path)
        let format = FileFormat.detect(raw)
        let text = try Codec.text(raw, format)
        let masked = state.guards[session, default: .init()].masker.mask(text, file: files.root + "/" + path).text
        return (raw, stamp, format, text, masked)
    }
    func note(_ session: UUID, _ place: Place, _ path: String, _ text: String) -> Bool {
        guard let line = Injection.find(text) else { return false }
        state.guards[session, default: .init()].suspicious = "\(place.name)/\(path): \(line)"
        return true
    }

    private func inspect(_ files: SafeFiles, _ place: Place, _ path: String, _ args: JSONValue, _ session: UUID) throws -> String {
        let a = Args(args)
        let offset = try a.int("offset", 0...1_000_000_000) ?? 0, limit = try a.int("limit", 1...100_000)

        if try files.isFolder(path) {
            let found = try files.list(path, depth: try a.int("depth", 1...8) ?? 2, limit: 20_000, skip: hidden(files, place))
            let all = found.entries.filter { $0.kind == .folder || ($0.kind == .file && place.isAllowed($0.path)) }
            guard !all.isEmpty else { return "This folder is empty, or its files are not allowed." }
            let page = all.dropFirst(offset).prefix(min(limit ?? 300, 2_000))
            guard !page.isEmpty else { return "(there are \(all.count) items, so there is nothing from offset \(offset) on)" }
            var names = page.map(Self.line).joined(separator: "\n")
            let bad = note(session, place, path, names), end = offset + page.count
            if end < all.count { names += "\n(\(offset + 1) to \(end) of \(all.count); pass offset \(end) for more, or use find)" }
            else if found.more { names += "\n(More is not shown. Inspect a subfolder.)" }
            return Injection.wrap(names, path: path.isEmpty ? place.name : path, suspicious: bad)
        }

        guard place.isAllowed(path) else { throw GateError(.notAllowed, "\(path) is not in the allowed list for \(place.name).") }
        let (raw, _) = try files.read(path, limit: 200_000_000)
        if FileFormat.detect(raw) == .sqlite {
            let wal = try? files.read(path + "-wal", limit: 200_000_000).data
            let text = try Database.describe(main: raw, wal: wal, table: args["table"]?.stringValue, offset: offset, rows: min(limit ?? 20, 500))
            let bad = note(session, place, path, text)
            let masked = state.guards[session, default: .init()].masker.mask(text, file: files.root + "/" + path).text
            return Injection.wrap(masked, path: path, suspicious: bad)
        }
        let f = try readText(files, path, session)
        let bad = note(session, place, path, f.text)
        let all = Diff.lines(f.masked)
        var start = offset
        if let tail = try a.int("tail", 1...100_000) {
            guard offset == 0 else { throw GateError(.badArguments, "Pass `tail` or `offset`, not both.") }
            // The line break that ends a file is not a line of its own.
            start = max(0, all.count - tail - (all.last == "" ? 1 : 0))
        }
        var part: [String] = [], size = 0, at = min(start, all.count)
        let from = at
        while at < all.count, part.count < limit ?? .max, part.isEmpty || size + all[at].count < maxText {
            part.append(String(all[at].prefix(maxText)))
            size += all[at].count + 1
            at += 1
        }
        var text = part.joined(separator: "\n")
        if part.isEmpty, offset > 0 {
            text = "(the file has \(all.count) lines, so there is nothing from offset \(offset) on)"
        } else if at < all.count {
            text += "\n(lines \(from + 1) to \(at) of \(all.count); pass offset \(at) for more)"
        } else if from > 0 {
            text += "\n(lines \(from + 1) to \(at) of \(all.count); that is the end of the file)"
        }
        return Injection.wrap(text, path: path, suspicious: bad)
    }
    static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    private func propose(_ files: SafeFiles, _ place: Place, _ path: String, _ args: JSONValue, _ session: UUID,
                         _ agent: String, _ mode: Mode, deleting: Bool) throws -> Proposal {
        guard !path.isEmpty else { throw GateError(.badArguments, "`path` is needed.") }
        guard place.isAllowed(path) else { throw GateError(.notAllowed, "\(path) is not in the allowed list for \(place.name).") }
        let fileKey = files.root + "/" + path
        let guardState = state.guards[session, default: .init()]
        var reasons: [AskReason] = []
        if place.requireApproval { reasons.append(.placeRule) } else if mode == .manual { reasons.append(.manual) }

        var kind = ChangeKind.edit, format = FileFormat.text, diff: [DiffLine] = []
        var before: Data?, sha: String?, after: Data?, folders: [String] = []

        if deleting {
            let (raw, stamp) = try files.read(path, limit: 200_000_000)
            (before, sha, kind, format) = (raw, stamp.sha, .delete, FileFormat.detect(raw))
            if format != .sqlite, format != .binary, raw.count < 200_000 { diff = Diff.make(try readText(files, path, session).masked, "") }
            reasons.append(.delete)
        } else if let content = args["content"]?.stringValue, try files.entry(path) == nil {
            try Args.checkName(path)
            folders = try foldersToMake(files, place, above: path, Args(args).flag("make_folders"))
            let text = try guardState.masker.unmask(content, file: fileKey)
            (after, kind) = (Data(text.utf8), .create)
            diff = Diff.make("", content)
            if mode != .auto { reasons.append(.newFile) }
            if !Masker.labelsIn(content).isEmpty { reasons.append(.privateValue) }
        } else {
            let f = try readText(files, path, session)
            (before, sha, format) = (f.raw, f.stamp.sha, f.format)
            guard f.raw.count <= 2_000_000 else { throw GateError(.tooLarge, "Files over 2 MB can be read but not edited.") }
            if !Masker.labelsIn(f.text).isEmpty {
                throw GateError(.editMismatch, "This file already contains text that looks like a private-value label, so it cannot be edited safely.")
            }
            var text = f.masked, restores = false
            let whole = args["content"]?.stringValue
            if let whole {
                guard try Args(args).flag("overwrite") else {
                    throw GateError(.exists, "\(path) already exists. Use `edits` to change parts of it, or pass overwrite to replace all of it.")
                }
                (text, restores) = (whole, !Masker.labelsIn(whole).isEmpty)
            }
            let edits = args["edits"]?.arrayValue ?? []
            guard !edits.isEmpty || whole != nil else { throw GateError(.badArguments, "Pass `edits`, or `content` for a new file.") }
            guard edits.isEmpty || whole == nil else { throw GateError(.badArguments, "Pass `edits` or `content`, not both.") }
            for (n, e) in edits.enumerated() {
                guard let old = e["old"]?.stringValue, let new = e["new"]?.stringValue, !old.isEmpty else {
                    throw GateError(.badArguments, "Edit \(n + 1) needs `old` and `new` text.")
                }
                let found = text.ranges(of: old), all = try Args(e).flag("all")
                guard found.count == 1 || (all && !found.isEmpty) else {
                    throw GateError(.editMismatch, found.isEmpty
                        ? "Edit \(n + 1): that text is not in \(path). Read the file again and copy it exactly."
                        : "Edit \(n + 1): that text appears \(found.count) times. Include more of the lines around it, or pass all to change every one.")
                }
                if !Masker.labelsIn(new).isEmpty { restores = true }
                if all { text = text.replacingOccurrences(of: old, with: new) } else { text.replaceSubrange(found[0], with: new) }
            }
            guard text != f.masked else { throw GateError(.editMismatch, "These edits change nothing.") }
            let masker = state.guards[session]?.masker ?? guardState.masker
            let full = try masker.unmask(text, file: fileKey)
            after = try Codec.data(full, f.format, original: f.raw)
            diff = Diff.make(f.masked, text)
            if f.format.isPlist { reasons.append(.preferences) }
            if restores { reasons.append(.privateValue) }
            // A value is hidden because of the words around it. Changing those must not bring it out.
            var again = masker
            let hidden = Set(Masker.labelsIn(again.mask(full, file: fileKey).text))
            if !Set(Masker.labelsIn(text)).isSubset(of: hidden) { reasons.append(.unhides) }
        }
        if guardState.suspicious != nil { reasons.append(.suspicious) }
        if guardState.changed.count >= 5, !guardState.changed.contains(fileKey) { reasons.append(.manyFiles) }
        return Proposal(id: UUID(), session: session, agent: agent, placeID: place.id, placeName: place.name, path: path,
                        kind: kind, format: format, diff: diff, note: String((args["reason"]?.stringValue ?? "").prefix(300)),
                        reasons: reasons, created: Date(), before: before, beforeSHA: sha, after: after, folders: folders, task: task(of: session))
    }

    // MARK: Approval

    /// Asks for Face ID, then saves. Works once per proposal. If Face ID is cancelled, the proposal stays open.
    /// `without` leaves out some parts of an edit, by number (see `Proposal.parts`).
    func approve(_ id: UUID, without: Set<Int> = []) async throws -> String {
        guard let p = pending[id] else { throw GateError(.expired, "This change is no longer waiting.") }
        guard await presence.confirmChange(p.question) else {
            throw GateError(.notConfirmed, "Not confirmed. Nothing was saved.")
        }
        return try carry(id, without)
    }
    /// Asks once for all of them. Each is then checked and saved on its own, so one that fails stops no other.
    func approve(_ ids: [UUID]) async throws -> [UUID: Result<String, GateError>] {
        let list = ids.compactMap { pending[$0] }
        guard !list.isEmpty else { throw GateError(.expired, "These changes are no longer waiting.") }
        guard await presence.confirmChange(list.count == 1 ? list[0].question : "Approve \(list.count) changes") else {
            throw GateError(.notConfirmed, "Not confirmed. Nothing was saved.")
        }
        var out: [UUID: Result<String, GateError>] = [:]
        for p in list {
            do { out[p.id] = .success(try carry(p.id, [])) }
            catch { out[p.id] = .failure(error as? GateError ?? GateError(.ioFailed, error.localizedDescription)) }
        }
        return out
    }
    private func carry(_ id: UUID, _ without: Set<Int>) throws -> String {
        // Asking let other work run, so look again before using it up.
        guard !state.paused, var p = pending[id] else { throw GateError(.expired, "This change is no longer waiting.") }
        let parts = p.total
        if !without.isEmpty { p = try p.leaving(out: without) }
        pending[id] = nil
        do {
            let text = try commit(p) + (without.isEmpty ? "" : " The person left out \(without.count) of the \(parts) parts you proposed. Read the file again to see what was saved.")
            state.log.add(session: p.session, task: p.task, agent: "You", action: "approve", place: p.placeName, path: p.path, result: "OK")
            try save()
            return text
        } catch let e as GateError {
            state.log.add(session: p.session, task: p.task, agent: "You", action: "approve", place: p.placeName, path: p.path, result: e.code.rawValue)
            try? save()
            throw e
        }
    }
    func decline(_ id: UUID) throws {
        guard let p = pending.removeValue(forKey: id) else { return }
        state.log.add(session: p.session, task: p.task, agent: "You", action: "decline", place: p.placeName, path: p.path, result: "OK")
        try save()
    }

    /// Copy first, then change, then check. Rules are read again here in case they changed while waiting.
    private func commit(_ p: Proposal) throws -> String {
        if p.plan != nil { return try carryOut(p) }
        if p.kind == .handOver {
            grants[p.id] = Grant(session: p.session, place: p.placeID, path: p.path, entries: p.handing, until: Date().addingTimeInterval(900))
            return "Approved."
        }
        guard let place = state.places.first(where: { $0.id == p.placeID }), place.permission == .readWrite,
              !place.isDenied(p.path), place.isAllowed(p.path), p.kind != .delete || place.allowDelete else {
            throw GateError(.expired, "The rules changed while this was waiting.")
        }
        let (files, root) = try openFiles(place, p.path)
        defer { root.close() }
        var after = p.after, merged = false
        var now: (data: Data, stamp: FileStamp)?
        if p.kind != .create {
            let cur = try files.read(p.path, limit: 200_000_000)
            now = cur
            if cur.stamp.sha != p.beforeSHA {
                guard p.kind == .edit, p.format == .text, let b = p.before, let a = p.after,
                      let m = Diff.merge(base: String(decoding: b, as: UTF8.self), ours: String(decoding: cur.data, as: UTF8.self),
                                         theirs: String(decoding: a, as: UTF8.self)) else {
                    throw GateError(.conflict, "\(p.path) changed since it was read. Read it again.")
                }
                after = Data(m.utf8)
                merged = true
            }
        }
        var snap = Snapshot(session: p.session, agent: p.agent, placeID: p.placeID, placeName: p.placeName, path: p.path, kind: p.kind)
        let lines = Diff.counts(p.diff)
        (snap.task, snap.note, snap.added, snap.removed) = (p.task, p.note.isEmpty ? nil : p.note, lines.added, lines.removed)
        if let now {
            try Self.write(now.data, to: copyURL(now.stamp.sha))
            snap.before = now.stamp
        }
        if let after, p.kind != .delete {
            try Self.write(after, to: copyURL(Hash.hex(after)))
            snap.afterSHA = Hash.hex(after)
        }
        if p.kind == .create {
            guard try files.missingFolders(above: p.path) == p.folders else { throw GateError(.conflict, "The folders above \(p.path) changed. Try again.") }
            snap.folders = p.folders.isEmpty ? nil : p.folders
        }
        state.snapshots.append(snap)
        try save()
        do {
            if p.kind == .delete { try files.delete(p.path, expecting: now!.stamp.sha) }
            else {
                for f in p.folders { try files.makeFolder(f) }
                try files.write(p.path, after!, expecting: now?.stamp.sha)
            }
        } catch {
            for f in p.folders.reversed() { try? files.removeFolder(f) }
            state.snapshots.removeAll { $0.id == snap.id }
            try? save()
            throw error
        }
        state.guards[p.session, default: .init()].changed.insert(files.root + "/" + p.path)
        prune()
        let n = Diff.counts(p.diff)
        switch p.kind {
        case .delete: return "Deleted \(p.path). A copy is kept so it can be undone."
        case .create: return "Created \(p.path)."
        default: return "Saved \(p.path): \(n.added) lines added, \(n.removed) removed." + (merged ? " Newer changes in the file were kept." : "")
        }
    }

    /// Puts a file back. If it was edited since, the later edits are kept where they do not clash.
    func undo(_ id: UUID) throws -> String {
        guard let i = state.snapshots.firstIndex(where: { $0.id == id }), !state.snapshots[i].undone else {
            throw GateError(.notFound, "This change was already undone.")
        }
        let s = state.snapshots[i]
        if let b = s.batch {
            let message = try undoBatch(s, b)
            state.snapshots[i].undone = true
            state.log.add(session: s.session, task: s.task, agent: "You", action: "undo", place: s.placeName, path: s.path, result: "OK")
            try save()
            return message
        }
        guard let place = state.places.first(where: { $0.id == s.placeID }) else {
            throw GateError(.unknownPlace, "\(s.placeName) was removed. Add it again to undo changes there.")
        }
        let (files, root) = try openFiles(place, s.path)
        defer { root.close() }
        let current = try? files.read(s.path, limit: 200_000_000)
        var message = "\(s.path) is back to how it was."
        switch s.kind {
        case .create:
            guard let current else { break }
            guard current.stamp.sha == s.afterSHA else { throw GateError(.conflict, "\(s.path) was edited since. Delete it yourself if you do not need it.") }
            try files.delete(s.path, expecting: current.stamp.sha)
            for f in (s.folders ?? []).reversed() { try? files.removeFolder(f) }
            message = "\(s.path) was removed."
        case .delete:
            guard current == nil else { throw GateError(.conflict, "There is a new file at \(s.path).") }
            guard let b = s.before else { break }
            for f in try files.missingFolders(above: s.path) { try files.makeFolder(f) }
            try files.write(s.path, Data(contentsOf: copyURL(b.sha)), expecting: nil, mode: b.mode, modified: b.modified)
        case .edit:
            guard let b = s.before, let current else { throw GateError(.notFound, "\(s.path) is no longer there.") }
            let old = try Data(contentsOf: copyURL(b.sha))
            if current.stamp.sha == s.afterSHA {
                try files.write(s.path, old, expecting: current.stamp.sha, mode: b.mode, modified: b.modified)
            } else {
                guard let a = s.afterSHA, let after = try? Data(contentsOf: copyURL(a)), FileFormat.detect(old) == .text,
                      let m = Diff.merge(base: String(decoding: after, as: UTF8.self), ours: String(decoding: current.data, as: UTF8.self),
                                         theirs: String(decoding: old, as: UTF8.self)) else {
                    throw GateError(.conflict, "\(s.path) was edited in the same spot since, so it cannot be undone cleanly.")
                }
                try files.write(s.path, Data(m.utf8), expecting: current.stamp.sha)
                message = "Undone. Later edits in \(s.path) were kept."
            }
        case .folder, .copy, .move, .upload, .handOver: break   // These have a batch, handled above.
        }
        state.snapshots[i].undone = true
        state.log.add(session: s.session, task: s.task, agent: "You", action: "undo", place: s.placeName, path: s.path, result: "OK")
        try save()
        return message
    }

    func prune(keep: Int = 1500) {
        guard state.snapshots.count > keep else { return }
        state.snapshots.removeFirst(state.snapshots.count - keep)
        let used = Set(state.snapshots.flatMap(\.kept))
        let dir = store.appendingPathComponent("copies")
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where !used.contains(n) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(n))
        }
    }
}
