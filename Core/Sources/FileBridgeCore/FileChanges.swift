import Foundation

/// Files sent from Linux to a place.
struct Upload: Sendable {
    struct File: Sendable { var path: String; var data: Data }
    /// What the thing was called in Linux, for when it lands inside a folder.
    var name: String
    /// One file, or everything under a folder, with paths inside it.
    var files: [File]
    var folders: [String] = []
    var isFolder = false
    /// Links and other things that are not plain files, which are left out.
    var leftOut = 0
}

/// Everything a copy, move, new folder or upload will do. It is worked out once to ask the person
/// and again when they approve. If the two differ, something changed meanwhile and nothing is done.
struct Plan: Hashable, Sendable {
    struct Write: Hashable, Sendable {
        /// The file it comes from, as it was. Nil for an upload.
        var from: FileEntry?
        /// Which file of the upload.
        var upload: Int?
        var path: String
        var size: Int
        /// Hash of the file that is replaced.
        var replaces: String?
    }
    var toPlace: UUID
    var toName: String
    /// The real folder of that place, so files are counted once however they are reached.
    var root: String
    var to: String
    var folders: [String] = []
    var writes: [Write] = []
    /// One step, for a move inside a place.
    var renames = false
    var isFolder = false
    /// Files inside a folder that the rules block or that are not plain files.
    var skipped = 0
    var same = 0
    var note = ""

    /// What the person sees on the approval card.
    var lines: [String] {
        var out = writes.prefix(30).map { w in
            (w.from.map { $0.path + " → " } ?? "") + w.path + "  \(w.size) bytes" + (w.replaces == nil ? "" : ", replaces the file there")
        }
        if writes.count > 30 { out.append("and \(writes.count - 30) more files") }
        if writes.isEmpty { out = folders.prefix(30).map { $0 + "/" } }
        if skipped > 0 { out.append("\(skipped) left out: blocked by your rules, or not plain files") }
        return out
    }
}

extension Gate {
    static let maxFiles = 2_000
    static let maxBytes = 500_000_000

    /// Skips what an agent must not see while listing.
    func hidden(_ files: SafeFiles, _ place: Place) -> (String) -> Bool {
        { place.isDenied($0) || self.isOwn(files.root + "/" + $0) }
    }
    private func blocks(_ files: SafeFiles, _ place: Place, _ path: String, isFile: Bool) -> Bool {
        hidden(files, place)(path) || (isFile && !place.isAllowed(path))
    }
    /// True when File-Bridge's own data is somewhere under this folder. Moving it would take that
    /// data out from under its protection.
    private func holdsOwn(_ files: SafeFiles, _ path: String) -> Bool { own.hasPrefix((files.root + "/" + path).lowercased() + "/") }

    func openPlace(_ name: String) throws -> Place {
        guard let p = state.places.first(where: { $0.name.lowercased() == name.lowercased() }), p.permission != .off else {
            throw GateError(.unknownPlace, "There is no open place called \(name). Call inspect with no place to see the list.")
        }
        return p
    }

    /// Folders to make above `path`, checked against the rules.
    func foldersToMake(_ files: SafeFiles, _ place: Place, above path: String, _ allowed: Bool) throws -> [String] {
        let missing = try files.missingFolders(above: path)
        guard missing.isEmpty || allowed else {
            throw GateError(.notFound, "The folder \(missing[0]) does not exist. Pass make_folders to make it.")
        }
        for f in missing where hidden(files, place)(f) { throw GateError(.excluded, "The rules for \(place.name) block \(f).") }
        return missing
    }

    private func writable(_ p: Place) throws {
        guard p.permission == .readWrite else { throw GateError(.readOnly, "\(p.name) is read only.") }
    }
    /// The hash of a file about to be replaced.
    private func replacing(_ files: SafeFiles, _ path: String) throws -> String {
        let old = try files.read(path, limit: 200_000_000)
        guard FileFormat.detect(old.data) != .sqlite else { throw GateError(.databaseReadOnly, "\(path) is a database, so it is not replaced. Its app may be using it.") }
        return old.stamp.sha
    }

