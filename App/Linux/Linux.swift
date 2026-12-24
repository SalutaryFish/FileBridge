import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking   // URLSession on Linux, for the type-check; part of Foundation on iOS
#endif
import os
import Observation
import SwiftTerm
import SwiptermKernel
import SwiptermKit
import UIKit

/// A link to show in the in-app browser.
struct WebLink: Identifiable, Hashable {
    let url: URL
    var id: String { url.absoluteString }
}

/// Linux, running inside File-Bridge, and the one terminal attached to it.
///
/// A real Linux kernel, built into the app as native code by SwiptermKit, runs Alpine Linux from a
/// disk image in the app's own folder. Nothing outside that image is shared with Linux: no folder
/// of the app is mounted, and the phone's pairing services are blocked. Agents reach File-Bridge
/// only through its MCP server, at the address the network gives the phone (see `bridgeAddress`).
@MainActor @Observable
final class LinuxMachine {
    enum State: Equatable { case off, unpacking, running, stopped(String) }

    private(set) var state = State.off
    /// What setting up is doing now, shown under the spinner.
    private(set) var step = ""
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
    var log: URL { folder.appending(path: "linux-log.txt") }
    var wanted: Bool {
        get { UserDefaults.standard.bool(forKey: "linuxAutoStart") }
        set { UserDefaults.standard.set(newValue, forKey: "linuxAutoStart") }
    }

    /// The phone as Linux sees it: SwiptermKit's network passes this address on to the phone's 127.0.0.1.
    nonisolated static let bridgeAddress = "100.115.92.1"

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
    @ObservationIgnored private var runtime: LinuxRuntime?
    /// Joins the app to Claude Code when a chat runs on it.
    @ObservationIgnored let pipes = ChatPipes()
    @ObservationIgnored private var terminal: LinuxTerminal?
    @ObservationIgnored private let folder = URL.applicationSupportDirectory.appending(path: "FileBridge")
    /// The disk image and its description. Everything installed in Linux lives in here.
    @ObservationIgnored var root: URL { folder.appending(path: "vm") }
    /// Where the emulator File-Bridge used before 0.4 kept its Linux. Removed when the new one is made.
    @ObservationIgnored private var oldRoot: URL { folder.appending(path: "linux") }

    init() {
        keys.machine = self
        Self.shared = self
        if starting {
            crashed = true
            starting = false
            wanted = false
        }
    }

    /// Deletes Linux and everything installed in it. It is set up again on the next start.
    func reset() throws {
        try? FileManager.default.removeItem(at: root)
        crashed = false
    }

    // MARK: Log

    private func note(_ text: String) {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        if let size = try? fm.attributesOfItem(atPath: log.path)[.size] as? Int, size > 1_000_000 { try? fm.removeItem(at: log) }
        if !fm.fileExists(atPath: log.path) { fm.createFile(atPath: log.path, contents: nil) }
        if let h = try? FileHandle(forWritingTo: log) {
            h.seekToEndOfFile()
            h.write(Data(text.utf8))
            try? h.close()
        }
    }
    private func noteStart() {
        let d = UIDevice.current
        note("\n=== \(Date().formatted(.iso8601)) File-Bridge \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "?"), "
            + "\(d.systemName) \(d.systemVersion), \(ProcessInfo.processInfo.physicalMemory / 1_048_576) MB, "
            + "\(os_proc_available_memory() / 1_048_576) MB free for the app\n")
    }

    // MARK: Starting

