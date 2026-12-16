import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

/// Reads a copy of a database. The copy includes unsaved pages from the write-ahead log, so
/// rows the app wrote a moment ago are there. The original is never opened by SQLite.
enum Database {
    static func describe(main: Data, wal: Data?, table: String?, offset: Int, rows: Int = 20) throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fb-db-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("copy.db")
        try main.write(to: file)
        if let wal, !wal.isEmpty { try wal.write(to: dir.appendingPathComponent("copy.db-wal")) }

        var db: OpaquePointer?
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            throw GateError(.ioFailed, "The database could not be opened.")
        }
        defer { sqlite3_close(db) }

        func query(_ sql: String) throws -> (names: [String], rows: [[String]]) {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else {
                throw GateError(.ioFailed, "The database could not be read: \(String(cString: sqlite3_errmsg(db)))")
            }
            defer { sqlite3_finalize(st) }
            let n = sqlite3_column_count(st)
            let names = (0..<n).map { String(cString: sqlite3_column_name(st, $0)) }
            var out: [[String]] = []
            while sqlite3_step(st) == SQLITE_ROW {
                out.append((0..<n).map { c in
                    switch sqlite3_column_type(st, c) {
                    case SQLITE_NULL: return "NULL"
                    case SQLITE_BLOB: return "[\(sqlite3_column_bytes(st, c)) bytes]"
                    default:
                        let s = sqlite3_column_text(st, c).map { String(cString: $0) } ?? ""
                        return s.count > 400 ? s.prefix(400) + "…" : s
                    }
                })
            }
            return (names, out)
        }
        func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

        let tables = try query("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name").rows.map { $0[0] }
        guard let table else {
            let lines = tables.map { t in
                // Some tables need add-ons only their own app has. Say so and list the rest.
                guard let n = try? query("SELECT count(*) FROM \(quoted(t))").rows.first?.first,
                      let cols = try? query("PRAGMA table_info(\(quoted(t)))").rows.map({ "\($0[1]) \($0[2])" }) else { return "\(t): cannot be read" }
                return "\(t) (\(n) rows): \(cols.joined(separator: ", "))"
            }
            return "Database with \(tables.count) tables. Pass a table name to read its rows.\n" + lines.joined(separator: "\n")
        }
        guard tables.contains(table) else {
            throw GateError(.notFound, "There is no table called \(table). Tables: \(tables.joined(separator: ", "))")
        }
        let total = Int(try query("SELECT count(*) FROM \(quoted(table))").rows[0][0]) ?? 0
        let page = try query("SELECT * FROM \(quoted(table)) LIMIT \(rows) OFFSET \(max(0, offset))")
        let body = page.rows.enumerated().map { i, r in
            "#\(offset + i + 1) " + zip(page.names, r).map { "\($0): \($1)" }.joined(separator: " | ")
        }
        return "\(table), rows \(offset + 1) to \(offset + page.rows.count) of \(total)\n" + body.joined(separator: "\n")
    }
}