    func plan(_ kind: ChangeKind, _ place: Place, _ path: String, _ args: JSONValue, _ upload: Upload?) throws -> Plan {
        switch kind {
        case .folder: try planFolder(place, path)
        case .upload: try planUpload(place, path, upload!, makeFolders: Args(args).flag("make_folders"))
        default: try planTransfer(place, path, Args(args), move: kind == .move)
        }
    }

    private func planFolder(_ place: Place, _ path: String) throws -> Plan {
        guard !path.isEmpty else { throw GateError(.badArguments, "`path` is needed.") }
        try writable(place)
        try Args.checkName(path)
        guard place.isAllowed(path) else { throw GateError(.notAllowed, "\(path) is not in the allowed list for \(place.name).") }
        let (files, root) = try openFiles(place, path)
        defer { root.close() }
        var p = Plan(toPlace: place.id, toName: place.name, root: files.root, to: path, isFolder: true)
        if let there = try files.entry(path) {
            guard there.kind == .folder else { throw GateError(.exists, "There is already a file at \(path).") }
            return p
        }
        p.folders = try foldersToMake(files, place, above: path, true) + [path]
        return p
    }

    private func planTransfer(_ place: Place, _ path: String, _ a: Args, move: Bool) throws -> Plan {
        guard !path.isEmpty else { throw GateError(.badArguments, "`path` is needed: the file or folder to \(move ? "move" : "copy").") }
        guard let target = a.v["to"]?.stringValue else { throw GateError(.badArguments, "`to` is needed: the new path.") }
        let dest = try a.text("to_place").map(openPlace) ?? place
        let inside = dest.id == place.id
        if move { try writable(place) }
        try writable(dest)
        let overwrite = try a.flag("overwrite")

        let (src, srcRoot) = try openFiles(place, path)
        defer { srcRoot.close() }
        guard let source = try src.entry(path) else { throw GateError(.notFound, "\(path) does not exist.") }
        guard source.kind != .link else { throw GateError(.symlink, "\(path) is a link. Links are never followed.") }
        let isFolder = source.kind == .folder

        // Like cp and mv, an existing folder means "into it".
        var to = try SafeFiles.normal(target)
        do {
            let (d, r) = try openFiles(dest, to)
            defer { r.close() }
            if try d.entry(to)?.kind == .folder { to += (to.isEmpty ? "" : "/") + path.split(separator: "/").last! }
        }
        try Args.checkName(to)
        let (dst, dstRoot) = try openFiles(dest, to)
        defer { dstRoot.close() }
        // Two places can overlap, so compare where things really are.
        let fromFull = src.root + "/" + path, toFull = dst.root + "/" + to
        guard fromFull != toFull else { throw GateError(.badArguments, "That is where it already is.") }
        guard !isFolder || !toFull.hasPrefix(fromFull + "/") else { throw GateError(.badArguments, "A folder cannot go inside itself.") }
        if blocks(src, place, path, isFile: false) { throw GateError(.excluded, "The rules for \(place.name) block \(path).") }
        if dest.isDenied(to) { throw GateError(.excluded, "The rules for \(dest.name) block \(to).") }
        if !isFolder {
            guard place.isAllowed(path) else { throw GateError(.notAllowed, "\(path) is not in the allowed list for \(place.name).") }
            guard dest.isAllowed(to) else { throw GateError(.notAllowed, "\(to) is not in the allowed list for \(dest.name).") }
        }

        var p = Plan(toPlace: dest.id, toName: dest.name, root: dst.root, to: to, isFolder: isFolder)
        p.folders = try foldersToMake(dst, dest, above: to, a.flag("make_folders"))
        p.renames = move && inside
        let there = try dst.entry(to)

        if !isFolder {
            guard source.size <= 200_000_000 || p.renames else { throw GateError(.tooLarge, "\(path) is over 200 MB, so it can only be moved inside \(place.name).") }
            var w = Plan.Write(from: source, path: to, size: source.size)
            if let there {
                guard there.kind == .file else { throw GateError(.exists, "There is already something else at \(to).") }
                guard overwrite else { throw GateError(.exists, "\(to) already exists. Pass overwrite to replace it.") }
                w.replaces = try replacing(dst, to)
            }
            if move, !inside, !place.allowDelete {
                throw GateError(.deleteOff, "Moving a file to another place removes it from \(place.name), where deleting is turned off. Copy it instead.")
            }
            if let wal = try src.entry(path + "-wal"), wal.kind == .file, wal.size > 0 {
                guard !move else { throw GateError(.databaseReadOnly, "\(path) is a database its app is using, so it cannot be moved.") }
                p.note = " Its app keeps the newest rows in a separate file, so the copy may be missing them."
            }
            p.writes = [w]
            return p
        }

        guard there == nil else { throw GateError(.exists, "\(to) already exists. Folders are never merged or replaced.") }
        guard inside || !move else { throw GateError(.badArguments, "A folder can only be moved inside its own place. Copy it instead.") }
        let all = try src.list(path, depth: 64, limit: 20_000)
        guard !all.more else { throw GateError(.tooLarge, "\(path) holds more than 20000 items. Work on its subfolders instead.") }
        func new(_ e: FileEntry) -> String { to + e.path.dropFirst(path.count) }

        if move {
            // Rules go by path, so moving a folder must not carry anything out from under them.
            let held = holdsOwn(src, path) || all.entries.contains { e in
                blocks(src, place, e.path, isFile: e.kind != .folder) || blocks(dst, dest, new(e), isFile: e.kind != .folder)
            }
            guard !held else { throw GateError(.excluded, "\(path) holds files the rules block, so it cannot be moved as a whole.") }
            p.writes = all.entries.filter { $0.kind == .file }.map { Plan.Write(from: $0, path: new($0), size: $0.size) }
            return p
        }
        p.folders.append(to)
        for e in all.entries {
            let n = new(e)
            if e.kind == .link || blocks(src, place, e.path, isFile: e.kind == .file) || blocks(dst, dest, n, isFile: e.kind == .file) {
                if e.kind != .folder { p.skipped += 1 }
                continue
            }
            if e.kind == .folder { p.folders.append(n) } else { p.writes.append(.init(from: e, path: n, size: e.size)) }
        }
        try checkSize(p.writes)
        return p
    }

