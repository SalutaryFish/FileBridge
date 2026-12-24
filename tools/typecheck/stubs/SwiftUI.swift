@_exported import Foundation
@_exported import Observation
import UIKit
public typealias CGFloat = Foundation.CGFloat
@MainActor @preconcurrency public protocol View { associatedtype Body: View; @ViewBuilder var body: Self.Body { get } }
extension Never: View { public var body: Never { fatalError() } }
public protocol Prim: View where Body == Never {}
extension Prim { public var body: Never { fatalError() } }
public struct AnyV: Prim {}
public struct EmptyView: Prim { public init() {} }
extension Optional: View where Wrapped: View { public var body: Never { fatalError() } }
public struct TupleView<T>: Prim { }
public struct _Cond<A, B>: Prim {}
extension Group: View where Content: View { public var body: Never { fatalError() } }
public struct Group<Content> { }
@resultBuilder public struct ViewBuilder {
 public static func buildExpression<C: View>(_ c: C) -> C { c }
 public static func buildBlock() -> EmptyView { EmptyView() }
 public static func buildBlock<C: View>(_ c: C) -> C { c }
 public static func buildBlock<each C: View>(_ c: repeat each C) -> TupleView<(repeat each C)> { fatalError() }
 public static func buildIf<C: View>(_ c: C?) -> C? { c }
 public static func buildEither<A: View, B: View>(first: A) -> _Cond<A, B> { fatalError() }
 public static func buildEither<A: View, B: View>(second: B) -> _Cond<A, B> { fatalError() }
}
@MainActor @preconcurrency public protocol Scene {}
public struct WindowGroup<C: View>: Scene { public init(@ViewBuilder content: () -> C) {} }
@resultBuilder public struct SceneBuilder { public static func buildBlock<C: Scene>(_ c: C) -> C { c } }
@MainActor @preconcurrency public protocol App { associatedtype Body: Scene; @SceneBuilder var body: Body { get }; init() }
extension App { public static func main() {} }
// state
@propertyWrapper public struct State<V> { public init(wrappedValue: V) { fatalError() }; public init(initialValue: V) { fatalError() }; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding<V> { fatalError() } }
extension State where V: ExpressibleByNilLiteral { public init() { fatalError() } }
@propertyWrapper @dynamicMemberLookup public struct Binding<V> { public init(get: @escaping @MainActor () -> V, set: @escaping @MainActor (V) -> Void) { }; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: Binding<V> { self } }
@propertyWrapper public struct Environment<V> { public init(_ k: KeyPath<EnvironmentValues, V>) {}; public init(_ t: V.Type) where V: AnyObject, V: Observable {}; public var wrappedValue: V { fatalError() } }
public enum ScenePhase { case background, inactive, active }
@MainActor public struct OpenURLAction { public func callAsFunction(_ u: URL) {} }
public struct EnvironmentValues { public var scenePhase: ScenePhase { .active }; public var isEnabled: Bool { true }; public var openURL: OpenURLAction { fatalError() } }
@propertyWrapper public struct FocusState<V: Hashable> { public struct Binding { }; public init() where V == Bool {}; public var wrappedValue: V { get { fatalError() } nonmutating set {} }; public var projectedValue: FocusState<V>.Binding { fatalError() } }
// styles
public protocol ShapeStyle: Sendable {}
public struct Color: ShapeStyle, View, Hashable { public init(uiColor: UIColor) {}; public static let black = Color(), clear = Color(); init() {}; public func opacity(_ d: Double) -> Color { self }; public var body: Never { fatalError() } }
extension ShapeStyle where Self == Color { public static var black: Color { .init() }; public static var clear: Color { .init() } }
public struct StrokeStyle { public init(lineWidth: CGFloat = 1, lineCap: CGLineCap = .butt) {} }
public enum CGLineCap { case butt, round, square }
public protocol Shape: View {}
public protocol InsettableShape: Shape {}
public struct RoundedRectangle: InsettableShape, Prim { public init(cornerRadius: CGFloat) {} }
public struct Capsule: InsettableShape, Prim { public init() {} }
public struct Circle: InsettableShape, Prim { public init() {} }
public struct Rectangle: InsettableShape, Prim { public init() {} }
extension Shape { public func stroke<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1) -> some Shape { Circle() }; public func stroke<S: ShapeStyle>(_ s: S, style: StrokeStyle) -> some Shape { Circle() }
 public func fill<S: ShapeStyle>(_ s: S) -> some View { EmptyView() }; public func trim(from: CGFloat = 0, to: CGFloat = 1) -> some Shape { Circle() } ; public func rotation(_ a: Angle) -> some Shape { Circle() } }
