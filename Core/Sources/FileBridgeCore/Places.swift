import Foundation

/// A folder that is ready to use. Call `close` when finished.
struct OpenRoot: Sendable {
    var path: String
    var close: @Sendable () -> Void = {}
}

protocol PlaceOpening: Sendable {
    func open(_ source: PlaceSource) throws -> OpenRoot
}

struct InstalledApp: Hashable, Identifiable, Sendable {
    var bundleID: String
    var path: String
    var id: String { bundleID }
}

/// Finds other apps' data folders.
///
/// Apps keep their data in sibling folders with random names, and iOS writes the owner's bundle ID
/// in a small property list inside each one. In the Simulator those siblings are readable, so this
/// works as is. On a normal iPhone, iOS refuses the very first step and we report that. Nothing here
/// tries to get around the refusal.
struct DeviceFiles: Sendable {
    var containers: String
    static let metadata = ".com.apple.mobile_container_manager.metadata.plist"

    init(containers: String = URL(fileURLWithPath: NSHomeDirectory()).deletingLastPathComponent().path) {
        self.containers = containers
    }

    func installedApps() throws -> [InstalledApp] {
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: containers) }
        catch { throw GateError(.notReachable, "iOS did not let File-Bridge look at other apps' folders.") }
        return names.compactMap { name in
            let dir = containers + "/" + name
            guard let d = FileManager.default.contents(atPath: dir + "/" + Self.metadata),
                  let p = try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any],
                  let id = p["MCMMetadataIdentifier"] as? String else { return nil }
            return InstalledApp(bundleID: id, path: dir)
        }.sorted { $0.bundleID < $1.bundleID }
    }

    func folder(for bundleID: String) throws -> String {
        guard let app = try installedApps().first(where: { $0.bundleID == bundleID }) else {
            throw GateError(.unknownPlace, "No readable app folder belongs to \(bundleID).")
        }
        return app.path
    }
}

/// Opens places by path or bundle ID. The app adds picked folders on top of this.
struct BasicOpener: PlaceOpening {
    var device = DeviceFiles()
    func open(_ source: PlaceSource) throws -> OpenRoot {
        switch source {
        case .path(let p): return OpenRoot(path: p)
        case .app(let id): return OpenRoot(path: try device.folder(for: id))
        case .folder: throw GateError(.notReachable, "Picked folders can only be opened on the device.")
        }
    }
}
