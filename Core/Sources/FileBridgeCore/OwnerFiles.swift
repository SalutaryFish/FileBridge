import Foundation

// Your own changes, made in the Files tab. No rules and no questions: it is your phone. A copy is
// still kept of everything that is replaced or removed, so each change can be undone in Review.

extension Gate {
    private static let you = "You"
    private func home(_ id: UUID, _ path: String) throws -> (Place, SafeFiles, OpenRoot) {
        guard let p = state.places.first(where: { $0.id == id }) else { throw GateError(.unknownPlace, "This place was removed.") }
        let (f, r) = try openFiles(p, path)
        return (p, f, r)
    }
    private func note(_ kind: ChangeKind, _ p: Place, _ path: String, _ task: UUID?) -> Snapshot {
        var s = Snapshot(session: Self.mine, agent: Self.you, placeID: p.id, placeName: p.name, path: path, kind: kind)
        s.task = task
        return s
    }
    /// One session for all you do yourself.
    static let mine = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    private func task(_ title: String) -> UUID? { beginRun(Self.mine, title: title, agent: Self.you); return task(of: Self.mine) }

    /// Saves a text file you edited. `sha` is what it was when you opened it.
    func ownerSave(_ id: UUID, _ path: String, _ text: String, was sha: String) throws -> FileStamp {
        let (p, files, root) = try home(id, path)
        defer { root.close() }
        let now = try files.read(path, limit: 200_000_000)
        guard now.stamp.sha == sha else { throw GateError(.conflict, "\(path) changed since you opened it, so nothing was saved. Copy your text, then open it again.") }
        let new = try Codec.data(text, FileFormat.detect(now.data), original: now.data)
        try keep(now.data, sha)
        try keep(new, Hash.hex(new))
        // Saves within ten minutes of each other are one change, not twenty.
        if let i = state.snapshots.indices.last, state.snapshots[i].agent == Self.you, state.snapshots[i].kind == .edit, state.snapshots[i].path == path,
           state.snapshots[i].placeID == id, state.snapshots[i].afterSHA == sha, !state.snapshots[i].undone, Date().timeIntervalSince(state.snapshots[i].time) < 600 {
            try files.write(path, new, expecting: sha)
            state.snapshots[i].afterSHA = Hash.hex(new)
            count(i)
            try record(at: i)
        } else {
            var s = note(.edit, p, path, task("Edited \(path)"))
            (s.before, s.afterSHA) = (now.stamp, Hash.hex(new))
            try record(s)
            do { try files.write(path, new, expecting: sha) } catch { unrecord(s.id); throw error }
            if let i = state.snapshots.lastIndex(where: { $0.id == s.id }) { count(i); try record(at: i) }
        }
        return try files.read(path, limit: 200_000_000).stamp
    }
    private func count(_ i: Int) {
        guard let d = difference(state.snapshots[i].id) else { return }
        let n = Diff.counts(d)
        (state.snapshots[i].added, state.snapshots[i].removed) = (n.added, n.removed)
    }

