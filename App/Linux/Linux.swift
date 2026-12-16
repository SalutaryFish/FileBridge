import AppleArchive
import Foundation
import os
import Observation
import SwiftTerm
import System
import UIKit

/// A link to show in the in-app browser.
struct WebLink: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Linux, running inside File-Bridge, and the one terminal attached to it.
///
/// The emulator can start only once per launch of the app, so this lives as long as the app does.
@MainActor @Observable
final class LinuxMachine {
    enum State: Equatable { case off, unpacking, running, stopped(String) }

    private(set) var state = State.off
    /// Set when Linux asks to open a page, for example to sign in. The Terminal tab shows it.
    var link: WebLink?
    private(set) var lastLink: String?
    /// Set while Linux starts. Still set on the next launch means starting it closed the app.
    private var starting: Bool {
        get { UserDefaults.standard.bool(forKey: "linuxStarting") }
        set { UserDefaults.standard.set(newValue, forKey: "linuxStarting") }
    }
    /// Linux took the app down last time, so it does not start again by itself.
    private(set) var crashed = false
    var log: URL { root.deletingLastPathComponent().appending(path: "linux-log.txt") }
    var wanted: Bool {
        get { UserDefaults.standard.bool(forKey: "linuxAutoStart") }
        set { UserDefaults.standard.set(newValue, forKey: "linuxAutoStart") }
    }

    /// Created once and kept, so the screen and its scrollback survive switching tabs.
    ///
    /// Made on first use, never while the app is still launching: touch handlers made before iOS
    /// has set up its touch system stay broken, and the first tap on the terminal closes the app.
    @ObservationIgnored private(set) lazy var view: TerminalView = {
        let view = TerminalView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        view.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        view.nativeBackgroundColor = UIColor(red: 0.067, green: 0.067, blue: 0.082, alpha: 1)
        view.nativeForegroundColor = UIColor(red: 0.91, green: 0.91, blue: 0.93, alpha: 1)
        view.accessibilityIdentifier = "terminal"
        view.terminalDelegate = keys
        return view
    }()
    @ObservationIgnored private let keys = Keys()
    @ObservationIgnored private var filter = TerminalFilter()
    @ObservationIgnored private var buffer = [UInt8](repeating: 0, count: 65_536)
    @ObservationIgnored let root = URL.applicationSupportDirectory.appending(path: "FileBridge/linux")
    nonisolated(unsafe) private static weak var shared: LinuxMachine?

    init() {
        keys.machine = self
        Self.shared = self
        if starting {
            crashed = true
            starting = false
            wanted = false
        }
    }

    /// Deletes Linux and everything installed in it. It is set up again from the app on next start.
    func reset() throws {
        try? FileManager.default.removeItem(at: root)
        crashed = false
    }

    private func openLog() {
        let fm = FileManager.default
        try? fm.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let size = try? fm.attributesOfItem(atPath: log.path)[.size] as? Int, size > 1_000_000 { try? fm.removeItem(at: log) }
        let d = UIDevice.current
        let header = "\n=== \(Date().formatted(.iso8601)) File-Bridge \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "?"), "
            + "\(d.systemName) \(d.systemVersion), \(ProcessInfo.processInfo.physicalMemory / 1_048_576) MB, "
            + "\(os_proc_available_memory() / 1_048_576) MB free for the app\n"
        if !fm.fileExists(atPath: log.path) { fm.createFile(atPath: log.path, contents: nil) }
        if let h = try? FileHandle(forWritingTo: log) { h.seekToEndOfFile(); h.write(Data(header.utf8)); try? h.close() }
        fb_linux_log_open(log.path)
    }

    // MARK: Starting

