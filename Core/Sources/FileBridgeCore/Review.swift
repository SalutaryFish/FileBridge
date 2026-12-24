import Foundation

// Review is the log: what waits for a yes, what agents changed, what your rules stopped, and what they
// looked at, as one list. An agent rarely changes one file, so entries can be grouped by task.

struct ReviewEntry: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable { case proposal(UUID), change(UUID), line(Int) }
    enum State: String, Sendable, CaseIterable {
        case waiting, saved, undone, declined, stopped, looked, note
        var title: String {
            switch self {
            case .waiting: "Waiting"; case .saved: "Saved"; case .undone: "Undone"; case .declined: "Declined"
            case .stopped: "Stopped"; case .looked: "Looked"; case .note: "Noted"
            }
        }
    }
    enum What: String, Sendable, CaseIterable {
        case edited, created, moved, copied, deleted, folder, uploaded, handed, read, searched, rules, other
        var title: String {
            switch self {
            case .edited: "Edited"; case .created: "Created"; case .moved: "Moved"; case .copied: "Copied"; case .deleted: "Deleted"
            case .folder: "Made a folder"; case .uploaded: "Saved from Linux"; case .handed: "Given to Linux"
            case .read: "Read"; case .searched: "Searched"; case .rules: "Your rules"; case .other: "Other"
            }
        }
    }
    var id: Source
    var time: Date
    var agent: String
    var session: UUID?
    var task: UUID?
    var what: What
    var state: State
    var placeID: UUID?
    var place: String
    var path: String
    /// Where a copy or move went.
    var to: String?
    var note = ""
    var added = 0
    var removed = 0
    /// How many files one entry stands for.
    var files = 1
    var code: String?

    /// A change to files, or one that waits or was declined.
    var isChange: Bool { [.waiting, .saved, .undone, .declined].contains(state) }
    var name: String { path.split(separator: "/").last.map(String.init) ?? (place.isEmpty ? note : place) }
    var folder: String { ([place] + path.split(separator: "/").dropLast().map(String.init)).filter { !$0.isEmpty }.joined(separator: "/") }
}

enum Review {
    enum Show: String, Codable, Sendable, CaseIterable {
        case waiting, changes, stopped, all
        var title: String { switch self { case .waiting: "Waiting"; case .changes: "Changes"; case .stopped: "Stopped"; case .all: "All" } }
    }
    enum Grouping: String, Codable, Sendable, CaseIterable {
        case task, day, agent, place, none
        var title: String { switch self { case .task: "Task"; case .day: "Day"; case .agent: "Agent"; case .place: "Place"; case .none: "Nothing" } }
    }

    private static func what(_ k: ChangeKind) -> ReviewEntry.What {
        switch k {
        case .edit: .edited; case .create: .created; case .delete: .deleted; case .folder: .folder
        case .copy: .copied; case .move: .moved; case .upload: .uploaded; case .handOver: .handed
        }
    }

    /// Newest first, with everything that waits in front.
    static func entries(_ s: GateState, _ proposals: [Proposal]) -> [ReviewEntry] {
        var out: [ReviewEntry] = []
        for p in proposals {
            let n = Diff.counts(p.diff)
            out.append(ReviewEntry(id: .proposal(p.id), time: p.created, agent: p.agent, session: p.session, task: p.task, what: what(p.kind), state: .waiting,
                                   placeID: p.placeID, place: p.placeName, path: p.path, to: p.destination, note: p.note, added: n.added, removed: n.removed,
                                   files: max(1, p.plan?.writes.count ?? p.handing.filter { $0.kind == .file }.count)))
        }
        for c in s.snapshots {
            out.append(ReviewEntry(id: .change(c.id), time: c.time, agent: c.agent, session: c.session, task: c.task, what: what(c.kind), state: c.undone ? .undone : .saved,
                                   placeID: c.placeID, place: c.placeName, path: c.path, to: c.batch.flatMap { c.kind == .copy || c.kind == .move ? "\($0.placeName)/\($0.to)" : nil },
                                   note: c.note ?? "", added: c.added ?? 0, removed: c.removed ?? 0, files: max(1, c.batch?.items.count ?? 1)))
        }
        let ids = Dictionary(s.places.map { ($0.name, $0.id) }, uniquingKeysWith: { a, _ in a })
        /// What was asked for, so that a no can say what it was about.
        var asked: [String: String] = [:]
        for e in s.log.entries {
            var x = ReviewEntry(id: .line(e.seq), time: e.time, agent: e.agent, session: e.session, task: e.task, what: .other, state: .note,
                                placeID: ids[e.place], place: e.place, path: s.log.path(e.seq) ?? "", code: nil)
            let about = "\(e.session?.uuidString ?? "") \(e.place)/\(x.path)"
            if e.result == "ASKED" { asked[about] = e.action }
            switch e.agent == "You" && e.action == "decline" ? asked[about] ?? "" : e.action {
            case "inspect", "fetch": x.what = .read
            case "find", "search", "diff": x.what = .searched
            case "patch": x.what = .edited
            case "copy": x.what = .copied
            case "move": x.what = .moved
            case "mkdir": x.what = .folder
            case "delete": x.what = .deleted
            case "upload": x.what = .uploaded
            case "change rules", "add place", "remove place", "pause", "resume": (x.what, x.note) = (.rules, e.action)
            default: x.note = e.action
            }
            if e.agent == "You" {
                // Approving and undoing already show on the change itself.
                if e.action == "approve" || e.action == "undo" { if e.result == "OK" { continue }; (x.state, x.code) = (.stopped, e.result) }
                else if e.action == "decline" {
                    x.state = .declined
                    x.agent = s.tasks?.last { $0.id == e.task }?.agent ?? e.agent
                    x.note = "You said no"
                }
            } else if e.result == "ASKED" { continue }
            else if e.result != "OK" { (x.state, x.code) = (.stopped, e.result) }
            else if x.what == .read || x.what == .searched { x.state = .looked }
            else if e.action != "connect" { continue }   // The change itself is listed.
            out.append(x)
        }
        return out.sorted { a, b in (a.state == .waiting) != (b.state == .waiting) ? a.state == .waiting : a.time > b.time }
    }

