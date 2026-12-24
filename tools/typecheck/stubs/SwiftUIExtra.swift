import Foundation
import UniformTypeIdentifiers
extension View { public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View { self } }
// The file viewer
public struct AnyView: Prim { public init<V: View>(_ v: V) {} }
extension View { public func onChange<V: Equatable>(of v: V, initial: Bool = false, _ f: @escaping () -> Void) -> some View { self } }
extension View { public func onDisappear(perform a: (() -> Void)? = nil) -> some View { self } }
// The 0.6 screens
@propertyWrapper @dynamicMemberLookup public struct Bindable<V> { public init(wrappedValue: V) { self.wrappedValue = wrappedValue }; public var wrappedValue: V; public var projectedValue: Bindable<V> { self }
 public subscript<S>(dynamicMember k: ReferenceWritableKeyPath<V, S>) -> Binding<S> where V: AnyObject { fatalError() } }
extension Binding { public static func constant(_ v: V) -> Binding<V> { fatalError() }
 public subscript<S>(dynamicMember k: WritableKeyPath<V, S>) -> Binding<S> { fatalError() } }
public struct ButtonRole: Equatable, Sendable { public static let destructive = ButtonRole(), cancel = ButtonRole() }
extension Button { public init(role: ButtonRole?, action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {} }
extension Menu { public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L, primaryAction: @escaping () -> Void) {} }
extension Toggle { public init(isOn: Binding<Bool>, @ViewBuilder label: () -> L) {} }
extension ForEach where D == Range<Int>, I == Int { public init(_ d: Range<Int>, id: KeyPath<Int, Int>, @ViewBuilder content: @escaping (Int) -> C) {} }
public protocol DynamicViewContent: View {}
public struct _Moved: DynamicViewContent, Prim {}
extension ForEach { public func onMove(perform: ((IndexSet, Int) -> Void)?) -> some View { self } }
public struct List<C: View>: Prim { public init(@ViewBuilder content: () -> C) {} }
public protocol ListStyle {}; public struct PlainListStyle: ListStyle {}
extension ListStyle where Self == PlainListStyle { public static var plain: PlainListStyle { .init() } }
public struct EdgeInsets { public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {} }
public enum EditMode { case inactive, transient, active }
extension EnvironmentValues { public var editMode: Binding<EditMode>? { get { nil } set {} }; public var defaultMinListRowHeight: CGFloat { get { 0 } set {} } }
public struct GridItem { public enum Size { case fixed(CGFloat), flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity), adaptive(minimum: CGFloat, maximum: CGFloat = .infinity) }; public init(_ s: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {} }
public struct LazyVGrid<C: View>: Prim { public init(columns: [GridItem], alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
extension Group { public init(@ViewBuilder content: () -> Content) { fatalError() } }
public enum ColorScheme { case light, dark }
public struct AccessibilityChildBehavior { public static let contain = Self(), combine = Self(), ignore = Self() }
extension View { public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { self } }
public struct ScrollIndicatorVisibility { public static let hidden = Self(), visible = Self() }
extension Text { public func strikethrough(_ on: Bool = true) -> Text { self } }
extension View {
 public func strikethrough(_ on: Bool = true) -> some View { self }
 public func listStyle<S: ListStyle>(_ s: S) -> some View { self }
 public func listRowBackground<V: View>(_ v: V?) -> some View { self }
 public func listRowInsets(_ e: EdgeInsets?) -> some View { self }
 public func moveDisabled(_ b: Bool) -> some View { self }
 public func scrollDisabled(_ b: Bool) -> some View { self }
 public func scrollIndicators(_ v: ScrollIndicatorVisibility) -> some View { self }
 public func environment<V>(_ k: WritableKeyPath<EnvironmentValues, V>, _ v: V) -> some View { self }
 public func preferredColorScheme(_ c: ColorScheme?) -> some View { self }
 public func labelsHidden() -> some View { self }
 public func onSubmit(_ f: @escaping () -> Void) -> some View { self }
 public func task<I: Equatable>(id: I, priority: TaskPriority = .userInitiated, @_inheritActorContext _ a: @escaping @Sendable () async -> Void) -> some View { self }
}
extension MutableCollection { public mutating func move(fromOffsets: IndexSet, toOffset: Int) {} }