public struct Angle { public static func degrees(_ d: Double) -> Angle { .init() } }
public struct Font: Hashable, Sendable { public enum TextStyle { case largeTitle, title, title2, title3, headline, subheadline, body, callout, footnote, caption, caption2 }
 public struct Weight: Hashable, Sendable { public static let regular = Weight(), medium = Weight(), semibold = Weight(), bold = Weight() }
 public enum Design { case `default`, monospaced, rounded, serif }
 public static func system(_ s: TextStyle, design: Design? = nil, weight: Weight? = nil) -> Font { .init() }
 public static func system(size: CGFloat, weight: Weight? = nil, design: Design? = nil) -> Font { .init() }
 public func weight(_ w: Weight) -> Font { self }
 public static let largeTitle = Font(), title = Font(), title2 = Font(), title3 = Font(), headline = Font(), subheadline = Font(), body = Font(), callout = Font(), footnote = Font(), caption = Font(), caption2 = Font() }
public struct HorizontalAlignment { public static let leading = Self(), center = Self(), trailing = Self() }
public struct VerticalAlignment { public static let top = Self(), center = Self(), bottom = Self(), firstTextBaseline = Self() }
public struct Alignment { public static let leading = Self(), center = Self(), trailing = Self(), top = Self(), bottom = Self(), topTrailing = Self(), topLeading = Self() }
public struct UnitPoint { public static let top = Self(), bottom = Self(), center = Self() }
public enum Edge { case top, leading, bottom, trailing
 public struct Set: OptionSet { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let top = Set(rawValue: 1), leading = Set(rawValue: 2), bottom = Set(rawValue: 4), trailing = Set(rawValue: 8), horizontal = Set(rawValue: 10), vertical = Set(rawValue: 5), all = Set(rawValue: 15) } }
public struct Axis { public struct Set: OptionSet { public let rawValue: Int8; public init(rawValue: Int8) { self.rawValue = rawValue }; public static let horizontal = Set(rawValue: 1), vertical = Set(rawValue: 2) }; public static let vertical = Axis() , horizontal = Axis() }
// views
public struct LocalizedStringKey: ExpressibleByStringInterpolation { public init(stringLiteral v: String) {}; public init(_ v: String) {} }
public struct Text: Prim { 
 public init(verbatim: String) {}; public struct DateStyle { public static let timer = DateStyle(), relative = DateStyle() }; public enum TruncationMode { case head, tail, middle }
 public init(_ k: LocalizedStringKey) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S) {}; @_disfavoredOverload public init(_ a: AttributedString) {}; public init(_ d: Date, style: DateStyle) {}
 public func font(_ f: Font?) -> Text { self }; public func foregroundStyle<S: ShapeStyle>(_ s: S) -> Text { self } }