    private func checkSize(_ w: [Plan.Write]) throws {
        guard w.count <= Self.maxFiles else { throw GateError(.tooLarge, "That is \(w.count) files. The limit is \(Self.maxFiles) at a time.") }
        guard w.reduce(0, { $0 + $1.size }) <= Self.maxBytes, w.allSatisfy({ $0.size <= 200_000_000 }) else {
            throw GateError(.tooLarge, "The limit is \(Self.maxBytes / 1_000_000) MB at a time, and 200 MB for one file.")
        }
    }

    private func planUpload(_ place: Place, _ path: String, _ up: Upload, makeFolders: Bool) throws -> Plan {
        try writable(place)
        var to = path
        let (files, root) = try openFiles(place, to)
        defer { root.close() }
        let there = try files.entry(to)
        if there?.kind == .link { throw GateError(.symlink, "\(to) is a link. Links are never followed.") }
        if up.isFolder {
            guard there == nil || there?.kind == .folder else { throw GateError(.exists, "There is a file at \(to), so a folder cannot go there.") }
        } else if there?.kind == .folder {
            to = try SafeFiles.normal((to.isEmpty ? "" : to + "/") + up.name)
        }
        guard !to.isEmpty || up.isFolder else { throw GateError(.badArguments, "A file name is needed.") }
        try Args.checkName(to)
        if !to.isEmpty, hidden(files, place)(to) { throw GateError(.excluded, "The rules for \(place.name) block \(to).") }

        var p = Plan(toPlace: place.id, toName: place.name, root: files.root, to: to, isFolder: up.isFolder, skipped: up.leftOut)
        var made = Set<String>()
        func make(_ f: String) { if made.insert(f).inserted { p.folders.append(f) } }
        if !to.isEmpty { try foldersToMake(files, place, above: to, makeFolders).forEach(make) }
        if up.isFolder, there == nil { make(to) }

        func full(_ inner: String) throws -> String {
            let n = try SafeFiles.normal(inner)
            return up.isFolder ? (to.isEmpty ? n : n.isEmpty ? to : to + "/" + n) : to
        }
        for f in up.folders {
            let n = try full(f)
            if n.isEmpty || n == to { continue }
            try Args.checkName(n)
            if hidden(files, place)(n) { continue }
            for m in try files.missingFolders(above: n + "/x") where !hidden(files, place)(m) { make(m) }
        }
        var taken = Set<String>()
        for (i, f) in up.files.enumerated() {
            let n = try full(f.path)
            try Args.checkName(n)
            guard taken.insert(n).inserted else { throw GateError(.badArguments, "\(n) is in there twice.") }
            if blocks(files, place, n, isFile: true) {
                guard up.isFolder else { throw GateError(.notAllowed, "\(n) is not in the allowed list for \(place.name).") }
                p.skipped += 1
                continue
            }
            if up.isFolder { try files.missingFolders(above: n).forEach(make) }
            var w = Plan.Write(upload: i, path: n, size: f.data.count)
            if let e = try files.entry(n) {
                guard e.kind == .file else { throw GateError(.exists, "\(n) is \(e.kind == .folder ? "a folder" : "a link") there, so a file cannot replace it.") }
                if e.size == f.data.count, try files.read(n, limit: 200_000_000).data == f.data { p.same += 1; continue }
                w.replaces = try replacing(files, n)
            }
            p.writes.append(w)
        }
        try checkSize(p.writes)
        return p
    }

