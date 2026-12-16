// swift-tools-version: 6.0
import PackageDescription

// The app target compiles these same sources directly. This package exists so the
// core can be tested on its own with `swift test`, on a Mac or on Linux.
var targets: [Target] = [
    .testTarget(name: "FileBridgeCoreTests", dependencies: ["FileBridgeCore"]),
]
#if os(Linux)
targets += [
    .systemLibrary(name: "CSQLite"),
    .target(name: "FileBridgeCore", dependencies: ["CSQLite"]),
]
#else
targets += [.target(name: "FileBridgeCore")]
#endif

let package = Package(
    name: "FileBridgeCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "FileBridgeCore", targets: ["FileBridgeCore"])],
    targets: targets,
    swiftLanguageModes: [.v5]
)