    struct Filter: Hashable, Sendable {
        var show = Show.changes
        var query = ""
        var agents: Set<String> = []
        var places: Set<String> = []
        var whats: Set<ReviewEntry.What> = []
        var day: Date?
        var task: UUID?
        /// Everything one chat did, whatever the task.
        var session: UUID?
        /// Only this file, or what is under this folder.
        var place: UUID?
        var path: String?
        /// Changes whose text has the words in it, found by the gate.
        var textHits: Set<UUID> = []

        var isOn: Bool { !(query.isEmpty && agents.isEmpty && places.isEmpty && whats.isEmpty && day == nil && task == nil && session == nil && path == nil && place == nil) }
        mutating func clear() { let s = show; self = Filter(); show = s }
    }
    /// The words to look for, and `in:`, `agent:`, `kind:`, `is:`, `ext:` and `task:` for the exact ones.
    static func words(_ q: String) -> (plain: [String], keys: [(String, String)]) {
        var plain: [String] = [], keys: [(String, String)] = [], word = "", quoted = false
        func end() {
            defer { word = "" }
            guard !word.isEmpty else { return }
            if let i = word.firstIndex(of: ":"), ["in", "agent", "kind", "is", "ext", "task"].contains(word[..<i].lowercased()) {
                let v = String(word[word.index(after: i)...]).lowercased()
                if !v.isEmpty { keys.append((word[..<i].lowercased(), v)) }
            } else { plain.append(word.lowercased()) }
        }
        for c in q { if c == "\"" { quoted.toggle() } else if c == " ", !quoted { end() } else { word.append(c) } }
        end()
        return (plain, keys)
    }

    static func matches(_ e: ReviewEntry, _ f: Filter, titles: [UUID: String], calendar: Calendar = .current, but: String = "") -> Bool {
        if but != "show" {
            switch f.show {
            case .waiting: if e.state != .waiting { return false }
            case .changes: if !e.isChange { return false }
            case .stopped: if e.state != .stopped { return false }
            case .all: break
            }
        }
        if but != "agent", !f.agents.isEmpty, !f.agents.contains(e.agent) { return false }
        if but != "place", !f.places.isEmpty, !f.places.contains(e.place) { return false }
        if but != "what", !f.whats.isEmpty, !f.whats.contains(e.what) { return false }
        if but != "day", let d = f.day, !calendar.isDate(e.time, inSameDayAs: d) { return false }
        if let t = f.task, e.task != t { return false }
        if let s = f.session, e.session != s { return false }
        if let p = f.place, e.placeID != p { return false }
        if let p = f.path, !p.isEmpty, e.path != p, !e.path.hasPrefix(p + "/"), e.to.map({ !$0.hasSuffix(p) }) ?? true { return false }
        guard !f.query.isEmpty else { return true }
        let (plain, keys) = words(f.query), title = e.task.flatMap { titles[$0] } ?? ""
        for (k, v) in keys {
            let hay = switch k {
            case "in": "\(e.place)/\(e.path)"
            case "agent": e.agent
            case "kind": e.what.title
            case "is": e.state.title
            case "ext": (e.path as NSString).pathExtension
            default: title
            }
            if !hay.lowercased().contains(v) { return false }
        }
        guard !plain.isEmpty else { return true }
        if case .change(let id) = e.id, f.textHits.contains(id) { return true }
        let hay = "\(e.place)/\(e.path) \(e.to ?? "") \(e.agent) \(title) \(e.note) \(e.what.title)".lowercased()
        return plain.allSatisfy(hay.contains)
    }