    func start(env extra: [String: String]) async {
        guard state == .off else { return }
        crashed = false
        state = .unpacking
        step = "Starting Linux"
        noteStart()
        starting = true
        do {
            if !LinuxRootImage.isInstalled(at: root) {
                try await install()
            }
            step = "Starting Linux"
            note("boot: starting the kernel\n")
            let configuration = LinuxRuntime.Configuration(
                root: root,
                initMode: .managed,
                kernel: .native(.swipterm),
                hostname: "file-bridge",
                blocksDevicePairing: true,
                consoleOutput: { data in
                    Task { @MainActor in LinuxMachine.shared?.note(String(decoding: data, as: UTF8.self)) }
                },
                haltHandler: { reason in
                    Task { @MainActor in LinuxMachine.shared?.ended(reason) }
                }
            )
            // SwiptermKit's login passes on only a few variables (TERM, LANG and the like), so the
            // Bridge's address and code go in a file only root can read. The profile reads it, and it
            // is written again at every start, so a new code reaches Linux by itself.
            let bridge = Self.bridgeFile(extra)
            let runtime = try await LinuxRuntime.boot(configuration) { runtime in
                // The helpers are written at every start, so an update of the app updates them too.
                for f in LinuxFiles.all {
                    try await runtime.fileSystem.writeFile(f.path, contents: Data(f.text.utf8), permissions: f.mode)
                }
                if let bridge {
                    try await runtime.fileSystem.writeFile(LinuxFiles.bridgeEnv, contents: Data(bridge.utf8), permissions: 0o600)
                } else {
                    try? await runtime.fileSystem.removeFile(LinuxFiles.bridgeEnv)
                }
                // Pages Linux wants opened, such as a sign-in, come to File-Bridge's browser.
                for name in ["xdg-open", "open"] {
                    try await runtime.registerCommand(named: name) { call in
                        guard let first = call.arguments.first, TerminalFilter.isWeb(first), let url = URL(string: first) else {
                            try await call.standardError.write(Data("usage: \(name) <http or https link>\n".utf8))
                            return 2
                        }
                        await MainActor.run { LinuxMachine.shared?.show(url) }
                        return 0
                    }
                }
                // A chat on Claude Code: the app's messages come out of one command, and the answers go into the other.
                try await runtime.registerCommand(named: "fb-chat-in") { [pipes] call in
                    guard let key = call.arguments.first, let lines = await pipes.input(key) else { return 2 }
                    for await d in lines { try await call.standardOutput.write(d) }
                    return 0
                }
                try await runtime.registerCommand(named: "fb-chat-out") { [pipes] call in
                    guard let key = call.arguments.first else { return 2 }
                    while let d = try? await call.standardInput.read() { await pipes.printed(key, d) }
                    await pipes.ended(key)
                    return 0
                }
            }
            self.runtime = runtime
            note("boot: running\n")
            let terminal = try runtime.makeTerminal(size: .init(columns: UInt16(keys.cols), rows: UInt16(keys.rows)))
            self.terminal = terminal
            read(terminal)
            shell(runtime, terminal, env: extra)
        } catch {
            starting = false
            note("boot: failed: \(error)\n")
            state = .stopped("Linux did not start. \(error.localizedDescription)")
            return
        }
        state = .running
        wanted = true
        // Still running after half a minute counts as started.
        Task { try? await Task.sleep(nanoseconds: 30_000_000_000); if self.state == .running { self.starting = false } }
    }