public struct Image: Prim { public init(systemName: String) {} }
public struct Label<T: View, I: View>: Prim { }
extension Label where T == Text, I == Image { public init(_ k: LocalizedStringKey, systemImage: String) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, systemImage: String) {} }
public struct Spacer: Prim { public init(minLength: CGFloat? = nil) {} }
public struct ProgressView: Prim { public init() {} }
public struct VStack<C: View>: Prim { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct LazyVStack<C: View>: Prim { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct HStack<C: View>: Prim { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct ZStack<C: View>: Prim { public init(alignment: Alignment = .center, @ViewBuilder content: () -> C) {} }
public struct ScrollView<C: View>: Prim { public init(_ a: Axis.Set = .vertical, @ViewBuilder content: () -> C) {} }
public struct ScrollViewProxy { public func scrollTo<I: Hashable>(_ i: I, anchor: UnitPoint? = nil) {} }
public struct ScrollViewReader<C: View>: Prim { public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> C) {} }
public struct ForEach<D: RandomAccessCollection, I: Hashable, C: View>: Prim { }
extension ForEach { public init(_ d: D, id: KeyPath<D.Element, I>, @ViewBuilder content: @escaping (D.Element) -> C) {} }
extension ForEach where D.Element: Identifiable, I == D.Element.ID { public init(_ d: D, @ViewBuilder content: @escaping (D.Element) -> C) {} }
public struct Button<L: View>: Prim { public init(action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {} }
extension Button where L == Text { public init(_ k: LocalizedStringKey, action: @escaping @MainActor () -> Void) {}; @_disfavoredOverload public init<S: StringProtocol>(_ s: S, action: @escaping @MainActor () -> Void) {} }
public struct TextField<L: View>: Prim { }
extension TextField where L == Text { public init(_ k: LocalizedStringKey, text: Binding<String>) {}; public init(_ k: LocalizedStringKey, text: Binding<String>, axis: Axis) {} }
public struct SecureField<L: View>: Prim {}
extension SecureField where L == Text { public init(_ k: LocalizedStringKey, text: Binding<String>) {} }
public struct Toggle<L: View>: Prim {}
extension Toggle where L == Text { public init(_ k: LocalizedStringKey, isOn: Binding<Bool>) {} }
public struct Picker<L: View, V: Hashable, C: View>: Prim {}
extension Picker where L == Text { public init(_ k: LocalizedStringKey, selection: Binding<V>, @ViewBuilder content: () -> C) {} }
public protocol PickerStyle {}; public struct SegmentedPickerStyle: PickerStyle {}
extension PickerStyle where Self == SegmentedPickerStyle { public static var segmented: SegmentedPickerStyle { .init() } }
// button styles
public struct ButtonStyleConfiguration { public struct Label: Prim {}; public let label: Label; public let isPressed: Bool }
@MainActor @preconcurrency public protocol ButtonStyle { associatedtype Body: View; @ViewBuilder func makeBody(configuration: Configuration) -> Body; typealias Configuration = ButtonStyleConfiguration }
public protocol PrimitiveButtonStyle {}; public struct PlainButtonStyle: PrimitiveButtonStyle {}
extension PrimitiveButtonStyle where Self == PlainButtonStyle { public static var plain: PlainButtonStyle { .init() } }
// animation, gestures
public struct Animation: Equatable, Sendable { public static func easeOut(duration: Double) -> Animation { .init() }; public static let `default` = Animation(); public static func spring(response: Double = 0.5, dampingFraction: Double = 0.8, blendDuration: Double = 0) -> Animation { .init() } }
public struct AnimationCompletionCriteria { public static let logicallyComplete = Self() }
public func withAnimation<R>(_ a: Animation? = .default, completionCriteria: AnimationCompletionCriteria = .logicallyComplete, _ b: () throws -> R, completion: @escaping () -> Void) rethrows -> R { try b() }
@discardableResult public func withAnimation<R>(_ a: Animation? = .default, _ b: () throws -> R) rethrows -> R { try b() }
public struct AnyTransition { public static func move(edge: Edge) -> AnyTransition { .init() } }
public protocol Gesture { associatedtype Value }
public struct _End<V>: Gesture { public typealias Value = V }
public struct DragGesture: Gesture { public struct Value: Equatable { public var translation: CGSize { .zero }; public var predictedEndTranslation: CGSize { .zero } }; public init(minimumDistance: CGFloat = 10, coordinateSpace: some CoordinateSpaceProtocol = .local) {} }
public protocol CoordinateSpaceProtocol {}; public struct GlobalCS: CoordinateSpaceProtocol {}; public struct LocalCS: CoordinateSpaceProtocol {}
extension CoordinateSpaceProtocol where Self == GlobalCS { public static var global: GlobalCS { .init() } }
extension CoordinateSpaceProtocol where Self == LocalCS { public static var local: LocalCS { .init() } }
extension Gesture { public func onEnded(_ f: @escaping (Value) -> Void) -> _End<Value> { .init() }; public func onChanged(_ f: @escaping (Value) -> Void) -> _End<Value> where Value: Equatable { .init() } }
public struct GeometryProxy { public var size: CGSize { .zero }; public func frame(in: some CoordinateSpaceProtocol) -> CGRect { .zero } }
public struct GeometryReader<C: View>: Prim { public init(@ViewBuilder content: @escaping (GeometryProxy) -> C) {} }
public struct ShareLink<L: View>: Prim { public init(item: String, @ViewBuilder label: () -> L) {}; public init(item: URL, @ViewBuilder label: () -> L) {} }
public struct SensoryFeedback { public static let impact = Self() }
public struct AccessibilityActionKind { public static let escape = Self(), `default` = Self() }
public struct ScrollDismissesKeyboardMode { public static let interactively = Self() }
public struct TextInputAutocapitalization { public static var never: Self { .init() } }
public protocol TextSelectability {}; public struct EnabledTS: TextSelectability {}
extension TextSelectability where Self == EnabledTS { public static var enabled: EnabledTS { .init() } }
public enum ControlSize { case small, regular }
public struct AccessibilityTraits: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let isSelected = AccessibilityTraits(rawValue: 1) }
extension View {
 public func font(_ f: Font?) -> some View { self }
 public func foregroundStyle<S: ShapeStyle>(_ s: S) -> some View { self }
 public func padding(_ e: Edge.Set = .all, _ l: CGFloat? = nil) -> some View { self }
 public func padding(_ l: CGFloat) -> some View { self }
 public func frame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View { self }
 public func frame(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View { self }
 public func buttonStyle<S: ButtonStyle>(_ s: S) -> some View { self }
 public func buttonStyle<S: PrimitiveButtonStyle>(_ s: S) -> some View { self }
 public func background<S: ShapeStyle>(_ s: S, ignoresSafeAreaEdges: Edge.Set = .all) -> some View { self }
 public func background<S: ShapeStyle, T: InsettableShape>(_ s: S, in t: T) -> some View { self }
 public func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }
 @_disfavoredOverload public func background<V: View>(_ v: V, alignment: Alignment = .center) -> some View { self }
 public func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }
 @_disfavoredOverload public func overlay<V: View>(_ v: V, alignment: Alignment = .center) -> some View { self }
 public func lineLimit(_ n: Int?) -> some View { self }
 public func lineLimit(_ r: ClosedRange<Int>) -> some View { self }
 public func contentShape<S: Shape>(_ s: S) -> some View { self }
 public func clipShape<S: Shape>(_ s: S) -> some View { self }
 public func accessibilityLabel(_ k: LocalizedStringKey) -> some View { self }
 @_disfavoredOverload public func accessibilityLabel<S: StringProtocol>(_ s: S) -> some View { self }
 public func accessibilityAddTraits(_ t: AccessibilityTraits) -> some View { self }
 public func opacity(_ d: Double) -> some View { self }
 public func disabled(_ b: Bool) -> some View { self }
 public func truncationMode(_ m: Text.TruncationMode) -> some View { self }
 public func textSelection<S: TextSelectability>(_ s: S) -> some View { self }
 public func ignoresSafeArea(edges: Edge.Set = .all) -> some View { self }
 public func textInputAutocapitalization(_ t: TextInputAutocapitalization?) -> some View { self }
 public func autocorrectionDisabled(_ b: Bool = true) -> some View { self }
 public func scrollDismissesKeyboard(_ m: ScrollDismissesKeyboardMode) -> some View { self }
 public func onChange<V: Equatable>(of v: V, initial: Bool = false, _ f: @escaping (V, V) -> Void) -> some View { self }
 public func animation<V: Equatable>(_ a: Animation?, value: V) -> some View { self }
 public func tint(_ c: Color?) -> some View { self }
 public func tag<V: Hashable>(_ v: V, includeOptional: Bool = true) -> some View { self }
 public func pickerStyle<S: PickerStyle>(_ s: S) -> some View { self }
 public func id<I: Hashable>(_ i: I) -> some View { self }
 public func fixedSize(horizontal: Bool, vertical: Bool) -> some View { self }
 public func transition(_ t: AnyTransition) -> some View { self }
 public func rotationEffect(_ a: Angle, anchor: UnitPoint = .center) -> some View { self }
 public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View { self }
 public func multilineTextAlignment(_ a: TextAlignment) -> some View { self }
 public func gesture<G: Gesture>(_ g: G) -> some View { self }
 public func onTapGesture(count: Int = 1, perform: @escaping () -> Void) -> some View { self }
 public func focused(_ b: FocusState<Bool>.Binding) -> some View { self }
 public func environment<T: AnyObject & Observable>(_ o: T?) -> some View { self }
 public func defaultScrollAnchor(_ a: UnitPoint?) -> some View { self }
 public func defaultScrollAnchor(_ a: UnitPoint?, for: ScrollAnchorRole) -> some View { self }
 public func simultaneousGesture<G: Gesture>(_ g: G) -> some View { self }
 public func clipped() -> some View { self }
 public func zIndex(_ z: Double) -> some View { self }
 public func allowsHitTesting(_ b: Bool) -> some View { self }
 public func accessibilityHidden(_ b: Bool) -> some View { self }
 public func accessibilityIdentifier(_ b: String) -> some View { self }
 public func accessibilityAction(_ k: AccessibilityActionKind = .default, _ f: @escaping () -> Void) -> some View { self }
 public func sensoryFeedback<T: Equatable>(_ f: SensoryFeedback, trigger: T, condition: @escaping (T, T) -> Bool) -> some View { self }
 public func minimumScaleFactor(_ f: CGFloat) -> some View { self }
 public func onAppear(perform: (() -> Void)? = nil) -> some View { self }
 public func controlSize(_ c: ControlSize) -> some View { self }
 public func task(priority: TaskPriority = .userInitiated, @_inheritActorContext _ a: @escaping @Sendable () async -> Void) -> some View { self }
 public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some View { self }
}
public struct ScrollAnchorRole { public static let alignment = Self() }
public enum TextAlignment { case leading, center, trailing }
@MainActor @preconcurrency public protocol UIViewRepresentable: View where Body == Never { associatedtype UIViewType; associatedtype Coordinator = Void; typealias Context = RepCtxFor<Self>; func makeCoordinator() -> Coordinator; func makeUIView(context: Context) -> UIViewType; func updateUIView(_ v: UIViewType, context: Context) }
extension UIViewRepresentable where Coordinator == Void { public func makeCoordinator() {} }
@MainActor @preconcurrency public struct RepCtxFor<R: UIViewRepresentable> { public var coordinator: R.Coordinator }
@MainActor @preconcurrency public protocol UIViewControllerRepresentable: View where Body == Never { associatedtype UIViewControllerType; typealias Context = RepCtx; func makeUIViewController(context: Context) -> UIViewControllerType; func updateUIViewController(_ v: UIViewControllerType, context: Context) }
extension UIViewRepresentable { public var body: Never { fatalError() } }
extension UIViewControllerRepresentable { public var body: Never { fatalError() } }
public struct RepCtx {}

public struct Divider: Prim { public init() {} }
public struct Menu<C: View, L: View>: Prim { public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {} }
extension View { public func sheet<I: Identifiable, C: View>(item: Binding<I?>, @ViewBuilder content: @escaping (I) -> C) -> some View { self } }
