import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct FileStamp: Codable, Hashable, Sendable {
    var mode: UInt16
    var size: Int
    var modified: Date
    var sha: String
}

struct FileEntry: Hashable, Sendable {
    enum Kind: String, Sendable { case file, folder, link }
    var path: String
    var kind: Kind
    var size: Int
    var modified: Date
    /// When it was made. Only Apple's systems say.
    var created: Date? = nil
}

/// Reads and writes under one root folder without ever following a link below it.
/// Every path part is opened from the one before with O_NOFOLLOW, so swapping a folder
/// for a link halfway through cannot send us somewhere else.
struct SafeFiles: Sendable {
    let root: String

    init(root: String) throws {
        // The root itself may sit behind a system link (/var -> /private/var), so resolve it once.
        guard let real = realpath(root, nil) else {
            throw GateError(.notReachable, errno == EACCES || errno == EPERM
                ? "iOS did not allow access to this place."
                : "This place is not on the device any more.")
        }
        defer { free(real) }
        self.root = String(cString: real)
    }

    static func parts(_ path: String) throws -> [String] {
        if path.hasPrefix("/") || path.contains("\0") {
            throw GateError(.pathEscape, "Paths are relative to the place and cannot start with /.")
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init).filter { $0 != "." }
        if parts.contains("..") { throw GateError(.pathEscape, "Paths cannot contain \"..\".") }
        return parts
    }
    static func normal(_ path: String) throws -> String { try parts(path).joined(separator: "/") }

    private func fail(_ what: String) -> GateError {
        switch errno {
        case ENOENT, ENOTDIR: GateError(.notFound, "\(what) does not exist.")
        case ELOOP: GateError(.symlink, "\(what) is a link. Links are never followed.")
        case EACCES, EPERM: GateError(.notReachable, "iOS did not allow access to \(what).")
        default: GateError(.ioFailed, "\(what): \(String(cString: strerror(errno)))")
        }
    }