    /// Makes the disk image: Alpine Linux, checked against a fixed checksum, and File-Bridge's helpers.
    private func install() async throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: oldRoot.path) {
            step = "Removing the old Linux"
            note("setup: removing the Linux of File-Bridge 0.3\n")
            try? fm.removeItem(at: oldRoot)
        }
        step = "Downloading Alpine Linux"
        note("setup: downloading \(Alpine.url.lastPathComponent)\n")
        let archive = try await Alpine.download(to: folder)
        defer { try? fm.removeItem(at: archive) }
        step = "Making the Linux disk"
        note("setup: making the disk\n")
        try? fm.removeItem(at: root)
        let image = try LinuxRootImageBuilder(root: root)
        try await image.add(.archive(at: archive)) { _ in }
        try await image.finish()   // LinuxFiles are written at every start, in start()
        var r = root, v = URLResourceValues()
        v.isExcludedFromBackup = true
        try? r.setResourceValues(v)
        note("setup: done\n")
    }

    /// `FB_MCP_URL` and `FB_MCP_CODE` as shell lines, or nil when the app has no code for Linux.
    nonisolated static func bridgeFile(_ env: [String: String]) -> String? {
        guard let url = env["FB_MCP_URL"], let code = env["FB_MCP_CODE"] else { return nil }
        let quote = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return "export FB_MCP_URL=\(quote(url))\nexport FB_MCP_CODE=\(quote(code))\n"
    }

    /// A login shell on the terminal. When it closes, another starts, so the tab always has one.
    private func shell(_ runtime: LinuxRuntime, _ terminal: LinuxTerminal, env extra: [String: String]) {
        // Only these pass SwiptermKit's login; the Bridge's details come from LinuxFiles.bridgeEnv.
        let environment = ["TERM": "xterm-256color", "COLORTERM": "truecolor", "LANG": "C.UTF-8", "BROWSER": "xdg-open"]
        Task {
            while self.runtime === runtime {
                do {
                    let process = try await runtime.login(user: "root", on: terminal, workingDirectory: "/root", command: nil, environment: environment)
                    _ = await process.termination
                } catch {
                    note("shell: \(error)\n")
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
                guard self.runtime === runtime else { return }
                view.feed(text: "\r\n[The shell closed. Starting a new one.]\r\n")
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    // MARK: Screen

    private func read(_ terminal: LinuxTerminal) {
        Task {
            for await data in terminal.output {
                let r = filter.push(Array(data))
                if !r.pass.isEmpty { view.feed(byteArray: r.pass[...]) }
                if let l = r.open.last, let u = URL(string: l) { show(u) }
                if filter.lastLink != lastLink { lastLink = filter.lastLink }
            }
        }
    }

    private func show(_ url: URL) {
        lastLink = url.absoluteString
        link = WebLink(url: url)
    }

    private func ended(_ reason: LinuxRuntime.HaltReason) {
        note("halt: \(reason)\n")
        runtime = nil
        terminal = nil
        state = .stopped("Linux stopped. Close File-Bridge and open it again to restart it.")
    }

    /// iOS stops apps it no longer shows. Pausing Linux first keeps it from being cut off midway.
    func pause() { runtime?.suspend() }
    func resume() { runtime?.resume() }

    // MARK: For chats on Claude Code

    /// Runs a program beside the terminal, without waiting for it. What comes back waits until it has ended.
    func spawn(_ path: String, _ arguments: [String], _ environment: [String: String]) async throws -> @Sendable () async -> Void {
        guard let runtime else { throw ProviderError(kind: .other, message: "Linux is not running.") }
        do {
            let process = try await runtime.spawn(.init(executablePath: path, arguments: arguments, environment: environment, workingDirectory: "/root"))
            return { _ = await process.termination }
        }
        catch { throw ProviderError(kind: .other, message: "Linux could not start Claude Code. \(error.localizedDescription)") }
    }
    func exists(_ path: String) async -> Bool { await (try? runtime?.fileSystem.stat(path)) != nil }
    func read(_ path: String) async -> Data? { try? await runtime?.fileSystem.contents(of: path) }
    /// Only root in Linux can read it.
    func write(_ path: String, _ data: Data) async throws {
        guard let runtime else { throw ProviderError(kind: .other, message: "Linux is not running.") }
        try await runtime.fileSystem.writeFile(path, contents: data, permissions: 0o600)
    }
    func setText(_ size: Int) { view.font = UIFont.monospacedSystemFont(ofSize: CGFloat(size), weight: .regular) }

    /// Types into the terminal, as if on the keyboard.
    func type(_ text: String) { send(Data(text.utf8)) }

    fileprivate func send(_ data: Data) {
        guard let terminal else { return }
        Task { await terminal.write(data) }
    }

    func openLastLink() {
        if let l = lastLink, let u = URL(string: l) { link = WebLink(url: u) }
    }

    /// For SwiptermKit's callbacks, which arrive off the main thread with no reference of their own.
    nonisolated(unsafe) fileprivate static weak var shared: LinuxMachine?

    /// Connects SwiftTerm to Linux: keys go in, size changes go along.
    final class Keys: NSObject, TerminalViewDelegate {
        weak var machine: LinuxMachine?
        var cols = 80, rows = 24
        func send(source: TerminalView, data: ArraySlice<UInt8>) {
            let bytes = Data(data)
            MainActor.assumeIsolated { machine?.send(bytes) }
        }
        func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
            (cols, rows) = (newCols, newRows)
            MainActor.assumeIsolated { machine?.terminal?.resize(.init(columns: UInt16(newCols), rows: UInt16(newRows))) }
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

/// The Alpine Linux File-Bridge's Linux starts from, downloaded once and checked.
enum Alpine {
    static let url = URL(string: "https://dl-cdn.alpinelinux.org/alpine/v3.21/releases/aarch64/alpine-minirootfs-3.21.3-aarch64.tar.gz")!
    static let sha256 = "ead8a4b37867bd19e7417dd078748e2312c0aea364403d96758d63ea8ff261ea"

    /// Gives up on a stalled download after a while and tries again, up to three times.
    static func download(to folder: URL) async throws -> URL {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        var temp: URL?
        for attempt in 1...3 {
            if let (file, response) = try? await session.download(from: url), (response as? HTTPURLResponse)?.statusCode == 200 {
                temp = file
                break
            }
            if attempt < 3 { try await Task.sleep(nanoseconds: 3_000_000_000) }
        }
        guard let temp else {
            throw GateError(.ioFailed, "Alpine Linux could not be downloaded. Check the internet connection and try again.")
        }
        let data = try Data(contentsOf: temp, options: .mappedIfSafe)
        let sum = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard sum == sha256 else { throw GateError(.ioFailed, "The Alpine Linux download was damaged. Try again.") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: url.lastPathComponent)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: temp, to: file)
        return file
    }
}
