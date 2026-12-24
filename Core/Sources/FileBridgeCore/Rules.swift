import Foundation

enum Glob {
    /// `*` and `?` stay inside one path part. `**` crosses parts, and `**/x` also matches `x` at the top.
    static func matches(_ pattern: String, _ path: String, ignoringCase: Bool = false) -> Bool {
        let p = split(ignoringCase ? pattern.lowercased() : pattern)
        let s = split(ignoringCase ? path.lowercased() : path)
        return walk(p[...], s[...])
    }
    private static func split(_ s: String) -> [[Character]] {
        s.split(separator: "/", omittingEmptySubsequences: true).map(Array.init)
    }
    private static func walk(_ p: ArraySlice<[Character]>, _ s: ArraySlice<[Character]>) -> Bool {
        guard let head = p.first else { return s.isEmpty }
        if head == ["*", "*"] {
            let rest = p.dropFirst()
            if rest.isEmpty { return true }
            var t = s
            while true {
                if walk(rest, t) { return true }
                if t.isEmpty { return false }
                t = t.dropFirst()
            }
        }
        guard let part = s.first, segment(head, part) else { return false }
        return walk(p.dropFirst(), s.dropFirst())
    }
    private static func segment(_ p: [Character], _ s: [Character]) -> Bool {
        var i = 0, j = 0, star = -1, mark = 0
        while j < s.count {
            if i < p.count, p[i] == "*" { star = i; mark = j; i += 1 }
            else if i < p.count, p[i] == "?" || p[i] == s[j] { i += 1; j += 1 }
            else if star >= 0 { i = star + 1; mark += 1; j = mark }
            else { return false }
        }
        while i < p.count, p[i] == "*" { i += 1 }
        return i == p.count
    }
}

enum Permission: String, Codable, Sendable, CaseIterable {
    case off, read, readWrite
    var title: String {
        switch self { case .off: "Off"; case .read: "Read only"; case .readWrite: "Read and write" }
    }
    var level: Int { switch self { case .off: 0; case .read: 1; case .readWrite: 2 } }
}

/// Where a place's files live.
enum PlaceSource: Codable, Hashable, Sendable {
    /// A folder the person picked. Works on every iPhone.
    case folder(bookmark: Data)
    /// Another app's data folder, found by bundle ID. Works only where the device lets us read it.
    case app(bundleID: String)
    /// A full path. Same condition as `app`.
    case path(String)

    var label: String {
        switch self {
        case .folder: "Picked folder"
        case .app(let id): id
        case .path(let p): p
        }
    }
}

/// One thing agents may be allowed to touch, and the rules for it.
struct Place: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var source: PlaceSource
    var permission: Permission = .read
    var requireApproval = true
    var allowDelete = false
    var allowed: [String] = ["**"]
    var denied: [String] = Place.defaultDenied

    static let defaultDenied = [
        "**/.env*", "**/*.pem", "**/*.p12", "**/*.key", "**/Cookies/**", "**/*.binarycookies",
        "**/SystemData/**", "**/.com.apple.*", "**/*-wal", "**/*-shm", "**/*-journal",
    ]

    /// True when this version lets agents do anything the other one did not.
    func isLooser(than old: Place) -> Bool {
        permission.level > old.permission.level
            || (old.requireApproval && !requireApproval)
            || (!old.allowDelete && allowDelete)
            || allowed.contains { !old.allowed.contains($0) }
            || old.denied.contains { !denied.contains($0) }
            || source != old.source
    }
    /// Deny wins, and ignores case so `.ENV` cannot slip past `.env`. Blocking a folder blocks all it holds.
    func isDenied(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !parts.isEmpty else { return false }
        return (1...parts.count).contains { n in
            let p = parts[0..<n].joined(separator: "/")
            return denied.contains { Glob.matches($0, p, ignoringCase: true) }
        }
    }
    func isAllowed(_ path: String) -> Bool { allowed.contains { Glob.matches($0, path) } }

    /// Whether one blocking pattern covers a path, by itself or through a folder above it.
    static func blocks(_ pattern: String, _ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        return !parts.isEmpty && (1...parts.count).contains { Glob.matches(pattern, parts[0..<$0].joined(separator: "/"), ignoringCase: true) }
    }
    /// The pattern that blocks a path, if one does.
    func blocker(_ path: String) -> String? { denied.first { Self.blocks($0, path) } }
    /// A pattern for exactly this path, with the characters that mean something else made harmless.
    static func exactly(_ path: String) -> String { String(path.map { $0 == "*" ? "?" : $0 }) }
}

struct GateError: Error, Codable, Hashable, Sendable {
    enum Code: String, Codable, Sendable, CaseIterable {
        case paused = "BRIDGE_PAUSED"
        case unknownTool = "METHOD_NOT_FOUND"
        case badArguments = "BAD_ARGUMENTS"
        case unknownPlace = "UNKNOWN_TARGET"
        case notReachable = "TARGET_NOT_REACHABLE"
        case pathEscape = "PATH_ESCAPE_BLOCKED"
        case symlink = "SYMLINK_ESCAPE_BLOCKED"
        case excluded = "PATH_EXCLUDED"
        case notAllowed = "PATH_NOT_ALLOWED"
        case readOnly = "READ_ONLY"
        case deleteOff = "DELETE_OFF"
        case planMode = "PLAN_MODE"
        case notFound = "NOT_FOUND"
        case exists = "ALREADY_EXISTS"
        case tooLarge = "TOO_LARGE"
        case editMismatch = "EDIT_MISMATCH"
        case schema = "PLIST_SCHEMA_MISMATCH"
        case databaseReadOnly = "SQLITE_READ_ONLY"
        case binary = "BINARY_READ_ONLY"
        case unknownLabel = "PRIVATE_LABEL_UNKNOWN"
        case conflict = "EDIT_CONFLICT"
        case declined = "DECLINED"
        case expired = "PROPOSAL_EXPIRED"
        case notConfirmed = "NOT_CONFIRMED"
        case ioFailed = "IO_FAILED"
    }
    var code: Code
    var message: String
    init(_ code: Code, _ message: String) { self.code = code; self.message = message }
}