    struct Group: Identifiable, Hashable, Sendable {
        var id: String
        var title: String
        var agent: String
        var task: UUID?
        var entries: [ReviewEntry]
        var waiting: Int { entries.reduce(0) { $0 + ($1.state == .waiting ? 1 : 0) } }
        var files: Int { entries.reduce(0) { $0 + ($1.isChange ? $1.files : 0) } }
        var added: Int { entries.reduce(0) { $0 + $1.added } }
        var removed: Int { entries.reduce(0) { $0 + $1.removed } }
        var time: Date { entries[0].time }
        var places: [String] { entries.reduce(into: []) { if !$1.place.isEmpty, !$0.contains($1.place) { $0.append($1.place) } } }
    }
    /// Groups that hold something waiting come first, then the newest.
    static func groups(_ list: [ReviewEntry], by g: Grouping, titles: [UUID: String], calendar: Calendar = .current) -> [Group] {
        var order: [String] = [], all: [String: Group] = [:]
        for e in list {
            let key: String, title: String
            switch g {
            case .task: (key, title) = (e.task?.uuidString ?? "\(e.agent)\(calendar.startOfDay(for: e.time))", e.task.flatMap { titles[$0] } ?? "")
            case .day: let d = calendar.startOfDay(for: e.time); (key, title) = ("\(d.timeIntervalSince1970)", "")
            case .agent: (key, title) = (e.agent, e.agent)
            case .place: (key, title) = (e.place, e.place.isEmpty ? "No place" : e.place)
            case .none: (key, title) = ("all", "")
            }
            if all[key] == nil { order.append(key); all[key] = Group(id: key, title: title, agent: e.agent, task: g == .task ? e.task : nil, entries: []) }
            all[key]!.entries.append(e)
        }
        let out = order.map { k in
            var x = all[k]!
            // An agent that gave no reason still gets a title that says something.
            if g == .task, x.title.isEmpty { x.title = x.places.isEmpty ? "Without a task name" : "Work in " + x.places.prefix(2).joined(separator: " and ") }
            return x
        }
        return out.filter { $0.waiting > 0 } + out.filter { $0.waiting == 0 }
    }

    struct Day: Hashable, Sendable, Identifiable { var day: Date; var saved = 0; var waiting = 0; var stopped = 0; var id: Date { day }; var total: Int { saved + waiting + stopped } }
    /// How much happened on each of the last days, oldest first.
    static func days(_ list: [ReviewEntry], _ n: Int = 14, now: Date = Date(), calendar: Calendar = .current) -> [Day] {
        let today = calendar.startOfDay(for: now)
        var out = (0..<n).map { Day(day: calendar.date(byAdding: .day, value: $0 - n + 1, to: today)!) }
        let first = out[0].day
        for e in list where e.time >= first {
            guard let i = calendar.dateComponents([.day], from: first, to: calendar.startOfDay(for: e.time)).day, out.indices.contains(i) else { continue }
            switch e.state { case .waiting: out[i].waiting += e.files; case .stopped: out[i].stopped += 1; default: out[i].saved += e.isChange ? e.files : 1 }
        }
        return out
    }
}

// MARK: - Parts of an edit

extension Proposal {
    /// Runs of changed lines, numbered from 0, for an edit whose parts can be taken or left. Empty when they cannot.
    var parts: [Int?] {
        guard let p = split else { return [] }
        return p.numbers
    }
    var total: Int { (parts.compactMap { $0 }.max() ?? -1) + 1 }

