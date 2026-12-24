// Stand-in for SwiptermKit 0.2.2026120804: only what the app uses, with the same signatures.
import Foundation
public struct LinuxError: Error, Hashable, Sendable { public static let ENOENT = LinuxError(); public static let ETIMEDOUT = LinuxError() }
public struct LinuxNativeKernel: Hashable, @unchecked Sendable { init() {} }
public final class LinuxRuntime: @unchecked Sendable {
  public struct Configuration: Sendable {
    public enum InitMode: Hashable, Sendable { case system, managed }
    public enum Kernel: Hashable, Sendable { case installed; case release(String); case native(LinuxNativeKernel) }
    public init(root: URL, initMode: InitMode = .system, kernel: Kernel = .installed, hostname: String, forwarding: [LinuxPort: Bool] = [:],
                blocksDevicePairing: Bool = false, consoleOutput: (@Sendable (Data) -> Void)? = nil,
                haltHandler: (@Sendable (HaltReason) -> Void)? = nil, clipboard: (any LinuxClipboard)? = nil) {}
  }
  public enum HaltReason: Hashable, Sendable { case reboot, powerOff, exited(LinuxProcess.Termination?) }
  public static var isJITPrepared: Bool { false }
  public static var isJITEnabled: Bool { get { false } set {} }
  public static func prepareJIT() throws {}
  public static func boot(_ configuration: Configuration, prepare: @Sendable (LinuxRuntime) async throws -> Void) async throws -> LinuxRuntime { fatalError() }
  public func shutdown() {}
  public func suspend() {}
  public func resume() {}
  public func waitReady(timeout: TimeInterval) async throws {}
  public func login(user: String, on terminal: LinuxTerminal, workingDirectory: String? = nil, command: String? = nil, environment: [String: String]) async throws -> LinuxProcess { fatalError() }
  public func makeTerminal(size: LinuxTerminal.Size) throws(LinuxError) -> LinuxTerminal { fatalError() }
  public func mount(_ hostDirectory: URL, at guestPath: String, readOnly: Bool) async throws {}
  public var fileSystem: LinuxFileSystem { LinuxFileSystem() }
  public func spawn(_ configuration: LinuxProcess.Configuration) async throws -> LinuxProcess { fatalError() }
  public func registerCommand(named name: String, handler: @escaping @Sendable (HostCommandInvocation) async throws -> Int32) async throws {}
}
public protocol LinuxClipboard: Sendable {}
public struct LinuxPort: Hashable, Codable, Sendable { public enum TransportProtocol: String, Codable, Sendable { case tcp, udp }; public init(_ p: TransportProtocol, _ n: UInt16) {} }
public final class LinuxTerminal: @unchecked Sendable {
  public struct Size: Hashable, Sendable { public var columns: UInt16; public var rows: UInt16; public init(columns: UInt16, rows: UInt16) { self.columns = columns; self.rows = rows } }
  public func read() async -> Data? { nil }
  public func write(_ data: Data) async {}
  public func resize(_ size: Size) {}
  public func close() {}
  public struct Output: AsyncSequence, Sendable {
    public typealias Element = Data
    public struct AsyncIterator: AsyncIteratorProtocol { public mutating func next() async -> Data? { nil } }
    public func makeAsyncIterator() -> AsyncIterator { AsyncIterator() }
  }
  public var output: Output { Output() }
}
public final class LinuxProcess: @unchecked Sendable {
  public enum Termination: Hashable, Sendable { case exited(Int32); case signaled(Int32) }
  public var termination: Termination { get async { .exited(0) } }
  public struct Configuration: Sendable {
    public init(executablePath: String, arguments: [String] = [], environment: [String: String] = [:], workingDirectory: String = "/") {}
  }
}
public final class LinuxPipeWriter: @unchecked Sendable { public func write(_ data: Data) async throws {}; public func close() {} }
public final class LinuxPipeReader: @unchecked Sendable { public func read() async throws -> Data? { nil } }
public struct HostCommandInvocation: Sendable {
  public let arguments: [String]; public let environment: [String: String]; public let workingDirectory: String
  public let standardInput: LinuxPipeReader; public let standardOutput: LinuxPipeWriter; public let standardError: LinuxPipeWriter
}
public struct LinuxRootImage: Sendable {
  public static func archive(at url: URL) -> LinuxRootImage { fatalError() }
  public static func isInstalled(at root: URL) -> Bool { false }
}
public final class LinuxRootImageBuilder: @unchecked Sendable {
  public init(root: URL) throws {}
  public func add(_ image: LinuxRootImage, progress: @escaping @Sendable (Double) -> Void) async throws {}
  public func write(_ contents: Data, to path: String, permissions: UInt32 = 0o644) throws {}
  public func finish() async throws {}
}
public struct LinuxFileSystem: Sendable {
  public func writeFile(_ path: String, contents: Data, permissions: UInt32 = 0o644) async throws {}
  public func removeFile(_ path: String) async throws {}
  public func contents(of path: String) async throws -> Data { Data() }
  public struct Info: Sendable {}
  public func stat(_ path: String) async throws -> Info { Info() }
}
