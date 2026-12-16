import Foundation
import System
public struct ArchiveFlags: OptionSet { public let rawValue: UInt64; public init(rawValue: UInt64) { self.rawValue = rawValue }; public static let ignoreOperationNotPermitted = ArchiveFlags(rawValue: 1) }
public class ArchiveByteStream { public static func fileStream(path: FilePath, mode: FilePath.FileMode, options: FilePath.OpenOptions, permissions: FilePermissions) -> ArchiveByteStream? { nil }
 public static func decompressionStream(readingFrom: ArchiveByteStream) -> ArchiveByteStream? { nil }; public func close() throws {} }
public class ArchiveStream { public static func decodeStream(readingFrom: ArchiveByteStream) -> ArchiveStream? { nil }
 public static func extractStream(extractingTo: FilePath, flags: ArchiveFlags = []) -> ArchiveStream? { nil }
 public static func process(readingFrom: ArchiveStream, writingTo: ArchiveStream) throws -> Int { 0 }; public func close() throws {} }