    // MARK: Asking

    /// Why the person must be asked. Empty means the rules let it go ahead.
    private func reasons(_ kind: ChangeKind, _ place: Place, _ p: Plan, _ mode: Mode, _ session: UUID, _ family: [UUID]) -> [AskReason] {
        var out: [AskReason] = []
        let dest = state.places.first { $0.id == p.toPlace } ?? place
        if (place.requireApproval && kind != .copy) || dest.requireApproval { out.append(.placeRule) } else if mode == .manual { out.append(.manual) }
        if kind == .move, mode != .auto { out.append(.moves) }
        if kind == .copy || kind == .upload, mode != .auto, p.writes.contains(where: { $0.replaces == nil }) { out.append(.newFile) }
        // Edits show as a diff and can be merged. Swapping a whole file for another is a bigger step.
        if kind != .upload, p.writes.contains(where: { $0.replaces != nil }) { out.append(.overwrite) }
        if dest.id != place.id { out.append(.otherPlace) }
        if ([session] + family).contains(where: { state.guards[$0]?.suspicious != nil }) { out.append(.suspicious) }
        let changed = state.guards[session]?.changed ?? []
        if kind != .folder, changed.union(p.writes.map { "\(p.root)/\($0.path)" }).count > max(5, changed.count) { out.append(.manyFiles) }
        return out
    }

    /// Copy, move, make a folder, or take an upload: done at once if the rules allow, otherwise asked.
    func change(_ kind: ChangeKind, _ place: Place, _ path: String, _ args: JSONValue, _ upload: Upload? = nil,
                session: UUID, family: [UUID] = [], agent: String, mode: Mode) throws -> Outcome {
        guard mode != .plan else { throw GateError(.planMode, "Plan mode is on. Describe the change instead of making it.") }
        let p = try plan(kind, place, path, args, upload)
        if kind == .folder, p.folders.isEmpty { return .done("\(path) is already there.") }
        if kind == .upload, p.writes.isEmpty, p.folders.isEmpty {
            return .done("Nothing to save: \(p.same) \(p.same == 1 ? "file is" : "files are") already the same." + Self.left(p))
        }
        var why = reasons(kind, place, p, mode, session, family)
        var diff: [DiffLine] = []
        if let upload {
            let (files, root) = try openFiles(place, p.to)
            defer { root.close() }
            for w in p.writes {
                let new = upload.files[w.upload!].data, format = FileFormat.detect(new)
                if w.replaces != nil {
                    if format.isPlist { why.append(.preferences) }
                    // Without a diff to look at, replacing is not a plain edit.
                    if format != .text, format != .xmlPlist { why.append(.overwrite) }
                }
                guard diff.count < 400, new.count < 200_000, let b = try? Codec.text(new, format) else { continue }
                let a = w.replaces == nil ? "" : ((try? readText(files, w.path, session))?.masked ?? "")
                guard a.utf8.count < 200_000 else { continue }
                let masked = state.guards[session, default: .init()].masker.mask(b, file: files.root + "/" + w.path).text
                if p.writes.count > 1 { diff.append(DiffLine(kind: .gap, text: w.path, old: nil, new: nil)) }
                diff += Diff.make(a, masked)
            }
        }
        var once = Set<AskReason>()
        let proposal = Proposal(id: UUID(), session: session, agent: agent, placeID: place.id, placeName: place.name,
                                path: kind == .upload ? p.to : path, kind: kind, format: .binary, diff: diff,
                                note: String((args["reason"]?.stringValue ?? "").prefix(300)), reasons: why.filter { once.insert($0).inserted },
                                created: Date(), before: nil, beforeSHA: nil, after: nil, plan: p, args: args, upload: upload, asked: path, task: task(of: session))
        if proposal.reasons.isEmpty { return .done(try carryOut(proposal)) }
        wait(proposal)
        return .ask(proposal)
    }

