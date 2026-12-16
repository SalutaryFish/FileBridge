import Foundation

/// Splits a reply into the few block types the chat draws. Works on half-finished text too.
enum Block: Hashable, Sendable {
    case text(String)
    case heading(String)
    case item(marker: String, text: String, level: Int)
    case code(String)

    static func parse(_ s: String) -> [Block] {
        var out: [Block] = [], para: [String] = [], code: [String]?
        func flush() { if !para.isEmpty { out.append(.text(para.joined(separator: "\n"))); para = [] } }
        for line in s.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code!.append(line); continue }
            if t.isEmpty { flush(); continue }
            if let r = t.range(of: "^#{1,6} +", options: .regularExpression) { flush(); out.append(.heading(String(t[r.upperBound...]))); continue }
            if let r = t.range(of: "^(?:[-*•]|\\d{1,3}[.)]) +", options: .regularExpression) {
                flush()
                let m = t[r].trimmingCharacters(in: .whitespaces)
                let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                out.append(.item(marker: m.first!.isNumber ? m : "•", text: String(t[r.upperBound...]), level: min(indent / 2, 3)))
                continue
            }
            para.append(line)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        return out
    }
}
