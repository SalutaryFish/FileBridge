@_exported import Foundation
public enum UIUserInterfaceStyle { case unspecified, light, dark }
@MainActor public class UITraitCollection { nonisolated public var userInterfaceStyle: UIUserInterfaceStyle { .dark } }
public class UIColor: @unchecked Sendable {
  public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {}
  public init(dynamicProvider: @escaping (UITraitCollection) -> UIColor) {}
}
public struct UIBackgroundTaskIdentifier: Hashable, Sendable {}
@MainActor open class UIScene: NSObject {}
@MainActor open class UIWindow: NSObject { public var isKeyWindow: Bool { true } ; public override init() {} }
@MainActor open class UIWindowScene: UIScene { public var windows: [UIWindow] { [] } }
@MainActor open class UIApplication: NSObject {
  public static var shared: UIApplication { UIApplication() }
  public var connectedScenes: Set<UIScene> { [] }
  public func beginBackgroundTask(withName: String?, expirationHandler: (@MainActor @Sendable () -> Void)? = nil) -> UIBackgroundTaskIdentifier { .init() }
  public func endBackgroundTask(_ i: UIBackgroundTaskIdentifier) {}
}

@MainActor public class UINotificationFeedbackGenerator { public enum FeedbackType { case success, warning, error }; public init() {}; public func notificationOccurred(_ t: FeedbackType) {} }
extension UIApplication { public var isIdleTimerDisabled: Bool { get { false } set {} } }
public class UIFont { public init() {}; public enum Weight { case regular }; public static func monospacedSystemFont(ofSize: CGFloat, weight: Weight) -> UIFont { UIFont() } }
public class UIPasteboard { public static let general = UIPasteboard(); public var string: String? }
@MainActor open class UIViewController: NSObject {}

@MainActor public class UIDevice { public static let current = UIDevice(); public var systemName: String { "" }; public var systemVersion: String { "" } }

