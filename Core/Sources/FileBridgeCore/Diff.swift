import Foundation

struct DiffLine: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case same, added, removed, gap }
    var kind: Kind
    var text: String
    var old: Int?
    var new: Int?
}

enum Diff {
    static func lines(_ s: String) -> [String] { s.isEmpty ? [] : s.components(separatedBy: "\n") }

    /// Line changes with a little context. Long unchanged stretches become one `gap` line.
    static func make(_ a: String, _ b: String, context: Int = 2) -> [DiffLine] {
        let x = lines(a), y = lines(b)
        var removed = Set<Int>(), added = Set<Int>()
        for c in y.difference(from: x) {
            switch c {
            case .remove(let o, _, _): removed.insert(o)
            case .insert(let o, _, _): added.insert(o)
            }
        }
        var all: [DiffLine] = [], i = 0, j = 0
        while i < x.count || j < y.count {
            if i < x.count, removed.contains(i) { all.append(.init(kind: .removed, text: x[i], old: i + 1, new: nil)); i += 1 }
            else if j < y.count, added.contains(j) { all.append(.init(kind: .added, text: y[j], old: nil, new: j + 1)); j += 1 }
            else { all.append(.init(kind: .same, text: x[i], old: i + 1, new: j + 1)); i += 1; j += 1 }
        }
        var keep = [Bool](repeating: false, count: all.count)
        for (k, l) in all.enumerated() where l.kind != .same {
            for n in max(0, k - context)...min(all.count - 1, k + context) { keep[n] = true }
        }
        var out: [DiffLine] = [], skipped = 0
        func flush() { if skipped > 0 { out.append(.init(kind: .gap, text: "\(skipped) unchanged", old: nil, new: nil)); skipped = 0 } }
        for (k, l) in all.enumerated() { if keep[k] { flush(); out.append(l) } else { skipped += 1 } }
        flush()
        return out
    }
    static func counts(_ d: [DiffLine]) -> (added: Int, removed: Int) {
        (d.filter { $0.kind == .added }.count, d.filter { $0.kind == .removed }.count)
    }
    static func plain(_ d: [DiffLine]) -> String {
        d.map { l in
            switch l.kind {
            case .same: "  " + l.text
            case .added: "+ " + l.text
            case .removed: "- " + l.text
            case .gap: "@@ \(l.text)"
            }
        }.joined(separator: "\n")
    }

    /// Words, spaces, line ends and punctuation as separate pieces.
    static func words(_ s: String) -> [String] {
        var out: [String] = [], run = ""
        for c in s {
            if c.isLetter || c.isNumber || c == "_" { run.append(c); continue }
            if !run.isEmpty { out.append(run); run = "" }
            out.append(String(c))
        }
        if !run.isEmpty { out.append(run) }
        return out
    }

    /// Three-way merge. Nil when both sides changed the same spot differently.
    static func merge(base: String, ours: String, theirs: String) -> String? {
        if ours == base || ours == theirs { return theirs }
        if theirs == base { return ours }
        return merge(lines(base), lines(ours), lines(theirs)).map { $0.joined(separator: "\n") }
            ?? merge(words(base), words(ours), words(theirs)).map { $0.joined() }
    }

    private static func merge(_ base: [String], _ a: [String], _ b: [String]) -> [String]? {
        let ma = matches(base, a), mb = matches(base, b)
        var out: [String] = [], i = 0, x = 0, y = 0
        while true {
            // Copy while all three agree.
            while i < base.count, ma[i] == x, mb[i] == y { out.append(base[i]); i += 1; x += 1; y += 1 }
            // Find the next base piece both sides kept.
            var n = i
            while n < base.count, ma[n] == nil || mb[n] == nil { n += 1 }
            let xe = n < base.count ? ma[n]! : a.count
            let ye = n < base.count ? mb[n]! : b.count
            let was = Array(base[i..<n]), ca = Array(a[x..<xe]), cb = Array(b[y..<ye])
            if ca == was { out += cb } else if cb == was || ca == cb { out += ca } else { return nil }
            i = n; x = xe; y = ye
            if i >= base.count { return out }
        }
    }
    private static func matches(_ base: [String], _ other: [String]) -> [Int?] {
        var removed = Set<Int>(), added = Set<Int>()
        for c in other.difference(from: base) {
            switch c {
            case .remove(let o, _, _): removed.insert(o)
            case .insert(let o, _, _): added.insert(o)
            }
        }
        var out = [Int?](repeating: nil, count: base.count), j = 0
        for i in base.indices where !removed.contains(i) {
            while added.contains(j) { j += 1 }
            out[i] = j
            j += 1
        }
        return out
    }
}
