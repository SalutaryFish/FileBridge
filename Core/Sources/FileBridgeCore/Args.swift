import Foundation

/// Reads a tool's arguments. Models get types slightly wrong, so "20" is taken as 20, but a value
/// that makes no sense is refused with a message that says what would.
struct Args {
    let v: JSONValue
    init(_ v: JSONValue) { self.v = v }

    private func bad(_ m: String) -> GateError { GateError(.badArguments, m) }

    func text(_ k: String) -> String? { v[k]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } }

    func flag(_ k: String) throws -> Bool {
        guard let x = v[k], x != .null else { return false }
        if let b = x.boolValue { return b }
        switch x.stringValue?.lowercased() { case "true": return true; case "false": return false; default: throw bad("`\(k)` must be true or false.") }
    }

    func int(_ k: String, _ range: ClosedRange<Int>) throws -> Int? {
        guard let x = v[k], x != .null else { return nil }
        guard let n = x.intValue ?? x.stringValue.flatMap({ Int($0) }) else { throw bad("`\(k)` must be a whole number.") }
        guard range.contains(n) else { throw bad("`\(k)` must be from \(range.lowerBound) to \(range.upperBound).") }
        return n
    }

    func choice(_ k: String, _ all: [String]) throws -> String {
        guard let s = text(k) else { return all[0] }
        guard all.contains(s) else { throw bad("`\(k)` must be one of: \(all.joined(separator: ", ")).") }
        return s
    }

    /// One pattern, or a list of them.
    func patterns(_ k: String) throws -> [String] {
        guard let x = v[k], x != .null else { return [] }
        let all = x.arrayValue?.compactMap(\.stringValue) ?? [x.stringValue].compactMap { $0 }
        guard !all.isEmpty, all.count <= 20 else { throw bad("`\(k)` must be a pattern, or a list of up to 20.") }
        // Many `**` in one pattern take forever to rule out.
        guard all.allSatisfy({ !$0.isEmpty && $0.count <= 300 && $0.components(separatedBy: "**").count <= 4 }) else {
            throw bad("`\(k)` has a pattern that is empty, too long, or uses ** more than 3 times.")
        }
        return all
    }

    /// Bytes: 2048, "10KB", "5 MB", "1G".
    func size(_ k: String) throws -> Int? {
        guard let x = v[k], x != .null else { return nil }
        if let n = x.intValue, n >= 0 { return n }
        var s = (x.stringValue ?? "").uppercased().filter { $0 != " " }
        if s.hasSuffix("B") { s.removeLast() }
        let units: [String: Double] = ["K": 1_000, "M": 1_000_000, "G": 1_000_000_000]
        let unit = units[String(s.suffix(1))] ?? 1
        if unit > 1 { s.removeLast() }
        guard let n = Double(s), n >= 0, n < 1e9 else { throw bad("`\(k)` must be a size like 2048, 10KB or 5MB.") }
        return Int(n * unit)
    }

    /// A day ("2026-12-01") or how long ago ("12h", "7d", "2w").
    func date(_ k: String, now: Date = Date()) throws -> Date? {
        guard let s = text(k) else { return nil }
        let units: [String: Double] = ["h": 3_600, "d": 86_400, "w": 604_800]
        if let u = units[String(s.suffix(1))], let n = Double(s.dropLast()), n >= 0, n < 1e6 {
            return now.addingTimeInterval(-n * u)
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: s) else { throw bad("`\(k)` must be a day like 2026-12-01, or how long ago, like 12h, 7d or 2w.") }
        return d
    }

    /// `*.txt` looks at the name, `drafts/*.txt` at the whole path, and a plain word at any part of the name.
    static func matches(_ pattern: String, _ path: String) -> Bool {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        if pattern.contains("/") { return Glob.matches(pattern, path, ignoringCase: true) }
        if !pattern.contains("*"), !pattern.contains("?") { return name.localizedCaseInsensitiveContains(pattern) }
        return Glob.matches(pattern, name, ignoringCase: true)
    }

    /// A new name must show on the approval card as what it is: no line breaks, and nothing that
    /// makes text run backwards.
    static func checkName(_ path: String) throws {
        let turns: Set<UInt32> = [0x200E, 0x200F, 0x061C, 0x2028, 0x2029]
        let bad = path.unicodeScalars.contains { u in
            u.value < 32 || (127...159).contains(u.value) || (0x202A...0x202E).contains(u.value) || (0x2066...0x2069).contains(u.value) || turns.contains(u.value)
        }
        if bad { throw GateError(.badArguments, "That name contains hidden characters, so it cannot be used.") }
    }
}