    /// The raw change and the one on screen must have the same shape, or a number would mean two different things.
    private var split: (raw: [DiffLine], numbers: [Int?])? {
        guard kind == .edit, format == .text, let before, let after,
              let a = String(data: before, encoding: .utf8), let b = String(data: after, encoding: .utf8) else { return nil }
        let raw = Diff.make(a, b, context: .max / 4), shown = Diff.numbers(diff)
        let shape = { (l: [DiffLine]) in l.filter { $0.kind == .added || $0.kind == .removed }.map(\.kind) }
        guard shape(raw) == shape(diff), Set(Diff.numbers(raw).compactMap { $0 }).count == Set(shown.compactMap { $0 }).count else { return nil }
        return (raw, shown)
    }
    /// The same edit without some of its parts.
    func leaving(out: Set<Int>) throws -> Proposal {
        guard let (raw, _) = split, !out.isEmpty else { throw GateError(.badArguments, "This change cannot be split.") }
        let numbers = Diff.numbers(raw)
        guard out.isSubset(of: Set(numbers.compactMap { $0 })), out.count < Set(numbers.compactMap { $0 }).count else {
            throw GateError(.badArguments, "Leave at least one part in, or decline the change.")
        }
        let text = zip(raw, numbers).compactMap { l, n -> String? in
            switch l.kind {
            case .same: return l.text
            case .added: return out.contains(n!) ? nil : l.text
            case .removed: return out.contains(n!) ? l.text : nil
            case .gap: return nil
            }
        }.joined(separator: "\n")
        // A value is hidden because of the words around it. Half an edit must not bring one out that the whole did not.
        func hidden(_ s: String) -> Int { var m = Masker(); return m.mask(s, file: "f").count }
        let was = String(decoding: before!, as: UTF8.self), full = String(decoding: after!, as: UTF8.self)
        guard hidden(text) >= min(hidden(was), hidden(full)) else {
            throw GateError(.unknownLabel, "These parts belong together: without the others, a private value would no longer be hidden.")
        }
        let shown = zip(diff, Diff.numbers(diff)).filter { _, n in n.map { !out.contains($0) } ?? true }.map(\.0)
        var p = Proposal(id: id, session: session, agent: agent, placeID: placeID, placeName: placeName, path: path, kind: kind, format: format, diff: shown,
                         note: note, reasons: reasons, created: created, before: before, beforeSHA: beforeSHA, after: Data(text.utf8))
        p.task = task
        return p
    }
}

extension Diff {
    /// Which run of changes each line belongs to. Nil for lines that did not change.
    static func numbers(_ d: [DiffLine]) -> [Int?] {
        var n = -1, inside = false
        return d.map { l in
            guard l.kind == .added || l.kind == .removed else { inside = false; return nil }
            if !inside { n += 1; inside = true }
            return n
        }
    }
}

// MARK: - What the gate knows about a change

extension Gate {
    /// The change as it was, built from the kept copies, with private values hidden. Nil when it is not text.
    func difference(_ id: UUID, context: Int = 2) -> [DiffLine]? {
        guard let s = state.snapshots.first(where: { $0.id == id }), s.kind == .edit || s.kind == .create || s.kind == .delete else { return nil }
        var masker = state.guards[s.session]?.masker ?? Masker()
        func text(_ sha: String?) -> String? {
            guard let sha else { return "" }
            guard let d = try? kept(sha), d.count < 2_000_000 else { return nil }
            let f = FileFormat.detect(d)
            guard f != .binary, f != .sqlite, let t = try? Codec.text(d, f) else { return nil }
            return masker.mask(t, file: s.path).text
        }
        guard let a = text(s.before?.sha), let b = text(s.kind == .delete ? nil : s.afterSHA) else { return nil }
        return Diff.make(a, b, context: context)
    }
    /// Changes whose text, before or after, has all these words in it.
    func changes(containing words: [String]) -> Set<UUID> {
        guard !words.isEmpty else { return [] }
        var seen: [String: Bool] = [:]
        func has(_ sha: String) -> Bool {
            if let k = seen[sha] { return k }
            let d = (try? kept(sha)) ?? Data()
            let ok = d.count < 500_000 && FileFormat.detect(d) == .text && { let t = String(decoding: d, as: UTF8.self).lowercased(); return words.allSatisfy(t.contains) }()
            seen[sha] = ok
            return ok
        }
        return Set(state.snapshots.filter { $0.kept.contains(where: has) }.map(\.id))
    }
    /// Takes back several changes, newest first. Those that cannot be undone are left, and named.
    func undo(_ ids: Set<UUID>) -> (done: Int, problems: [String]) {
        var done = 0, problems: [String] = []
        for s in state.snapshots.reversed() where ids.contains(s.id) && !s.undone {
            do { _ = try undo(s.id); done += 1 } catch { problems.append((error as? GateError)?.message ?? error.localizedDescription) }
        }
        return (done, problems)
    }
    /// Everything agents changed at this moment or later, in every place.
    func changes(since t: Date) -> Set<UUID> { Set(state.snapshots.filter { $0.time >= t && !$0.undone && $0.agent != "You" }.map(\.id)) }
    func decline(_ ids: [UUID]) throws { for id in ids { try decline(id) } }
}