    func ownerNewFile(_ id: UUID, _ path: String) throws {
        let (p, files, root) = try home(id, path)
        defer { root.close() }
        try Args.checkName(path)
        guard try files.entry(path) == nil else { throw GateError(.exists, "\(path) already exists.") }
        var s = note(.create, p, path, task("New file \(path)"))
        s.afterSHA = Hash.hex(Data())
        try keep(Data(), s.afterSHA!)
        try record(s)
        do { try files.write(path, Data(), expecting: nil) } catch { unrecord(s.id); throw error }
    }
    func ownerNewFolder(_ id: UUID, _ path: String) throws {
        let (p, files, root) = try home(id, path)
        defer { root.close() }
        try Args.checkName(path)
        var s = note(.folder, p, path, task("New folder \(path)"))
        (s.folders, s.batch) = ([path], Batch(placeID: id, placeName: p.name, to: path))
        try record(s)
        do { try files.makeFolder(path) } catch { unrecord(s.id); throw error }
    }
    /// Renames, or moves inside the same place.
    func ownerMove(_ id: UUID, _ paths: [String], into folder: String? = nil, as name: String? = nil) throws {
        let t = task(name.map { "Renamed to \($0)" } ?? "Moved \(paths.count) to \(folder.flatMap { $0.isEmpty ? nil : $0 } ?? "the top")")
        for from in paths {
            let (p, files, root) = try home(id, from)
            defer { root.close() }
            let parts = from.split(separator: "/").map(String.init), last = name ?? parts.last ?? ""
            let to = (folder.map { $0.isEmpty ? [] : [$0] } ?? [parts.dropLast().joined(separator: "/")].filter { !$0.isEmpty }) + [last]
            let path = to.joined(separator: "/")
            try Args.checkName(path)
            if path == from { continue }
            guard !(path + "/").hasPrefix(from + "/") else { throw GateError(.badArguments, "A folder cannot go inside itself.") }
            guard try files.entry(path) == nil else { throw GateError(.exists, "\(path) already exists.") }
            var s = note(.move, p, from, t)
            s.batch = Batch(placeID: id, placeName: p.name, to: path, renamed: true)
            try record(s)
            do { try files.rename(from, to: path) } catch { unrecord(s.id); throw error }
        }
    }
    func ownerDuplicate(_ id: UUID, _ path: String) throws -> String {
        let (p, files, root) = try home(id, path)
        defer { root.close() }
        let (data, stamp) = try files.read(path, limit: 200_000_000)
        let ns = path as NSString, ext = ns.pathExtension, stem = ns.deletingPathExtension
        var to = "", n = 1
        repeat { to = "\(stem) \(n == 1 ? "copy" : "copy \(n)")" + (ext.isEmpty ? "" : "." + ext); n += 1 } while try files.entry(to) != nil
        var s = note(.copy, p, path, task("Duplicated \(path)"))
        s.batch = Batch(placeID: id, placeName: p.name, to: to, items: [.init(path: to, before: nil, afterSHA: stamp.sha)])
        try record(s)
        do { try files.write(to, data, expecting: nil, mode: stamp.mode) } catch { unrecord(s.id); throw error }
        return to
    }
    /// Deletes files, and folders with all they hold. A copy of every file is kept.
    func ownerDelete(_ id: UUID, _ paths: [String]) throws -> Int {
        let (p, files, root) = try home(id, "")
        defer { root.close() }
        var all: [FileEntry] = [], folders: [String] = [], size = 0
        for path in paths {
            guard let e = try files.entry(path) else { continue }
            if e.kind == .link { throw GateError(.symlink, "\(path) is a link. Links are never followed.") }
            if e.kind == .file { all.append(e); continue }
            let found = try files.list(path, depth: 64, limit: 5000)
            guard !found.more else { throw GateError(.tooLarge, "\(path) holds more than 5,000 items. Delete it in smaller steps.") }
            guard !found.entries.contains(where: { $0.kind == .link }) else { throw GateError(.symlink, "\(path) holds links, which are never followed. Delete it in the Files app.") }
            all += found.entries.filter { $0.kind == .file }
            folders += [path] + found.entries.filter { $0.kind == .folder }.map(\.path)
        }
        size = all.reduce(0) { $0 + $1.size }
        guard size < 1_000_000_000 else { throw GateError(.tooLarge, "That is over 1 GB, too much to keep a copy of. Delete it in smaller steps.") }
        for e in all + folders.map({ FileEntry(path: $0, kind: .folder, size: 0, modified: Date()) }) where isOwn(files.root + "/" + e.path) {
            throw GateError(.excluded, "File-Bridge's own data cannot be deleted here.")
        }
        let t = task(paths.count == 1 ? "Deleted \(paths[0])" : "Deleted \(paths.count) items")
        for e in all {
            let (data, stamp) = try files.read(e.path, limit: 1_000_000_000)
            try keep(data, stamp.sha)
            var s = note(.delete, p, e.path, t)
            s.before = stamp
            try record(s)
            do { try files.delete(e.path, expecting: stamp.sha) } catch { unrecord(s.id); throw error }
        }
        for f in folders.sorted(by: { $0.count > $1.count }) { try files.removeFolder(f) }
        prune()
        return all.count
    }

    // MARK: Looking through everything

    enum Look: String, Codable, Sendable, CaseIterable {
        case recent, largest, duplicates, agents, hidden, deleted
        var title: String {
            switch self {
            case .recent: "Recent"; case .largest: "Largest"; case .duplicates: "Duplicates"; case .agents: "By agents"; case .hidden: "Private"; case .deleted: "Deleted"
            }
        }
    }
    struct Found: Hashable, Identifiable, Sendable {
        var place: UUID
        var entry: FileEntry
        /// Files with the same content share this.
        var twin: String?
        /// A deleted file, and the change that brings it back.
        var change: UUID?
        var note: String?
        var id: String { "\(place)/\(entry.path)\(change?.uuidString ?? "")" }
    }

