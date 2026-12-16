public struct FilePath { public init(_ s: String) {}; public enum FileMode { case readOnly }; public struct OpenOptions: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue } } }
public struct FilePermissions { public init(rawValue: UInt16) {} }
