import SwiftUI

@main
struct FileBridgeApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(C.accent)
                .onChange(of: phase) { _, now in
                    // Background only. Face ID itself makes the app briefly inactive.
                    if now == .background { app.lock() }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack(alignment: .leading) {
            (app.locked || !app.setupDone || app.fatal != nil ? C.ground : app.gateState.paused ? C.badSoft : app.page.back).ignoresSafeArea()
            if app.locked {
                LockView()
            } else if let why = app.fatal {
                Text(why).font(.subheadline).foregroundStyle(C.bad).padding(32)
            } else if !app.setupDone {
                SignInView(firstRun: true)
            } else {
                VStack(spacing: 0) {
                    if app.gateState.paused { PausedBar() }
                    Screens()
                    if let n = app.notice { NoticeBar(text: n) }
                    if app.moreTabs { MoreTabs() }
                    TabStrip()
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.locked)
        // The accent is part of every colour, so the screen is drawn anew when it changes.
        .id(app.prefs.v.accent)
        .preferredColorScheme(app.prefs.v.theme == .auto ? nil : app.prefs.v.theme == .dark ? .dark : .light)
    }
}

/// While agents are paused, every screen says so.
struct PausedBar: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack {
            Label("All agents are paused", systemImage: "pause.fill").font(.footnote.weight(.semibold)).foregroundStyle(C.bad)
            Spacer()
            Button("Resume") { Task { await app.act { try await $0.setPaused(false); return nil } } }.font(.footnote.weight(.semibold)).foregroundStyle(C.bad)
        }
        .padding(.horizontal, 14).frame(height: 36).background(C.badSoft)
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var asked = false
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "lock.fill").font(.system(size: 30)).foregroundStyle(C.accent)
            Text("File-Bridge is locked").font(.title3.weight(.semibold)).foregroundStyle(C.ink)
            Text("Chats, keys and file access stay closed until you unlock.")
                .font(.subheadline).foregroundStyle(C.dim).multilineTextAlignment(.center)
            Spacer()
            Button("Unlock") { Task { await app.unlock() } }.buttonStyle(PrimaryButton())
        }
        .padding(24)
        .onChange(of: phase, initial: true) { _, now in
            // Ask once by itself. After a cancel, wait for the button.
            guard now == .active, !asked else { return }
            asked = true
            Task { await app.unlock() }
        }
    }
}

struct NoticeBar: View {
    @Environment(AppModel.self) private var app
    var text: String
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(text).font(.footnote).foregroundStyle(C.ink).frame(maxWidth: .infinity, alignment: .leading)
            if let o = app.offer, o.notice == text { Button(o.title) { o.act() }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent) }
            Button { app.notice = nil } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(C.faint).frame(width: 24, height: 18) }
                .buttonStyle(.plain).accessibilityLabel("Dismiss")
        }
        // It leaves by itself. Long ones stay long enough to read.
        .task(id: text) {
            try? await Task.sleep(nanoseconds: UInt64(5 + text.count / 15) * 1_000_000_000)
            if !Task.isCancelled, app.notice == text { app.notice = nil }
        }
        .padding(12)
        .background(C.raised, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

/// Always on screen, so no panel can trap you in a tab. The order is yours (Settings, Tabs).
struct TabStrip: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let more = app.prefs.v.more, inMore = more.contains(app.tab)
        HStack(spacing: 0) {
            ForEach(app.prefs.v.bar, id: \.self) { t in
                TabButton(title: t.rawValue, icon: t.icon, on: app.tab == t, count: t == .review ? app.proposals.count : 0, dot: t == .bridge && app.serving) { app.go(t) }
                    .accessibilityIdentifier("tab-\(t.rawValue)")
            }
            if !more.isEmpty {
                TabButton(title: inMore ? app.tab.rawValue : "More", icon: inMore ? app.tab.icon : "ellipsis.circle", on: inMore || app.moreTabs,
                          count: more.contains(.review) ? app.proposals.count : 0, dot: false) { withAnimation(.nav) { app.moreTabs.toggle() } }
                    .accessibilityIdentifier("tab-More")
            }
        }
        .background(alignment: .top) { C.side.overlay(alignment: .top) { C.line.frame(height: 1) }.ignoresSafeArea(edges: .bottom) }
    }
}
struct TabButton: View {
    @Environment(AppModel.self) private var app
    var title: String
    var icon: String
    var on: Bool
    var count: Int
    var dot: Bool
    var tap: () -> Void
    var body: some View {
        Button(action: tap) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: app.prefs.v.labels ? 18 : 21, weight: on ? .semibold : .regular)).frame(height: 24)
                    .overlay(alignment: .topTrailing) {
                        if count > 0 {
                            Text("\(count)").font(.system(size: 10, weight: .bold)).foregroundStyle(C.ground)
                                .padding(.horizontal, 5).background(C.wait, in: Capsule()).offset(x: 14, y: -4)
                        } else if dot { Circle().fill(C.ok).frame(width: 6, height: 6).offset(x: 5) }
                    }
                if app.prefs.v.labels { Text(title).font(.system(size: 10, weight: .medium)).lineLimit(1) }
            }
            .foregroundStyle(on ? C.accent : C.faint)
            .frame(maxWidth: .infinity, minHeight: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(count > 0 ? "\(title), \(count) waiting" : title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
/// The tabs that are not in the bar, right above it, with nothing to dismiss.
struct MoreTabs: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(spacing: 0) {
            C.line.frame(height: 1)
            ForEach(app.prefs.v.more, id: \.self) { t in
                row(t.rawValue, t.icon, t == .bridge && app.serving ? "On" : t == .access && app.gateState.paused ? "Paused" : "") { app.go(t) }
                    .accessibilityIdentifier("tab-\(t.rawValue)")
            }
            row(app.gateState.paused ? "Resume all agents" : "Pause all agents", app.gateState.paused ? "play" : "pause", "") {
                let on = !app.gateState.paused
                app.moreTabs = false
                Task { await app.act { try await $0.setPaused(on); return nil } }
            }
        }
        .background(C.side)
        .transition(.move(edge: .bottom))
    }
    private func row(_ t: String, _ icon: String, _ detail: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(C.accent).frame(width: 26)
                Text(t).font(.subheadline.weight(.medium)).foregroundStyle(C.ink)
                Spacer()
                Text(detail).font(.footnote).foregroundStyle(C.faint)
            }
            .padding(.horizontal, 18).frame(minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