/// Finds text line by line. Gives up at a deadline, because a pattern can be written to never end.
struct LineFinder {
    let regex: NSRegularExpression
    let deadline: Date
    private(set) var late = false

    init(_ pattern: String, regex isRegex: Bool, word: Bool, caseSensitive: Bool, seconds: Double) throws {
        guard pattern.count <= 1_000 else { throw GateError(.badArguments, "`pattern` is too long.") }
        var p = isRegex ? pattern : NSRegularExpression.escapedPattern(for: pattern)
        if word { p = "\\b(?:\(p))\\b" }
        do { regex = try NSRegularExpression(pattern: p, options: caseSensitive ? [] : [.caseInsensitive]) }
        catch { throw GateError(.badArguments, "`pattern` is not a valid regular expression.") }
        deadline = Date().addingTimeInterval(seconds)
    }

    /// Where on the line the first match is, or nil.
    mutating func first(_ line: String) -> Range<String.Index>? {
        if late { return nil }
        if Date() > deadline { late = true; return nil }
        var hit: NSRange?, over = false
        let end = deadline
        regex.enumerateMatches(in: line, options: [.reportProgress], range: NSRange(line.startIndex..., in: line)) { m, _, stop in
            if let m { hit = m.range; stop.pointee = true } else if Date() > end { over = true; stop.pointee = true }
        }
        if over { late = true; return nil }
        return hit.flatMap { Range($0, in: line) }
    }
}

extension Gate {
    /// `find`: files and folders by name, kind, size and date.
    func find(_ files: SafeFiles, _ place: Place, _ path: String, _ args: JSONValue, _ session: UUID) throws -> String {
        let a = Args(args)
        guard try files.isFolder(path) else { throw GateError(.badArguments, "\(path) is a file. Give `find` a folder.") }
        let names = try a.patterns("name"), kind = try a.choice("kind", ["any", "file", "folder"])
        let least = try a.size("min_size"), most = try a.size("max_size")
        let newer = try a.date("newer_than"), older = try a.date("older_than")
        let sort = try a.choice("sort", ["name", "newest", "oldest", "largest", "smallest"])
        let limit = try a.int("limit", 1...1000) ?? 200, offset = try a.int("offset", 0...1_000_000) ?? 0

        let found = try files.list(path, depth: try a.int("depth", 1...64) ?? 64, limit: 50_000, skip: hidden(files, place))
        var hits = found.entries.filter { e in
            guard e.kind == .folder || (e.kind == .file && place.isAllowed(e.path)) else { return false }
            if kind == "file", e.kind != .file { return false }
            if kind == "folder", e.kind != .folder { return false }
            // Folders have no size of their own.
            if least != nil || most != nil { guard e.kind == .file, e.size >= least ?? 0, e.size <= most ?? .max else { return false } }
            if let newer, e.modified < newer { return false }
            if let older, e.modified >= older { return false }
            return names.isEmpty || names.contains { Args.matches($0, e.path) }
        }
        switch sort {
        case "newest": hits.sort { $0.modified > $1.modified }
        case "oldest": hits.sort { $0.modified < $1.modified }
        case "largest": hits.sort { $0.size > $1.size }
        case "smallest": hits.sort { $0.size < $1.size }
        default: hits.sort { $0.path < $1.path }
        }
        let cut = found.more ? "\n(This folder holds too much to look through at once. Search a subfolder for the rest.)" : ""
        guard !hits.isEmpty else { return "Nothing matches." + cut }
        let page = hits.dropFirst(offset).prefix(limit)
        guard !page.isEmpty else { return "(there are \(hits.count) matches, so there is nothing from offset \(offset) on)" + cut }
        let total = hits.reduce(0) { $0 + $1.size }
        var out = page.map(Self.line).joined(separator: "\n")
        let end = offset + page.count
        out += "\n(\(offset + 1) to \(end) of \(hits.count), \(total) bytes in all\(end < hits.count ? "; pass offset \(end) for more" : ""))"
        return Injection.wrap(out + cut, path: path.isEmpty ? place.name : path, suspicious: note(session, place, path, out))
    }

    static func line(_ e: FileEntry) -> String {
        e.kind == .folder ? e.path + "/" : "\(e.path)  \(e.size) bytes  \(stamp.string(from: e.modified))"
    }