    func start(env extra: [String: String]) async {
        guard state == .off else { return }
        crashed = false
        state = .unpacking
        openLog()
        starting = true
        do { try await Self.unpack(into: root) } catch {
            starting = false
            state = .stopped("Linux could not be set up. \(error.localizedDescription)")
            return
        }
        fb_linux_set_callbacks({
            DispatchQueue.main.async { MainActor.assumeIsolated { LinuxMachine.shared?.drain() } }
        }, { code in
            DispatchQueue.main.async { MainActor.assumeIsolated { LinuxMachine.shared?.ended(code) } }
        })

        // The first program never ends: when a shell closes, it starts another, and it waits out Ctrl-C.
        let first = """
            trap ':' INT QUIT TSTP HUP
            while :; do
                if [ -x /bin/bash ]; then /bin/bash -l; else /bin/sh -l; fi
                printf '\\r\\n[The shell closed. Starting a new one.]\\r\\n'
                sleep 1
            done
            """
        var env = ["TERM": "xterm-256color", "COLORTERM": "truecolor", "HOME": "/root", "LANG": "C.UTF-8",
                   "PATH": "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin", "PYTHONMALLOC": "malloc"]
        env.merge(extra) { $1 }
        let argv = Self.cList(["/bin/sh", "-c", first])
        let envp = Self.cList(env.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" })
        let rootPath = root.path
        #if targetEnvironment(simulator)
        let sockets: String? = nil
        #else
        // Kept to one letter: the emulator adds numbers, and the whole path must fit in 103 bytes.
        let sockets: String? = NSTemporaryDirectory() + "s"
        #endif

        // The emulator keeps per-thread state, so it starts on a thread of its own.
        let err: Int32 = await withCheckedContinuation { done in
            Thread.detachNewThread {
                let r = argv.withUnsafeBufferPointer { a in
                    envp.withUnsafeBufferPointer { e in
                        if let sockets {
                            return sockets.withCString { fb_linux_boot(rootPath, $0, a.baseAddress, 3, e.baseAddress) }
                        }
                        return fb_linux_boot(rootPath, nil, a.baseAddress, 3, e.baseAddress)
                    }
                }
                done.resume(returning: r)
            }
        }
        if err < 0 {
            starting = false
            state = .stopped("Linux did not start (error \(-err)).")
            return
        }
        state = .running
        wanted = true
        // Still running after half a minute counts as started.
        Task { try? await Task.sleep(nanoseconds: 30_000_000_000); if self.state == .running { self.starting = false } }
        // The screen may have reported its size before Linux was there to hear it.
        fb_linux_resize(Int32(keys.cols), Int32(keys.rows))
    }

    /// Strings one after another, each ended by a zero, with one more zero after the last.
    /// The emulator checks for that final zero and closes the app when it is missing.
    nonisolated static func cList(_ strings: [String]) -> [CChar] {
        strings.flatMap { $0.utf8CString } + [0]
    }

    /// The Linux system ships packed inside the app. It is unpacked once, on first use.
    nonisolated static func unpack(into root: URL) async throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: root.appending(path: "meta.db").path) { return }
        guard let archive = Bundle.main.url(forResource: "linux", withExtension: "aar") else {
            throw GateError(.notFound, "This build of the app has no Linux system in it.")
        }
        try await Task.detached(priority: .userInitiated) {
            let tmp = root.deletingLastPathComponent().appending(path: "linux-unpacking")
            try? fm.removeItem(at: tmp)
            try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
            guard let file = ArchiveByteStream.fileStream(path: FilePath(archive.path), mode: .readOnly, options: [],
                                                          permissions: FilePermissions(rawValue: 0o644)),
                  let unzip = ArchiveByteStream.decompressionStream(readingFrom: file),
                  let decode = ArchiveStream.decodeStream(readingFrom: unzip),
                  let extract = ArchiveStream.extractStream(extractingTo: FilePath(tmp.path), flags: [.ignoreOperationNotPermitted]) else {
                throw GateError(.ioFailed, "The Linux system in the app could not be opened.")
            }
            defer {
                try? extract.close()
                try? decode.close()
                try? unzip.close()
                try? file.close()
            }
            _ = try ArchiveStream.process(readingFrom: decode, writingTo: extract)
            try? fm.removeItem(at: root)
            try fm.moveItem(at: tmp, to: root)
            var r = root, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try? r.setResourceValues(v)
        }.value
    }

    // MARK: Screen

    private func drain() {
        var fed = 0
        while fed < 512 * 1024 {
            let n = buffer.withUnsafeMutableBytes { fb_linux_read($0.baseAddress, $0.count) }
            if n == 0 { return }
            fed += n
            let r = filter.push(Array(buffer[0..<n]))
            if !r.pass.isEmpty { view.feed(byteArray: r.pass[...]) }
            if let l = r.open.last, let u = URL(string: l) { link = WebLink(url: u) }
            if filter.lastLink != lastLink { lastLink = filter.lastLink }
        }
        // More is waiting. Let the screen draw first.
        DispatchQueue.main.async { MainActor.assumeIsolated { self.drain() } }
    }

    private func ended(_ code: Int32) {
        state = .stopped(code < 0 ? "Linux stopped because of an error. Close File-Bridge and open it again to restart it."
                                  : "Linux stopped. Close File-Bridge and open it again to restart it.")
    }

    /// Types into the terminal, as if on the keyboard.
    func type(_ text: String) {
        let b = Array(text.utf8)
        b.withUnsafeBytes { fb_linux_write($0.baseAddress, $0.count) }
    }

    func openLastLink() {
        if let l = lastLink, let u = URL(string: l) { link = WebLink(url: u) }
    }

    /// Connects SwiftTerm to Linux: keys go in, size changes go along.
    final class Keys: NSObject, TerminalViewDelegate {
        weak var machine: LinuxMachine?
        var cols = 80, rows = 24
        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            data.withUnsafeBytes { fb_linux_write($0.baseAddress, $0.count) }
        }
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            (cols, rows) = (newCols, newRows)
            fb_linux_resize(Int32(newCols), Int32(newRows))
        }
        func setTerminalTitle(source: TerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func scrolled(source: TerminalView, position: Double) {}
        func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {
            guard TerminalFilter.isWeb(link), let u = URL(string: link) else { return }
            MainActor.assumeIsolated { machine?.link = WebLink(url: u) }
        }
        func bell(source: TerminalView) {}
        func clipboardCopy(source: TerminalView, content: Data) {
            UIPasteboard.general.string = String(decoding: content, as: UTF8.self)
        }
        func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
        func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
    }
}
