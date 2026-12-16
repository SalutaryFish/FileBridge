import XCTest
@testable import FileBridgeCore

final class TerminalFilterTests: XCTestCase {
    func run(_ chunks: [String]) -> (String, [String], String?) {
        var f = TerminalFilter(), pass: [UInt8] = [], open: [String] = []
        for c in chunks { let r = f.push(Array(c.utf8)); pass += r.pass; open += r.open }
        return (String(decoding: pass, as: UTF8.self), open, f.lastLink)
    }
    func testOpen() {
        let seq = "a\u{1b}]7777;open;https://claude.ai/oauth?x=1&y=2\u{07}b"
        for size in [1, 2, 3, 5, 100] {
            var chunks: [String] = [], s = Substring(seq)
            while !s.isEmpty { chunks.append(String(s.prefix(size))); s = s.dropFirst(size) }
            let (p, o, l) = run(chunks)
            eq(p, "ab", "\(size)"); eq(o, ["https://claude.ai/oauth?x=1&y=2"]); eq(l, "https://claude.ai/oauth?x=1&y=2")
        }
        eq(run(["x\u{1b}]7777;open;https://a.b/c\u{1b}\\y"]).0, "xy")
        eq(run(["\u{1b}]7777;open;javascript:alert(1)\u{07}"]).1, [])
    }
    func testOtherEscapesPass() {
        let colours = "\u{1b}[31mred\u{1b}[0m \u{1b}]0;title\u{07}\u{1b}"
        eq(run([colours]).0, String(colours.dropLast()), "a lone escape at the end waits")
        eq(run([colours, "[1m"]).0, colours + "[1m")
        eq(run(["\u{1b}]7777;ope", "n"]).0, "", "held until the end comes")
    }
    func testLastLink() {
        let codex = "Open \u{1b}[94mhttps://auth.openai.com/codex/device\u{1b}[0m and enter the code.\r\n"
        eq(run([codex]).2, "https://auth.openai.com/codex/device")
        eq(run(["see https://exa", "mple.com/path."]).2, "https://example.com/path")
        none(run(["no links here"]).2)
    }
}
