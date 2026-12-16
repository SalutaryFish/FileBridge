import SwiftUI

/// All screens, stacked. The previous one sits underneath, so a back swipe uncovers it under your finger.
///
/// A swipe from the left edge goes back everywhere. A swipe right from the middle of a page also goes
/// back, except in Chat, where it pulls out the chat list. With nowhere to go back to, both open the list.
struct Screens: View {
    @Environment(AppModel.self) private var app
    @State private var drag: CGFloat = 0
    @State private var armed = false
    /// What the current swipe turned out to be, settled by its first few points.
    @State private var kind: Kind?
    private enum Kind { case back, menu, neither }
    private let menu: CGFloat = 312

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let under = drag > 0 ? app.previous?.screen : nil
            ZStack(alignment: .leading) {
                ForEach(app.visited, id: \.self) { s in
                    let top = s == app.screen
                    page(s)
                        .frame(width: width, height: geo.size.height)
                        .background(C.ground)
                        .overlay { if !top { Color.black.opacity(0.18 * (1 - drag / max(width, 1))).allowsHitTesting(false) } }
                        .offset(x: top ? drag : s == under ? -width * 0.28 * (1 - drag / max(width, 1)) : 0)
                        .opacity(top || s == under ? 1 : 0)
                        .zIndex(top ? 2 : s == under ? 1 : 0)
                        .allowsHitTesting(top && drag == 0)
                        .accessibilityHidden(!top)
                        .simultaneousGesture(swipe(width, edge: false))
                }
                // The outer edge has its own strip, so back works even where a page handles swipes itself.
                Color.clear
                    .frame(width: 20)
                    .contentShape(Rectangle())
                    .gesture(swipe(width, edge: true))
                    .zIndex(3)
                    .accessibilityHidden(true)
            }
        }
        .clipped()
        .sensoryFeedback(.impact, trigger: armed) { _, now in now }
        .accessibilityAction(.escape) { if app.drawer > 0 { app.drawer = 0 } else { app.back() } }
    }

    @ViewBuilder private func page(_ s: AppModel.Screen) -> some View {
        switch s {
        case .accounts: SignInView(firstRun: false)
        case .tab(.chat): ChatView()
        case .tab(.bridge): BridgeView()
        case .tab(.review): ReviewView()
        case .tab(.access): AccessView()
        case .tab(.safety): SafetyView()
        }
    }

    private func swipe(_ width: CGFloat, edge: Bool) -> some Gesture {
        DragGesture(minimumDistance: edge ? 6 : 20, coordinateSpace: .global)
            .onChanged { v in
                if kind == nil {
                    let right = v.translation.width > 0 && v.translation.width > abs(v.translation.height) * (edge ? 0.5 : 2)
                    let back = app.previous != nil && (edge || app.tab != .chat)
                    kind = !right ? .neither : back ? .back : .menu
                }
                let x = max(0, v.translation.width)
                switch kind {
                case .menu: app.drawer = min(1, max(0.001, x / menu))
                case .back:
                    armed = x > width * 0.3
                    // The same screen cannot sit under itself. Going back to another chat only nudges it.
                    drag = app.previous?.screen == app.screen ? min(x * 0.35, 90) : x
                default: break
                }
            }
            .onEnded { v in
                let was = kind
                kind = nil
                armed = false
                let far = v.translation.width > width * 0.3 || v.predictedEndTranslation.width > width * 0.6
                switch was {
                case .menu: withAnimation(.nav) { app.drawer = far ? 1 : 0 }
                case .back:
                    if !far { withAnimation(.nav) { drag = 0 } }
                    else if app.previous?.screen == app.screen { withAnimation(.nav) { app.back(); drag = 0 } }
                    else {
                        withAnimation(.nav) { drag = width } completion: {
                            app.back()
                            drag = 0
                        }
                    }
                default: break
                }
            }
    }
}