    private static func left(_ p: Plan) -> String {
        p.skipped == 0 ? "" : " \(p.skipped) \(p.skipped == 1 ? "file was" : "files were") left out: blocked by the rules, or not plain files."
    }

    // MARK: Doing

    /// Checks everything again, keeps a copy of whatever is replaced, writes the record, then acts.
    /// If any step fails, the steps before it are taken back.
    func carryOut(_ p: Proposal) throws -> String {
        guard let was = p.plan, let place = state.places.first(where: { $0.id == p.placeID }), place.permission != .off else {
            throw GateError(.expired, "The rules changed while this was waiting.")
        }
        let now = try plan(p.kind, place, p.asked, p.args, p.upload)
        guard now == was, let dest = state.places.first(where: { $0.id == now.toPlace }) else {
            throw GateError(.conflict, "Something changed while this was waiting. Look again and ask once more.")
        }
        let (src, srcRoot) = try openFiles(place, p.path)
        defer { srcRoot.close() }
        let (dst, dstRoot) = try openFiles(dest, now.to)
        defer { dstRoot.close() }

        func bytes(_ w: Plan.Write) throws -> (Data, FileStamp?) {
            if let i = w.upload { return (p.upload!.files[i].data, nil) }
            let r = try src.read(w.from!.path, limit: 200_000_000)
            return (r.data, r.stamp)
        }
        var snap = Snapshot(session: p.session, agent: p.agent, placeID: p.placeID, placeName: p.placeName, path: p.path, kind: p.kind)
        snap.folders = now.folders
        (snap.task, snap.note) = (p.task, p.note.isEmpty ? nil : p.note)
        var batch = Batch(placeID: dest.id, placeName: dest.name, to: now.to, renamed: now.renames)
        for w in now.writes {
            var before: FileStamp?
            if let sha = w.replaces {
                let old = try dst.read(w.path, limit: 200_000_000)
                guard old.stamp.sha == sha else { throw GateError(.conflict, "\(w.path) changed while saving.") }
                try keep(old.data, sha)
                before = old.stamp
            }
            if now.renames, before == nil { continue }   // moving back needs no record of each file
            let (data, stamp) = try bytes(w)
            if p.kind == .move, !now.renames { try keep(data, stamp!.sha); snap.before = stamp }
            batch.items.append(.init(path: w.path, before: before, afterSHA: stamp?.sha ?? Hash.hex(data)))
        }
        snap.batch = batch
        try record(snap)

        var made: [String] = [], done: [Batch.Item] = []
        do {
            for f in now.folders { try dst.makeFolder(f); made.append(f) }
            if now.renames { try dst.rename(p.path, to: now.to, replacing: now.writes.first?.replaces) } else {
                for (w, item) in zip(now.writes, batch.items) {
                    let (data, stamp) = try bytes(w)
                    guard Hash.hex(data) == item.afterSHA else { throw GateError(.conflict, "\(w.from?.path ?? w.path) changed while saving.") }
                    try dst.write(w.path, data, expecting: w.replaces, mode: w.replaces == nil ? stamp?.mode : nil)
                    done.append(item)
                }
                if p.kind == .move { try src.delete(p.path, expecting: snap.before!.sha) }
            }
        } catch {
            for i in done.reversed() { _ = try? putBack(dst, i) }
            for f in made.reversed() { try? dst.removeFolder(f) }
            unrecord(snap.id)
            throw error
        }
        state.guards[p.session, default: .init()].changed.formUnion(now.writes.map { "\(now.root)/\($0.path)" })
        prune()

        let at = dest.id == place.id ? now.to : "\(dest.name)/\(now.to)"
        let count = now.isFolder ? " \(now.writes.count) \(now.writes.count == 1 ? "file" : "files")." : ""
        switch p.kind {
        case .folder: return "Made the folder \(now.to)."
        case .move: return "Moved \(p.path) to \(at)."
        case .upload:
            let new = now.writes.filter { $0.replaces == nil }.count
            return "Saved to \(dest.name)/\(now.to): \(new) new, \(now.writes.count - new) changed, \(now.same) already the same." + Self.left(now)
        default: return "Copied \(p.path) to \(at)." + count + now.note + Self.left(now)
        }
    }

