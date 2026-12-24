import Foundation

/// Just enough of the tar format to send a folder to and from Linux: plain files and folders,
/// with long names the way GNU and BusyBox tar write them.
enum Tar {
    struct Item { var path: String; var data: Data?; var mode: UInt16 = 0o644; var modified = Date() }

    static func pack(_ items: [Item]) -> Data {
        var out = Data()
        for i in items {
            let name = i.data == nil ? i.path + "/" : i.path
            if name.utf8.count > 100 {
                let long = Data(name.utf8) + [0]
                out += header("././@LongLink", size: long.count, type: "L", mode: 0, time: 0)
                out += padded(long)
            }
            out += header(name, size: i.data?.count ?? 0, type: i.data == nil ? "5" : "0",
                          mode: i.data == nil ? 0o755 : Int(i.mode & 0o777), time: max(0, Int(i.modified.timeIntervalSince1970)))
            if let d = i.data { out += padded(d) }
        }
        return out + Data(count: 1024)
    }
    private static func padded(_ d: Data) -> Data { d + Data(count: (512 - d.count % 512) % 512) }

    private static func header(_ name: String, size: Int, type: Character, mode: Int, time: Int) -> Data {
        var h = [UInt8](repeating: 0, count: 512)
        func put(_ s: String, _ at: Int, _ max: Int) { for (n, b) in s.utf8.prefix(max).enumerated() { h[at + n] = b } }
        func octal(_ v: Int, _ at: Int, _ digits: Int) {
            let s = String(v, radix: 8)
            put(String(repeating: "0", count: max(0, digits - s.count)) + s, at, digits)
        }
        put(name, 0, 100)
        octal(mode, 100, 7); octal(0, 108, 7); octal(0, 116, 7)
        octal(size, 124, 11); octal(time, 136, 11)
        put("        ", 148, 8)
        put(String(type), 156, 1)
        put("ustar", 257, 5); put("00", 263, 2)
        octal(h.reduce(0) { $0 + Int($1) }, 148, 6)
        h[154] = 0
        return Data(h)
    }

    /// Files and folders in an archive, and how many entries were something else, like links.
    /// Paths are checked by whoever writes them.
    static func unpack(_ data: Data, limit: Int) throws -> (items: [Item], other: Int) {
        let damaged = GateError(.badArguments, "That archive is damaged.")
        let d = [UInt8](data)
        var at = 0, items: [Item] = [], other = 0, long: String?, ended = false
        func text(_ from: Int, _ count: Int) -> String {
            String(decoding: d[from..<from + count].prefix { $0 != 0 }, as: UTF8.self)
        }
        while at + 512 <= d.count {
            if d[at..<at + 512].allSatisfy({ $0 == 0 }) { ended = true; break }
            // The sum of the header catches a cut or shifted archive.
            let sum = Int(text(at + 148, 8).filter { ("0"..."7").contains($0) }, radix: 8)
            let real = d[at..<at + 512].enumerated().reduce(0) { $0 + ((148..<156).contains($1.offset) ? 32 : Int($1.element)) }
            guard sum == real, let size = Int("0" + text(at + 124, 12).filter { ("0"..."7").contains($0) }, radix: 8),
                  size >= 0, size <= d.count, at + 512 + size <= d.count else { throw damaged }
            let body = at + 512, type = Character(UnicodeScalar(d[at + 156]))
            var name = text(at, 100)
            // Only the POSIX kind keeps the start of a long path here.
            if d[at + 257..<at + 263].elementsEqual(Array("ustar\0".utf8)), d[at + 345] != 0 { name = text(at + 345, 155) + "/" + name }
            at = body + (size + 511) / 512 * 512
            switch type {
            case "L": long = text(body, size); continue
            case "x": long = pax(Array(d[body..<body + size])) ?? long; continue
            case "g": continue
            case "0", "\0": items.append(Item(path: long ?? name, data: Data(d[body..<body + size])))
            case "5": items.append(Item(path: long ?? name, data: nil))
            default: other += 1
            }
            long = nil
            guard items.count <= limit else { throw GateError(.tooLarge, "That is more than \(limit) files and folders.") }
        }
        // An archive ends with an empty block. Without one it was cut off, and files are missing.
        guard ended else { throw damaged }
        return (items, other)
    }
    /// The path from a run of "length key=value\n" records.
    private static func pax(_ b: [UInt8]) -> String? {
        var at = 0, path: String?
        while at < b.count, let sp = b[at...].firstIndex(of: 32), let n = Int(String(decoding: b[at..<sp], as: UTF8.self)), n > sp - at + 1, at + n <= b.count {
            let r = String(decoding: b[sp + 1..<at + n - 1], as: UTF8.self)
            if r.hasPrefix("path=") { path = String(r.dropFirst(5)) }
            at += n
        }
        return path
    }
}
