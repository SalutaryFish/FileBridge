import SwiftUI

/// All screens, stacked. The previous one sits underneath, so a back swipe uncovers it under your finger.
///
/// Swipe right from the left edge: back, everywhere. Swipe right from the middle: also back, except in
/// Chat, where it pulls out the chat list. With nowhere to go back to, both open the list.
/// Swipe along the tab bar: one tab over.
struct Screens: View {
    @Environment(AppModel.self) private var app
    @State private var drag: CGFloat = 0
    @State private var armed = false
    @State private var kind = Kind.none
    private enum Kind { case none, back, menu, closing, tabs }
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
                }
            }
            .background { SidewaysPan(begin: { begin($0, $1, bottom: geo.frame(in: .global).maxY) }, move: { move($0, width) }, end: { end($0, $1, width) }) }
        }
        .clipped()
        .sensoryFeedback(.impact, trigger: armed) { _, now in now }
        .accessibilityAction(.escape) { if app.drawer > 0 { app.drawer = 0 } else { app.back() } }
    }

    @ViewBuilder private func page(_ s: AppModel.Screen) -> some View {
        switch s {
        case .accounts: SignInView(firstRun: false)
        case .tab(.chat): ChatView()
        case .tab(.terminal): TerminalTab()
        case .tab(.bridge): BridgeView()
        case .tab(.review): ReviewView()
        case .tab(.access): AccessView()
        case .tab(.safety): SafetyView()
        case .folder(let place, let path): FolderView(place: place, path: path)
        case .file(let place, let path): FileView(place: place, path: path)
        }
    }

    private func begin(_ start: CGPoint, _ v: CGPoint, bottom: CGFloat) -> Bool {
        guard drag == 0 else { return false } // the last swipe is still settling
        if app.drawer > 0 { kind = v.x < 0 ? .closing : .none }
        else if start.y > bottom { kind = .tabs }
        else if v.x <= 0 { kind = .none }
        else { kind = app.previous != nil && (start.x < 24 || app.tab != .chat) ? .back : .menu }
        return kind != .none
    }
    private func move(_ x: CGFloat, _ width: CGFloat) {
        switch kind {
        case .menu: app.drawer = min(1, max(0.001, x / menu))
        case .closing: app.drawer = min(1, max(0.001, 1 + x / menu))
        case .back:
            armed = x > width * 0.3
            // The same screen cannot sit under itself. Going back to another chat only nudges it.
            drag = max(0, app.previous?.screen == app.screen ? min(x * 0.35, 90) : x)
        case .tabs, .none: break
        }
    }
    private func end(_ x: CGFloat, _ velocity: CGFloat, _ width: CGFloat) {
        let was = kind
        kind = .none
        armed = false
        // Where the finger would have come to rest, so a quick flick counts as much as a long drag.
        let rest = x + velocity * 0.15
        switch was {
        case .menu: withAnimation(.nav) { app.drawer = rest > menu * 0.4 ? 1 : 0 }
        case .closing: withAnimation(.nav) { app.drawer = rest < -menu * 0.3 ? 0 : 1 }
        case .tabs: if abs(rest) > 60 { app.step(rest < 0 ? 1 : -1) }
        case .back:
            if rest < width * 0.4 { withAnimation(.nav) { drag = 0 } }
            else if app.previous?.screen == app.screen { withAnimation(.nav) { app.back(); drag = 0 } }
            else {
                withAnimation(.nav) { drag = width } completion: {
                    app.back()
                    drag = 0
                }
            }
        case .none: break
        }
    }
}
