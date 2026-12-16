import Foundation

/// Watches terminal output on its way to the screen.
///
/// Takes out the "open this link" messages Linux sends (ESC ] 7777 ; open ; <url> BEL), which
/// is how sign-in pages reach the in-app browser, and remembers the last web link printed, for
/// the Open link button. Everything else passes through untouched, in order.
struct TerminalFilter {
    static let marker = Array("\u{1b}]7777;open;".utf8)
    private var held: [UInt8] = []
    private var recent = ""
    private(set) var lastLink: String?

    mutating func push(_ input: [UInt8]) -> (pass: [UInt8], open: [String]) {
        var bytes = held + input
        held = []
        var pass: [UInt8] = [], open: [String] = []
        var i = 0
        while i < bytes.count {
            guard bytes[i] == 0x1b else { pass.append(bytes[i]); i += 1; continue }
            let rest = bytes.count - i
            let n = min(rest, Self.marker.count)
            guard bytes[i..<(i + n)].elementsEqual(Self.marker[0..<n]) else { pass.append(bytes[i]); i += 1; continue }
            if rest < Self.marker.count { held = Array(bytes[i...]); break } // could be the start of one
            let body = i + Self.marker.count
            if let end = bytes[body...].firstIndex(where: { $0 == 0x07 || $0 == 0x1b }), bytes[end] == 0x07 || end + 1 < bytes.count {
                let link = String(decoding: bytes[body..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if Self.isWeb(link) { open.append(link); lastLink = link }
                i = end + (bytes[end] == 0x1b && end + 1 < bytes.count && bytes[end + 1] == 0x5c ? 2 : 1)
            } else if rest < 8192 {
                held = Array(bytes[i...]) // the end has not arrived yet
                break
            } else {
                pass.append(contentsOf: bytes[i...]) // not one of ours after all
                i = bytes.count
            }
        }
        bytes = []
        note(pass)
        return (pass, open)
    }

    static func isWeb(_ s: String) -> Bool {
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased() else { return false }
        return (scheme == "https" || scheme == "http") && u.host != nil
    }

    private static let escapes = try! NSRegularExpression(pattern: "\u{1b}(\\[[0-9;?<>=]*[ -/]*[@-~]|\\][^\u{07}\u{1b}]*(\u{07}|\u{1b}\\\\)?|[()][0-9A-Za-z]|.)")
    private static let links = try! NSRegularExpression(pattern: "https?://[A-Za-z0-9._~:/?#\\[\\]@!$&'()*+,;=%-]+")

    private mutating func note(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        var text = recent + String(decoding: bytes, as: UTF8.self)
        text = Self.escapes.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
        let all = Self.links.matches(in: text, range: NSRange(text.startIndex..., in: text))
        if let m = all.last, let r = Range(m.range, in: text) {
            let link = String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:)'\""))
            if Self.isWeb(link) { lastLink = link }
        }
        recent = String(text.suffix(600))
    }
}