    /// Takes one written file back. False when it was edited since, so it is left alone.
    private func putBack(_ files: SafeFiles, _ i: Batch.Item) throws -> Bool {
        let cur: (data: Data, stamp: FileStamp)?
        do { cur = try files.read(i.path, limit: 200_000_000) } catch let e as GateError where e.code == .notFound { cur = nil }
        if let cur, cur.stamp.sha != i.afterSHA { return false }
        if let b = i.before { try files.write(i.path, kept(b.sha), expecting: cur?.stamp.sha, mode: b.mode, modified: b.modified) }
        else if let cur { try files.delete(i.path, expecting: cur.stamp.sha) }
        return true
    }

    // MARK: Undoing

    func undoBatch(_ s: Snapshot, _ b: Batch) throws -> String {
        guard let dest = state.places.first(where: { $0.id == b.placeID }) else {
            throw GateError(.unknownPlace, "\(b.placeName) was removed. Add it again to undo changes there.")
        }
        let (dst, root) = try openFiles(dest, b.to)
        defer { root.close() }
        var message = "", left = 0
        switch s.kind {
        case .folder:
            for f in (s.folders ?? []).reversed() {
                do { try dst.removeFolder(f) } catch let e as GateError where e.code == .conflict {
                    throw GateError(.conflict, "\(f) has something in it now, so it was kept.")
                } catch let e as GateError where e.code == .notFound {}
            }
            return "\(b.to) was removed."
        case .move where b.renamed:
            guard try dst.entry(b.to) != nil else { throw GateError(.notFound, "\(b.to) is no longer there.") }
            guard try dst.entry(s.path) == nil else { throw GateError(.conflict, "There is something new at \(s.path).") }
            for f in try dst.missingFolders(above: s.path) { try dst.makeFolder(f) }
            try dst.rename(b.to, to: s.path)
            for i in b.items { if let old = i.before { try dst.write(i.path, kept(old.sha), expecting: nil, mode: old.mode, modified: old.modified) } }
            message = "\(s.path) is back where it was."
        case .move:
            guard let home = state.places.first(where: { $0.id == s.placeID }), let was = s.before, let item = b.items.first else {
                throw GateError(.unknownPlace, "\(s.placeName) was removed. Add it again to undo changes there.")
            }
            let (src, srcRoot) = try openFiles(home, s.path)
            defer { srcRoot.close() }
            guard try src.entry(s.path) == nil else { throw GateError(.conflict, "There is something new at \(s.path).") }
            for f in try src.missingFolders(above: s.path) { try src.makeFolder(f) }
            // Edits made since then go back with it.
            let cur = try dst.entry(b.to) == nil ? nil : try dst.read(b.to, limit: 200_000_000)
            let same = cur == nil || cur!.stamp.sha == was.sha
            try src.write(s.path, cur?.data ?? kept(was.sha), expecting: nil, mode: was.mode, modified: same ? was.modified : nil)
            if let cur { _ = try putBack(dst, .init(path: b.to, before: item.before, afterSHA: cur.stamp.sha)) }
            message = "\(s.path) is back in \(s.placeName)."
        default:
            for i in b.items.reversed() { if try !putBack(dst, i) { left += 1 } }
            guard left < b.items.count || b.items.isEmpty else {
                throw GateError(.conflict, "\(b.items.count == 1 ? "\(b.to) was" : "All of these files were") edited since. Delete them yourself if you do not need them.")
            }
            message = "\(b.to.isEmpty ? b.placeName : b.to) is back to how it was."
            if left > 0 { message += " \(left) \(left == 1 ? "file" : "files") edited since were kept." }
        }
        for f in (s.folders ?? []).reversed() { try? dst.removeFolder(f) }
        return message
    }
}
