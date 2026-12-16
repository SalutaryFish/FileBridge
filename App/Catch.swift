import Foundation
#if targetEnvironment(simulator)
/// Writes the failing call stack, with names, before the app goes down.
let catcher: Void = NSSetUncaughtExceptionHandler { e in
    let t = "\(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.joined(separator: "\n")
    try? t.write(toFile: "/tmp/fb/caught.txt", atomically: true, encoding: .utf8)
}
#else
let catcher: Void = ()
#endif
