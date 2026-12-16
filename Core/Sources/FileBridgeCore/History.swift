import Foundation

/// One line of the log. Each entry includes the hash of the one before, so changing or
/// removing an old line breaks every line after it.
struct LogEntry: Codable, Identifiable, Hashable, Sendable {
    var seq: Int
    var time: Date
    var session: UUID?
    var agent: String
    var action: String
    var place: String
    /// "OK", "ASKED", or an error code.
    var result: String
    /// Salted hash of the file name. The name itself sits outside the chain so it can be forgotten.
    var detailHash: String
    var previous: String
    var hash: String
    var id: Int { seq }

    func computed() -> String {
        Hash.hex(["\(seq)", "\(Int((time.timeIntervalSince1970 * 1000).rounded()))", session?.uuidString ?? "",
                  agent, action, place, result, detailHash, previous]
            .map { "\($0.utf8.count):\($0)" }.joined())
    }
}

struct AuditLog: Codable, Sendable {
    struct Detail: Codable, Hashable, Sendable { var salt: String; var path: String }
    private(set) var entries: [LogEntry] = []
    private(set) var details: [Int: Detail] = [:]

    @discardableResult
    mutating func add(session: UUID?, agent: String, action: String, place: String, path: String, result: String, now: Date = Date()) -> LogEntry {
        let seq = (entries.last?.seq ?? 0) + 1
        let d = Detail(salt: Hash.base64url(Hash.randomBytes(12)), path: path)
        // Milliseconds only, so the time survives being saved and loaded.
        let t = Date(timeIntervalSince1970: (now.timeIntervalSince1970 * 1000).rounded() / 1000)
        var e = LogEntry(seq: seq, time: t, session: session, agent: agent, action: action, place: place, result: result,
                         detailHash: Hash.hex(d.salt + d.path), previous: entries.last?.hash ?? "start", hash: "")
        e.hash = e.computed()
        entries.append(e)
        details[seq] = d
        return e
    }
    func path(_ seq: Int) -> String? { details[seq]?.path }
    mutating func forget(_ seq: Int) { details[seq] = nil }

    /// Nil when intact, otherwise the first entry that does not add up.
    func firstBroken() -> Int? {
        var prev = "start"
        for e in entries {
            if e.previous != prev || e.hash != e.computed() { return e.seq }
            if let d = details[e.seq], Hash.hex(d.salt + d.path) != e.detailHash { return e.seq }
            prev = e.hash
        }
        return nil
    }
}

/// A copy of a file taken just before an agent changed it.
struct Snapshot: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var time = Date()
    var session: UUID
    var agent: String
    var placeID: UUID
    var placeName: String
    var path: String
    var kind: ChangeKind
    var before: FileStamp?
    var afterSHA: String?
    var undone = false
}

enum ChangeKind: String, Codable, Sendable {
    case edit, create, delete
    var verb: String { switch self { case .edit: "Edit"; case .create: "Create"; case .delete: "Delete" } }
}