    /// `search`: lines of text in one file or everything under a folder. It looks through text with
    /// private values already hidden, so a pattern cannot be used to guess them.
    func search(_ files: SafeFiles, _ place: Place, _ path: String, _ args: JSONValue, _ session: UUID, seconds: Double = 10) throws -> String {
        let a = Args(args)
        guard let pattern = a.text("pattern") else { throw GateError(.badArguments, "`pattern` is needed: the text to look for.") }
        let include = try a.patterns("include"), exclude = try a.patterns("exclude")
        let around = try a.int("context", 0...20) ?? 0, listing = try a.choice("output", ["lines", "files"]) == "files"
        let limit = try a.int("limit", 1...1000) ?? 100, offset = try a.int("offset", 0...1_000_000) ?? 0
        var finder = try LineFinder(pattern, regex: try a.flag("regex"), word: try a.flag("word"),
                                    caseSensitive: try a.flag("case_sensitive"), seconds: seconds)

        var entries: [FileEntry], more = false
        if try files.isFolder(path) {
            let found = try files.list(path, depth: 64, limit: 50_000, skip: hidden(files, place))
            (entries, more) = (found.entries.filter { $0.kind == .file && place.isAllowed($0.path) }, found.more)
        } else {
            guard place.isAllowed(path) else { throw GateError(.notAllowed, "\(path) is not in the allowed list for \(place.name).") }
            entries = [try files.entry(path)].compactMap { $0 }
        }
        entries = entries.filter { e in
            (include.isEmpty || include.contains { Args.matches($0, e.path) }) && !exclude.contains { Args.matches($0, e.path) }
        }

        var out: [String] = [], seen = 0, shown = 0, size = 0, large = 0, bad = false, full = false
        for e in entries {
            if finder.late || full { break }
            guard e.size <= 20_000_000 else { large += 1; continue }
            // Pictures, databases and the like have no lines. Most files have no match, so look
            // before doing the slow work of hiding private values.
            guard let (raw, _) = try? files.read(e.path), let plain = try? Codec.text(raw, FileFormat.detect(raw)) else { continue }
            guard Diff.lines(plain).contains(where: { finder.first($0) != nil }), !finder.late else { continue }
            guard let f = try? readText(files, e.path, session) else { continue }
            let lines = Diff.lines(f.masked)
            var hits: [(Int, Range<String.Index>)] = []
            for (n, l) in lines.enumerated() { if let r = finder.first(l) { hits.append((n, r)) } }
            guard !hits.isEmpty else { continue }
            if note(session, place, e.path, f.text) { bad = true }

            if listing {
                seen += 1
                if seen <= offset { continue }
                out.append("\(e.path): \(hits.count) \(hits.count == 1 ? "line" : "lines")")
                shown += 1
                full = shown >= limit
                continue
            }
            let marks = Dictionary(uniqueKeysWithValues: hits.map { ($0.0, $0.1) })
            var last = -1
            for (n, _) in hits {
                seen += 1
                if seen <= offset { continue }
                let from = max(last + 1, n - around)
                if around > 0, !out.isEmpty, from > last + 1 || last < 0 { out.append("--") }
                for i in from..<max(from, min(lines.count, n + around + 1)) {
                    let s = "\(e.path)\(marks[i] == nil ? "-" : ":")\(i + 1)\(marks[i] == nil ? "-" : ":") \(Self.clip(lines[i], marks[i]))"
                    out.append(s)
                    size += s.count
                }
                last = max(last, min(lines.count, n + around + 1) - 1)
                shown += 1
                if shown >= limit || size > maxText { full = true; break }
            }
        }
        var notes: [String] = []
        if full { notes.append("Pass offset \(offset + shown) for more.") }
        if finder.late { notes.append("Stopped after \(Int(seconds)) seconds, so there may be more. Narrow it with `include`, a subfolder or a simpler pattern.") }
        if large > 0 { notes.append("\(large) files over 20 MB were skipped.") }
        if more { notes.append("This folder holds too much to look through at once. Search a subfolder for the rest.") }
        let end = notes.isEmpty ? "" : "\n(\(notes.joined(separator: " ")))"
        if out.isEmpty { return (offset > 0 && seen > 0 ? "There are only \(seen) matches." : "Nothing matches \"\(pattern)\".") + end }
        return Injection.wrap(out.joined(separator: "\n") + end, path: "search results", suspicious: bad)
    }

    /// Long lines are cut around the match, not at the start.
    private static func clip(_ s: String, _ hit: Range<String.Index>?) -> String {
        guard s.count > 300 else { return s }
        guard let hit, let from = s.index(hit.lowerBound, offsetBy: -80, limitedBy: s.startIndex) else { return s.prefix(300) + "…" }
        return (from > s.startIndex ? "…" : "") + s[from...].prefix(300) + "…"
    }
}
