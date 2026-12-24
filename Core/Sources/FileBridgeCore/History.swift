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

/// What a copy, move, new folder or upload did, kept so that all of it can be undone together.
struct Batch: Codable, Hashable, Sendable {
    struct Item: Codable, Hashable, Sendable {
        var path: String
        /// The file that was there before. Its copy is kept.
        var before: FileStamp?
        var afterSHA: String
    }
    /// Where the result is, which may be another place than the snapshot's own.
    var placeID: UUID
    var placeName: String
    var to: String
    var items: [Item] = []
    /// Moved inside one place, so undoing moves it back with any later edits.
    var renamed = false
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
    /// Folders made along the way, outermost first. Undoing removes them again if they are empty.
    var folders: [String]?
    var batch: Batch?

    /// Where to look for the result now.
    var now: (place: UUID, path: String)? {
        if undone { return kind == .edit || kind == .delete || kind == .move ? (placeID, path) : nil }
        if let batch { return (batch.placeID, batch.to) }
        return kind == .delete ? nil : (placeID, path)
    }
    var kept: [String] { [before?.sha, afterSHA].compactMap { $0 } + (batch?.items.compactMap { $0.before?.sha } ?? []) }
}

enum ChangeKind: String, Codable, Sendable {
    case edit, create, delete, folder, copy, move, upload
    /// Nothing changes in the place. A file is given to Linux as it is, private values included.
    case handOver
    var verb: String {
        switch self {
        case .edit: "Edit"; case .create: "Create"; case .delete: "Delete"; case .folder: "Make folder"
        case .copy: "Copy"; case .move: "Move"; case .upload: "Save"; case .handOver: "Hand over"
        }
    }
}
