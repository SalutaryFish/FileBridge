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
@MainActor open class UIViewController: NSObject { public override init() {}; public init(nibName: String?, bundle: Bundle?) {} }

@MainActor public class UIDevice { public static let current = UIDevice(); public var systemName: String { "" }; public var systemVersion: String { "" } }


// The file viewer
public struct UIEdgeInsets { public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {} }
public struct UIDataDetectorTypes: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue } }
extension UIColor { public static var label: UIColor { UIColor(red: 0, green: 0, blue: 0, alpha: 1) }; public static var clear: UIColor { UIColor(red: 0, green: 0, blue: 0, alpha: 0) } }
@MainActor public class UIFindInteraction: NSObject { public func presentFindNavigator(showingReplace: Bool) {} }
@MainActor open class UIView: NSObject { public var backgroundColor: UIColor?; public override init() {} }
@MainActor open class UIScrollView: UIView { public var contentOffset: CGPoint = .zero; public var alwaysBounceVertical = false }
@MainActor open class UITextView: UIScrollView {
  public var text: String! = ""; public var font: UIFont?; public var textColor: UIColor?
  public var isEditable = true; public var isFindInteractionEnabled = false; public var findInteraction: UIFindInteraction? { nil }
  public var textContainerInset = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0); public var dataDetectorTypes: UIDataDetectorTypes = []
}
