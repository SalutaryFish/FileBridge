import SwiftUI

/// All screens, stacked. What is under the top one shows as it is swiped away.
///
/// Swipe right: back, or when there is nothing to go back to, the left side. From the very edge it is always back.
/// Swipe left: the right side. Swipe along the tab bar: one tab over.
struct Screens: View {
    @Environment(AppModel.self) private var app
    @State private var drag: CGFloat = 0
    @State private var armed = false
    @State private var kind = Kind.none
    private enum Kind { case none, back, left, closeLeft, right, closeRight, tabs }
    static let leftWidth: CGFloat = 320, rightWidth: CGFloat = 330

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width, top = app.page, under = drag > 0 ? app.under : nil
            ZStack(alignment: .leading) {
                ForEach(app.pages, id: \.self) { p in
                    screen(p)
                        .frame(width: width, height: geo.size.height)
                        .background(p.back)
                        .overlay { if p != top { Color.black.opacity(0.18 * (1 - drag / max(width, 1))).allowsHitTesting(false) } }
                        .offset(x: p == top ? drag : p == under ? -width * 0.28 * (1 - drag / max(width, 1)) : 0)
                        .opacity(p == top || p == under ? 1 : 0)
                        .zIndex(p == top ? 2 : p == under ? 1 : 0)
                        .allowsHitTesting(p == top && drag == 0)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier(p == top ? "front" : "behind")
                        .accessibilityHidden(p != top || app.left > 0 || app.right > 0)
                }
                if app.left > 0 || app.right > 0 { sides(width) .zIndex(3) }
            }
            .background { SidewaysPan(begin: { begin($0, $1, bottom: geo.frame(in: .global).maxY) }, move: { move($0, width) }, end: { end($0, $1, width) }) }
        }
        .clipped()
        .sensoryFeedback(.impact, trigger: armed) { _, now in now }
        .accessibilityAction(.escape) { withAnimation(.nav) { if app.left > 0 || app.right > 0 { (app.left, app.right) = (0, 0) } else { app.back() } } }
    }

    @ViewBuilder private func screen(_ p: AppModel.Page) -> some View {
        switch p.screen {
        case nil:
            switch p.tab {
            case .files: PlacesView()
            case .chat: ChatView()
            case .terminal: TerminalTab()
            case .review: ReviewView()
            case .bridge: BridgeView()
            case .access: AccessView()
            case .settings: SettingsView()
            }
        case .accounts?: SignInView(firstRun: false)
        case .folder(let place, let path)?: FolderView(place: place, path: path)
        case .file(let place, let path)?: FileView(place: place, path: path)
        case .look(let l, let place, let path)?: LookView(look: l, place: place, path: path)
        case .change(let id)?: ChangeView(id: id)
        case .task(let id)?: TaskView(id: id)
        case .history(let f)?: HistoryView(start: f)
        case .computer(let id)?: ComputerView(id: id)
        case .newComputer?: NewComputerView()
        case .place(let id)?: PlaceView(id: id)
        case .newPlace?: NewPlaceView()
        case .setting(let s)?: SettingsPageView(page: s)
        }
    }

    /// The two sides. The tab bar stays free, so neither can trap you.
    private func sides(_ width: CGFloat) -> some View {
        let l = min(Self.leftWidth, width * 0.86), r = min(Self.rightWidth, width * 0.9)
        return ZStack(alignment: app.left > 0 ? .leading : .trailing) {
            Color.black.opacity(0.35 * max(app.left, app.right))
                .onTapGesture { withAnimation(.nav) { (app.left, app.right) = (0, 0) } }
                .accessibilityLabel("Close")
            if app.left > 0 { LeftSide().frame(width: l).background(C.side).offset(x: (app.left - 1) * l) }
            if app.right > 0 { RightSide().frame(width: r).background(C.side).offset(x: (1 - app.right) * r) }
        }
    }

    private func begin(_ start: CGPoint, _ v: CGPoint, bottom: CGFloat) -> Bool {
        guard drag == 0 else { return false } // the last swipe is still settling
        let prefs = app.prefs.v
        if app.left > 0 { kind = v.x < 0 ? .closeLeft : .none }
        else if app.right > 0 { kind = v.x > 0 ? .closeRight : .none }
        else if start.y > bottom { kind = prefs.swipeTabs ? .tabs : .none }
        else if v.x < 0 { kind = prefs.swipeLeft && app.hasRight ? .right : .none }
        else if app.under != nil, start.x < 24 || prefs.swipeRight == .back || !app.hasLeft { kind = .back }
        else { kind = app.hasLeft ? .left : .none }
        return kind != .none
    }
    private func move(_ x: CGFloat, _ width: CGFloat) {
        let l = min(Self.leftWidth, width * 0.86), r = min(Self.rightWidth, width * 0.9)
        switch kind {
        case .left: app.left = min(1, max(0.001, x / l))
        case .closeLeft: app.left = min(1, max(0.001, 1 + x / l))
        case .right: app.right = min(1, max(0.001, -x / r))
        case .closeRight: app.right = min(1, max(0.001, 1 - x / r))
        case .back: armed = x > width * 0.3; drag = max(0, x)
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
        case .left: withAnimation(.nav) { app.left = rest > 110 ? 1 : 0 }
        case .closeLeft: withAnimation(.nav) { app.left = rest < -90 ? 0 : 1 }
        case .right: withAnimation(.nav) { app.right = rest < -110 ? 1 : 0 }
        case .closeRight: withAnimation(.nav) { app.right = rest > 90 ? 0 : 1 }
        case .tabs: if abs(rest) > 60 { app.step(rest < 0 ? 1 : -1) }
        case .back:
            if rest < width * 0.4 { withAnimation(.nav) { drag = 0 } } else {
                withAnimation(.nav) { drag = width } completion: {
                    app.back()
                    drag = 0
                }
            }
        case .none: break
        }
    }
}

extension AppModel.Page {
    /// Its own background, also behind the clock at the top.
    var back: Color {
        switch screen { case nil: tab == .chat || tab == .terminal ? C.ground : C.card; case .accounts?: C.ground; default: C.card }
    }
}