    /// One quick view of a folder and all under it, or of every place.
    func looking(_ look: Look, _ place: UUID?, _ path: String) async throws -> [Found] {
        let places = state.places.filter { place == nil || $0.id == place }
        func inside(_ id: UUID, _ p: String) -> Bool { places.contains { $0.id == id } && (path.isEmpty || p.hasPrefix(path + "/")) }
        switch look {
        case .deleted:
            return state.snapshots.reversed().filter { $0.kind == .delete && !$0.undone && inside($0.placeID, $0.path) }.map {
                Found(place: $0.placeID, entry: FileEntry(path: $0.path, kind: .file, size: $0.before?.size ?? 0, modified: $0.time), change: $0.id, note: "Deleted by \($0.agent)")
            }
        case .agents:
            var seen = Set<String>(), out: [Found] = []
            for s in state.snapshots.reversed() where !s.undone && s.agent != Self.you {
                guard let now = s.now, inside(now.place, now.path), seen.insert("\(now.place)/\(now.path)").inserted,
                      let h = try? home(now.place, now.path) else { continue }
                if let e = try? h.1.entry(now.path), e.kind == .file { out.append(Found(place: now.place, entry: e, note: s.agent)) }
                h.2.close()
            }
            return out
        default: break
        }
        var all: [Found] = []
        for p in places {
            guard let (files, root) = try? openFiles(p, path) else { continue }
            let own = self.own
            // Reading many files takes a while, so it happens beside the gate and agents are not held up.
            all += await Task.detached(priority: .userInitiated) { Self.scan(look, p.id, files, path, own) }.value
            root.close()
        }
        switch look {
        case .recent: return Array(all.sorted { $0.entry.modified > $1.entry.modified }.prefix(300))
        case .largest: return Array(all.sorted { $0.entry.size > $1.entry.size }.prefix(300))
        case .duplicates:
            let twins = Dictionary(grouping: all, by: { $0.twin ?? "" }).filter { $0.value.count > 1 && !$0.key.isEmpty }
            return twins.values.sorted { $0[0].entry.size > $1[0].entry.size }.flatMap { $0.sorted { $0.entry.modified < $1.entry.modified } }
        default: return all
        }
    }
    private static func scan(_ look: Look, _ id: UUID, _ files: SafeFiles, _ path: String, _ own: String) -> [Found] {
        let skip = { (p: String) -> Bool in let f = (files.root + "/" + p).lowercased(); return f == own || f.hasPrefix(own + "/") }
        guard let list = try? files.list(path, depth: 64, limit: 30_000, skip: skip).entries.filter({ $0.kind == .file }) else { return [] }
        switch look {
        case .recent:
            let since = Date().addingTimeInterval(-14 * 86_400)
            return list.filter { $0.modified > since }.map { Found(place: id, entry: $0) }
        case .duplicates:
            // Only files of the same size can be the same, so few have to be read.
            let same = Dictionary(grouping: list.filter { $0.size > 0 && $0.size < 50_000_000 }, by: \.size).values.filter { $0.count > 1 }.flatMap { $0 }
            return same.prefix(4000).compactMap { e in (try? files.read(e.path, limit: 50_000_000)).map { Found(place: id, entry: e, twin: $0.stamp.sha) } }
        case .hidden:
            return list.filter { $0.size > 0 && $0.size < 1_000_000 }.prefix(6000).compactMap { e in
                guard let d = try? files.read(e.path, limit: 1_000_000).data else { return nil }
                let f = FileFormat.detect(d)
                guard f != .binary, f != .sqlite, let t = try? Codec.text(d, f) else { return nil }
                var m = Masker()
                let n = m.mask(t, file: e.path).count
                return n > 0 ? Found(place: id, entry: e, note: "\(n) private \(n == 1 ? "value" : "values")") : nil
            }
        default: return list.map { Found(place: id, entry: $0) }
        }
    }
    /// Files and folders whose name has this text in it, anywhere under a folder.
    func named(_ text: String, _ id: UUID, _ path: String, limit: Int = 300) async throws -> [FileEntry] {
        let (_, files, root) = try home(id, path)
        defer { root.close() }
        return await Task.detached(priority: .userInitiated) {
            let all = (try? files.list(path, depth: 64, limit: 50_000).entries) ?? []
            return Array(all.filter { ($0.path as NSString).lastPathComponent.localizedCaseInsensitiveContains(text) }.prefix(limit))
        }.value
    }
    /// Every file of a place, to count what a rule covers.
    func paths(_ id: UUID) async throws -> [String] {
        let (_, files, root) = try home(id, "")
        defer { root.close() }
        return await Task.detached { ((try? files.list("", depth: 64, limit: 30_000).entries) ?? []).filter { $0.kind == .file }.map(\.path) }.value
    }
    /// Files, and size, of everything under a folder. For its details.
    func weigh(_ id: UUID, _ path: String) async throws -> (files: Int, size: Int, more: Bool) {
        let (_, files, root) = try home(id, path)
        defer { root.close() }
        return await Task.detached {
            let f = try? files.list(path, depth: 64, limit: 50_000)
            let l = (f?.entries ?? []).filter { $0.kind == .file }
            return (l.count, l.reduce(0) { $0 + $1.size }, f?.more ?? false)
        }.value
    }
}