    private func isLink(_ dir: Int32, _ name: String) -> Bool {
        var st = stat()
        return fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) == 0 && (st.st_mode & S_IFMT) == S_IFLNK
    }

    /// Opens the folder holding the last part. The caller closes it.
    private func openFolder(_ parts: [String]) throws -> Int32 {
        var fd = open(root, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw fail("This place") }
        for p in parts {
            if isLink(fd, p) { close(fd); throw GateError(.symlink, "\(p) is a link. Links are never followed.") }
            let next = openat(fd, p, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if next < 0 { let e = fail(p); close(fd); throw e }
            close(fd)
            fd = next
        }
        return fd
    }

    private static func date(_ st: stat) -> Date {
        #if canImport(Darwin)
        let t = st.st_mtimespec
        #else
        let t = st.st_mtim
        #endif
        return Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_nsec) / 1e9)
    }

    private static func made(_ st: stat) -> Date? {
        #if canImport(Darwin)
        return Date(timeIntervalSince1970: Double(st.st_birthtimespec.tv_sec) + Double(st.st_birthtimespec.tv_nsec) / 1e9)
        #else
        return nil
        #endif
    }

    func isFolder(_ path: String) throws -> Bool {
        let p = try Self.parts(path)
        guard let last = p.last else { return true }
        let dir = try openFolder(p.dropLast())
        defer { close(dir) }
        var st = stat()
        guard fstatat(dir, last, &st, AT_SYMLINK_NOFOLLOW) == 0 else { throw fail(path) }
        if (st.st_mode & S_IFMT) == S_IFLNK { throw GateError(.symlink, "\(path) is a link. Links are never followed.") }
        return (st.st_mode & S_IFMT) == S_IFDIR
    }

    func read(_ path: String, limit: Int = 20_000_000) throws -> (data: Data, stamp: FileStamp) {
        let p = try Self.parts(path)
        guard let last = p.last else { throw GateError(.badArguments, "A file path is needed.") }
        let dir = try openFolder(p.dropLast())
        defer { close(dir) }
        if isLink(dir, last) { throw GateError(.symlink, "\(path) is a link. Links are never followed.") }
        let fd = openat(dir, last, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw fail(path) }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0 else { throw fail(path) }
        guard (st.st_mode & S_IFMT) == S_IFREG else { throw GateError(.notFound, "\(path) is not a file.") }
        guard Int(st.st_size) <= limit else {
            throw GateError(.tooLarge, "\(path) is \(Int(st.st_size) / 1_000_000) MB. The limit is \(limit / 1_000_000) MB.")
        }
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 65_536)
        while true {
            let n = buf.withUnsafeMutableBytes { DarwinOrGlibc.read(fd, $0.baseAddress!, $0.count) }
            if n < 0 { if errno == EINTR { continue }; throw fail(path) }
            if n == 0 { break }
            out.append(contentsOf: buf[0..<n])
            if out.count > limit { throw GateError(.tooLarge, "\(path) is too large.") }
        }
        return (out, FileStamp(mode: UInt16(truncatingIfNeeded: st.st_mode & 0o7777), size: out.count,
                               modified: Self.date(st), sha: Hash.hex(out)))
    }

    /// Replaces or creates a file in one step: write beside it, flush, then rename over it.
    /// `expecting` is the hash the file must still have, or nil when it must not exist yet.
    func write(_ path: String, _ data: Data, expecting: String?, mode: UInt16? = nil, modified: Date? = nil) throws {
        let p = try Self.parts(path)
        guard let last = p.last else { throw GateError(.badArguments, "A file path is needed.") }
        let dir = try openFolder(p.dropLast())
        defer { close(dir) }
        let temp = ".fb-\(UUID().uuidString)"
        let fd = openat(dir, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw fail(path) }
        var done = false
        defer { close(fd); if !done { unlinkat(dir, temp, 0) } }

        var finalMode = mode_t(mode ?? 0o644)
        #if canImport(Darwin)
        var made: timespec?
        #endif
        if expecting != nil {
            let src = openat(dir, last, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
            guard src >= 0 else { throw fail(path) }
            defer { close(src) }
            var st = stat()
            if mode == nil, fstat(src, &st) == 0 { finalMode = st.st_mode & 0o7777 }
            #if canImport(Darwin)
            var old = stat()
            if fstat(src, &old) == 0 { made = old.st_birthtimespec }
            // Keep extended attributes and the file's data-protection class.
            _ = fcopyfile(src, fd, nil, copyfile_flags_t(1 << 2)) // COPYFILE_XATTR
            let cls = fcntl(src, 63) // F_GETPROTECTIONCLASS
            if cls > 0 { _ = fcntl(fd, 64, cls) } // F_SETPROTECTIONCLASS
            #endif
        }
        try data.withUnsafeBytes { raw in
            var at = 0
            while at < raw.count {
                let n = DarwinOrGlibc.write(fd, raw.baseAddress! + at, raw.count - at)
                if n < 0 { if errno == EINTR { continue }; throw fail(path) }
                at += n
            }
        }
        _ = fchmod(fd, finalMode)
        if let modified {
            let s = modified.timeIntervalSince1970
            let t = timespec(tv_sec: Int(s.rounded(.down)), tv_nsec: Int((s - s.rounded(.down)) * 1e9))
            _ = withUnsafePointer(to: (t, t)) { p in
                p.withMemoryRebound(to: timespec.self, capacity: 2) { futimens(fd, $0) }
            }
        }
        #if canImport(Darwin)
        // It is still the same file to a person, so it keeps the day it was created.
        if var made {
            var what = attrlist()
            what.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
            what.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
            _ = fsetattrlist(fd, &what, &made, MemoryLayout<timespec>.size, 0)
        }
        #endif
        guard fsync(fd) == 0 else { throw fail(path) }

        // Last look before the swap: the file must still be what the change was made against.
        let now = try? read(path, limit: .max).stamp.sha
        guard now == expecting else {
            throw GateError(.conflict, expecting == nil ? "\(path) already exists." : "\(path) changed while saving.")
        }
        guard renameat(dir, temp, dir, last) == 0 else { throw fail(path) }
        done = true
        _ = fsync(dir)
        guard try read(path, limit: .max).data == data else { throw GateError(.ioFailed, "\(path) did not read back as written.") }
    }

    func delete(_ path: String, expecting: String) throws {
        let p = try Self.parts(path)
        guard let last = p.last else { throw GateError(.badArguments, "A file path is needed.") }
        guard try read(path, limit: .max).stamp.sha == expecting else { throw GateError(.conflict, "\(path) changed since it was read.") }
        let dir = try openFolder(p.dropLast())
        defer { close(dir) }
        guard unlinkat(dir, last, 0) == 0 else { throw fail(path) }
    }

    /// What is at a path, or nil when nothing is. Links are reported, not followed.
    func entry(_ path: String) throws -> FileEntry? {
        let p = try Self.parts(path)
        guard let last = p.last else { return FileEntry(path: "", kind: .folder, size: 0, modified: Date(timeIntervalSince1970: 0)) }
        let dir: Int32
        do { dir = try openFolder(p.dropLast()) } catch let e as GateError where e.code == .notFound { return nil }
        defer { close(dir) }
        var st = stat()
        guard fstatat(dir, last, &st, AT_SYMLINK_NOFOLLOW) == 0 else { if errno == ENOENT { return nil }; throw fail(path) }
        let rel = p.joined(separator: "/")
        switch st.st_mode & S_IFMT {
        case S_IFDIR: return FileEntry(path: rel, kind: .folder, size: 0, modified: Self.date(st))
        case S_IFREG: return FileEntry(path: rel, kind: .file, size: Int(st.st_size), modified: Self.date(st))
        case S_IFLNK: return FileEntry(path: rel, kind: .link, size: 0, modified: Self.date(st))
        default: throw GateError(.notFound, "\(path) is not a file or a folder.")
        }
    }

    /// The folders above `path` that do not exist yet, outermost first.
    func missingFolders(above path: String) throws -> [String] {
        let p = try Self.parts(path)
        for n in stride(from: p.count - 1, to: 0, by: -1) {
            let at = p[0..<n].joined(separator: "/")
            guard let e = try entry(at) else { continue }
            guard e.kind != .link else { throw GateError(.symlink, "\(at) is a link. Links are never followed.") }
            guard e.kind == .folder else { throw GateError(.notFound, "\(at) is a file, not a folder.") }
            return (n + 1..<max(p.count, n + 1)).map { p[0..<$0].joined(separator: "/") }
        }
        return (1..<max(p.count, 1)).map { p[0..<$0].joined(separator: "/") }
    }

    /// Part of a file, for files too large to hold at once.
    func readPart(_ path: String, offset: Int, count: Int) throws -> Data {
        let p = try Self.parts(path)
        guard let last = p.last else { throw GateError(.badArguments, "A file path is needed.") }
        let dir = try openFolder(p.dropLast())
        defer { close(dir) }
        if isLink(dir, last) { throw GateError(.symlink, "\(path) is a link. Links are never followed.") }
        let fd = openat(dir, last, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw fail(path) }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { throw GateError(.notFound, "\(path) is not a file.") }
        guard lseek(fd, off_t(offset), SEEK_SET) >= 0 else { throw fail(path) }
        var out = Data()
        var buf = [UInt8](repeating: 0, count: 1 << 20)
        while out.count < count {
            let want = min(buf.count, count - out.count)
            let n = buf.withUnsafeMutableBytes { DarwinOrGlibc.read(fd, $0.baseAddress!, want) }
            if n < 0 { if errno == EINTR { continue }; throw fail(path) }
            if n == 0 { break }
            out.append(contentsOf: buf[0..<n])
        }
        return out
    }

    /// Makes one folder. The one above it must exist, and nothing may be there yet.
    func makeFolder(_ path: String) throws {
        let p = try Self.parts(path)
        guard let last = p.last else { throw GateError(.badArguments, "A folder path is needed.") }
        let dir = try openFolder(p.dropLast())
        defer { close(dir) }
        guard mkdirat(dir, last, 0o755) == 0 else {
            if errno == EEXIST { throw GateError(.exists, "\(path) already exists.") }
            throw fail(path)
        }
    }

    /// Removes a folder only if it is empty.
    func removeFolder(_ path: String) throws {
        let p = try Self.parts(path)
        guard let last = p.last else { throw GateError(.badArguments, "A folder path is needed.") }
        let dir = try openFolder(p.dropLast())
        defer { close(dir) }
        guard unlinkat(dir, last, AT_REMOVEDIR) == 0 else {
            if errno == ENOTEMPTY || errno == EEXIST { throw GateError(.conflict, "\(path) is not empty.") }
            throw fail(path)
        }
    }

    /// Moves a file or folder inside this root in one step. With `replacing`, the file at `to` must
    /// still have that hash. Without it, nothing may be there.
    func rename(_ from: String, to: String, replacing: String? = nil) throws {
        let a = try Self.parts(from), b = try Self.parts(to)
        guard let x = a.last, let y = b.last else { throw GateError(.badArguments, "A path is needed.") }
        let da = try openFolder(a.dropLast())
        defer { close(da) }
        let db = try openFolder(b.dropLast())
        defer { close(db) }
        if isLink(da, x) { throw GateError(.symlink, "\(from) is a link. Links are never followed.") }
        if let replacing {
            guard try read(to, limit: 200_000_000).stamp.sha == replacing else { throw GateError(.conflict, "\(to) changed while saving.") }
        } else {
            #if canImport(Darwin)
            // RENAME_EXCL: iOS itself refuses if something appeared there a moment ago.
            if renameatx_np(da, x, db, y, 4) == 0 { return }
            if errno == EEXIST { throw GateError(.exists, "\(to) already exists.") }
            guard errno == ENOTSUP || errno == EINVAL else { throw fail(from) }
            #endif
            guard try entry(to) == nil else { throw GateError(.exists, "\(to) already exists.") }
        }
        guard renameat(da, x, db, y) == 0 else { throw fail(from) }
        _ = fsync(db)
    }

    /// Lists what is under a folder, breadth first, up to `limit` entries. Skips folders `skip` rejects.
    func list(_ path: String, depth: Int = 1, limit: Int = 300, skip: (String) -> Bool = { _ in false })
        throws -> (entries: [FileEntry], more: Bool) {
        let start = try Self.parts(path)
        var queue: [([String], Int)] = [(start, 1)]
        var out: [FileEntry] = []
        while !queue.isEmpty {
            let (at, level) = queue.removeFirst()
            let fd: Int32
            do { fd = try openFolder(at) } catch { if at == start { throw error }; continue }
            guard let d = fdopendir(fd) else { close(fd); if at == start { throw fail(path) }; continue }
            var names: [String] = []
            while let e = readdir(d) {
                let name = withUnsafePointer(to: &e.pointee.d_name) {
                    $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) }
                }
                if name != "." && name != ".." { names.append(name) }
            }
            for name in names.sorted() {
                let rel = (at + [name]).joined(separator: "/")
                if skip(rel) { continue }
                var st = stat()
                guard fstatat(dirfd(d), name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
                let kind: FileEntry.Kind
                switch st.st_mode & S_IFMT {
                case S_IFDIR: kind = .folder
                case S_IFREG: kind = .file
                case S_IFLNK: kind = .link
                default: continue
                }
                if out.count >= limit { closedir(d); return (out, true) }
                out.append(FileEntry(path: rel, kind: kind, size: kind == .file ? Int(st.st_size) : 0, modified: Self.date(st), created: Self.made(st)))
                if kind == .folder, level < depth { queue.append((at + [name], level + 1)) }
            }
            closedir(d)
        }
        return (out, false)
    }
}

/// `read` and `write` are also method names above, so the C functions need a namespace.
private enum DarwinOrGlibc {
    static func read(_ fd: Int32, _ p: UnsafeMutableRawPointer, _ n: Int) -> Int {
        #if canImport(Darwin)
        Darwin.read(fd, p, n)
        #else
        Glibc.read(fd, p, n)
        #endif
    }
    static func write(_ fd: Int32, _ p: UnsafeRawPointer, _ n: Int) -> Int {
        #if canImport(Darwin)
        Darwin.write(fd, p, n)
        #else
        Glibc.write(fd, p, n)
        #endif
    }
}
