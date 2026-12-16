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
            C.ground.ignoresSafeArea()
            if app.locked {
                LockView()
            } else if let why = app.fatal {
                Text(why).font(.subheadline).foregroundStyle(C.bad).padding(32)
            } else if !app.setupDone {
                SignInView(firstRun: true)
            } else {
                VStack(spacing: 0) {
                    Screens()
                    if let n = app.notice { NoticeBar(text: n) }
                    TabStrip()
                }
                if app.drawer > 0 { Drawer() }
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.locked)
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
            Button("Dismiss") { app.notice = nil }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent)
        }
        .padding(12)
        .background(C.raised, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}

/// Always on screen, so no panel can trap you in a tab.
struct TabStrip: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppModel.Tab.allCases, id: \.self) { t in
                let on = app.tab == t
                Button { app.go(t) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: icon(t)).font(.system(size: 18, weight: on ? .semibold : .regular))
                            .overlay(alignment: .topTrailing) {
                                if t == .review, !app.proposals.isEmpty {
                                    Text("\(app.proposals.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(C.ground)
                                        .padding(.horizontal, 5).background(C.wait, in: Capsule()).offset(x: 12, y: -6)
                                }
                            }
                        Text(t.rawValue).font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(on ? C.accent : C.faint)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { if t == .bridge, app.serving { Circle().fill(C.ok).frame(width: 6, height: 6).offset(x: 14, y: 5) } }
                .accessibilityIdentifier("tab-\(t.rawValue)")
                .accessibilityLabel(t == .review && !app.proposals.isEmpty ? "Review, \(app.proposals.count) waiting" : t.rawValue)
            }
        }
        // Swipe along the bar to move one tab over.
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { v in
            guard abs(v.translation.width) > 48, abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
            app.step(v.translation.width < 0 ? 1 : -1)
        })
        .background(alignment: .top) { C.side.overlay(alignment: .top) { C.line.frame(height: 1) }.ignoresSafeArea(edges: .bottom) }
    }
    private func icon(_ t: AppModel.Tab) -> String {
        switch t {
        case .chat: "bubble.left.and.text.bubble.right"
        case .bridge: "laptopcomputer.and.iphone"
        case .review: "checklist"
        case .access: "folder.badge.gearshape"
        case .safety: "shield"
        }
    }
}

struct Drawer: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var doomed: UUID?

    private var found: [ChatSession] {
        app.sessions.filter { s in
            !s.messages.isEmpty && (search.isEmpty || s.title.localizedCaseInsensitiveContains(search)
                || s.messages.contains { $0.text.localizedCaseInsensitiveContains(search) })
        }
    }
    private func group(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Today" }
        if c.isDateInYesterday(d) { return "Yesterday" }
        return "Earlier"
    }

    var body: some View {
        ZStack(alignment: .leading) {
            Color.black.opacity(0.35 * app.drawer).ignoresSafeArea()
                .onTapGesture { withAnimation(.nav) { app.drawer = 0 } }
                .accessibilityLabel("Close chats")
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Chats").font(.title3.weight(.semibold)).foregroundStyle(C.ink)
                    Spacer()
                    IconButton(icon: "square.and.pencil", label: "New chat") { withAnimation(.nav) { app.newChat() } }
                }
                .padding(.leading, 16)
                TextField("Search chats", text: $search)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(C.field, in: RoundedRectangle(cornerRadius: 10))
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(["Today", "Yesterday", "Earlier"], id: \.self) { g in
                            let list = found.filter { group($0.updated) == g }
                            if !list.isEmpty {
                                Text(g).font(.caption.weight(.semibold)).foregroundStyle(C.faint).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
                                ForEach(list) { row($0) }
                            }
                        }
                        if found.isEmpty {
                            Text(search.isEmpty ? "Your chats will be listed here." : "No chat mentions that.")
                                .font(.subheadline).foregroundStyle(C.faint).padding(16)
                        }
                    }
                }
                C.line.frame(height: 1)
                Button {
                    withAnimation(.nav) { app.go(.accounts) }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle").font(.system(size: 20))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Accounts").font(.subheadline.weight(.medium)).foregroundStyle(C.ink)
                            Text(app.accounts.isEmpty ? "None connected" : ProviderID.allCases.filter { app.accounts[$0] != nil }.map(\.title).joined(separator: ", "))
                                .font(.caption).foregroundStyle(C.faint)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .frame(width: 312)
            .background(C.side.ignoresSafeArea())
            .offset(x: (app.drawer - 1) * 312)
        }
        // Follows the finger back out, from the list or from the dimmed page beside it.
        .simultaneousGesture(DragGesture(minimumDistance: 16)
            .onChanged { v in
                guard -v.translation.width > abs(v.translation.height) else { return }
                app.drawer = max(0.001, min(1, 1 + v.translation.width / 312))
            }
            .onEnded { v in
                withAnimation(.nav) { app.drawer = app.drawer < 0.65 || v.predictedEndTranslation.width < -220 ? 0 : 1 }
            })
    }

    @ViewBuilder private func row(_ s: ChatSession) -> some View {
        let run = app.live[s.id]
        HStack(spacing: 10) {
            Button { withAnimation(.nav) { app.open(s.id) } } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.subheadline).foregroundStyle(C.ink).lineLimit(1)
                    Text(run.map { $0.waiting != nil ? "Waiting for you" : $0.status } ?? (s.model?.title ?? "No model"))
                        .font(.caption).lineLimit(1)
                        .foregroundStyle(run == nil ? C.faint : run?.waiting != nil ? C.wait : C.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if doomed == s.id {
                Button("Delete") { doomed = nil; Task { await app.delete(s.id) } }.font(.caption.weight(.semibold)).foregroundStyle(C.bad)
                Button("Keep") { doomed = nil }.font(.caption.weight(.semibold)).foregroundStyle(C.dim)
            } else {
                Button { doomed = s.id } label: {
                    Image(systemName: "trash").font(.system(size: 13)).foregroundStyle(C.faint).frame(width: 36, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel("Delete \(s.title)")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(s.id == app.currentID ? C.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 4)
    }
}
