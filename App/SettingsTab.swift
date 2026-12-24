import SwiftUI

enum SettingsPage: String, Hashable, CaseIterable {
    case look, tabs, files, marks, review, chat, usage, agents, swipes, text
    var title: String {
        switch self {
        case .look: "Look"; case .tabs: "Tabs"; case .files: "Files"; case .marks: "Activity colours"; case .review: "Review"
        case .chat: "Chat"; case .usage: "Usage"; case .agents: "Agents"; case .swipes: "Swiping"; case .text: "Editor and terminal"
        }
    }
    var about: String {
        switch self {
        case .look: "Theme, accent, rows"; case .tabs: "Order, what goes under More"; case .files: "What each file shows, quick views"
        case .marks: "Where agents are working"; case .review: "Grouping, timeline, Face ID"; case .chat: "Your Claude plan, accounts, what replies show"
        case .usage: "Cost, limits, by day"; case .agents: "Pause, how new ones start"; case .swipes: "What each direction does"; case .text: "Text size"
        }
    }
    var icon: String {
        switch self {
        case .look: "paintpalette"; case .tabs: "square.grid.2x2"; case .files: "folder"; case .marks: "dot.radiowaves.left.and.right"; case .review: "checklist"
        case .chat: "bubble.left.and.text.bubble.right"; case .usage: "gauge"; case .agents: "sparkles"; case .swipes: "hand.draw"; case .text: "textformat.size"
        }
    }
}

/// One setting. Search shows the setting itself, not only where it is.
private struct Setting: Identifiable {
    var page: SettingsPage
    var title: String
    var about = ""
    /// Beside the title, or below it when it needs the width.
    var below = false
    var control: AnyView
    var id: String { "\(page.rawValue)/\(title)" }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var resetting = false

    var body: some View {
        let hits = search.isEmpty ? [] : Settings.all(app).filter { "\($0.title) \($0.about) \($0.page.title)".localizedCaseInsensitiveContains(search) }
        VStack(spacing: 0) {
            PageTitle(title: "Settings", detail: "")
            SearchField(prompt: "Find a setting", text: $search).padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                VStack(spacing: 0) {
                    if search.isEmpty {
                        ForEach(Array(SettingsPage.allCases.enumerated()), id: \.element) { i, p in
                            row(i, p.title, p.about, p.icon) { app.settings(p) }.accessibilityIdentifier("settings-\(p.rawValue)")
                        }
                        row(SettingsPage.allCases.count, "Accounts", "Claude, ChatGPT and Gemini, for chats on this phone", "key") { app.push(.accounts) }
                        Button(resetting ? "Tap again to put every setting back" : "Put the settings back") {
                            if resetting { let plan = app.prefs.v.claudeCode; app.prefs.reset(); app.prefs.v.claudeCode = plan; resetting = false } else { resetting = true }
                        }
                        .font(.footnote.weight(.semibold)).foregroundStyle(resetting ? C.bad : C.dim).frame(minHeight: 60)
                    } else {
                        ForEach(hits) { SettingRow(setting: $0, place: $0.page.title) }
                        if hits.isEmpty { Text("No setting is called that.").font(.subheadline).foregroundStyle(C.faint).padding(30) }
                    }
                }
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(C.card)
    }
    private func row(_ i: Int, _ t: String, _ about: String, _ icon: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(C.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t).font(.subheadline.weight(.medium)).foregroundStyle(C.ink)
                    Text(about).font(.caption).foregroundStyle(C.faint).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(C.faint)
            }
            .listRow(i, app.prefs)
        }
        .buttonStyle(.plain)
    }
}

struct SettingsPageView: View {
    @Environment(AppModel.self) private var app
    var page: SettingsPage
    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: page.title, detail: page.about)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if page == .chat { PlanCard().padding(14) }
                    if page == .usage { UsagePage().padding(.horizontal, 14) }
                    ForEach(Settings.all(app).filter { $0.page == page }) { SettingRow(setting: $0) }
                    if page == .marks { MarksSample().padding(.top, 14) }
                    if page == .chat { link("Accounts", "Connect or sign out of Claude, ChatGPT and Gemini") { app.push(.accounts) } }
                    if page == .agents {
                        link("Computers", "Who can connect, and what each may do") { app.go(.bridge) }
                        link("Places", "What agents may open") { app.go(.access) }
                    }
                    if page == .swipes { swipes }
                }
                .padding(.bottom, 24)
            }
        }
        .background(C.card)
    }
    private func link(_ t: String, _ about: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            HStack {
                VStack(alignment: .leading, spacing: 2) { Text(t).font(.subheadline).foregroundStyle(C.accent); Text(about).font(.caption).foregroundStyle(C.faint) }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(C.faint)
            }
            .padding(.horizontal, 14).frame(minHeight: 54).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private var swipes: some View {
        VStack(alignment: .leading, spacing: 8) {
            Fact(name: "Files", value: "right for back, left for details")
            Fact(name: "Chat", value: "right for your chats, left for usage")
            Fact(name: "Review", value: "right for filters")
            Text("A swipe does what the button in that corner does. A file opened from a chat goes back to that chat. Rows that scroll sideways scroll first. From the very edge it is always back.")
                .font(.footnote).foregroundStyle(C.faint)
        }
        .padding(14)
    }
}

private struct SettingRow: View {
    var setting: Setting
    var place: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    if let place { Text(place).font(.caption2.weight(.semibold)).foregroundStyle(C.accent) }
                    Text(setting.title).font(.subheadline).foregroundStyle(C.ink)
                    if !setting.about.isEmpty { Text(setting.about).font(.caption).foregroundStyle(C.faint) }
                }
                Spacer(minLength: 8)
                if !setting.below { setting.control }
            }
            if setting.below { setting.control }
        }
        .padding(.horizontal, 14).padding(.vertical, 9).frame(minHeight: 54)
        .overlay(alignment: .bottom) { C.line.frame(height: 1).padding(.leading, 14) }
    }
}

// MARK: - Every setting

@MainActor private enum Settings {
    static func all(_ app: AppModel) -> [Setting] {
        func bind<T>(_ k: WritableKeyPath<PrefValues, T>) -> Binding<T> { Binding(get: { app.prefs.v[keyPath: k] }, set: { app.prefs.v[keyPath: k] = $0 }) }
        func sw(_ p: SettingsPage, _ t: String, about a: String = "", _ k: WritableKeyPath<PrefValues, Bool>) -> Setting { Setting(page: p, title: t, about: a, control: AnyView(Switch(title: t, on: bind(k)))) }
        func pick<T: Hashable>(_ p: SettingsPage, _ t: String, about a: String = "", _ all: [T], _ name: @escaping (T) -> String, _ k: WritableKeyPath<PrefValues, T>) -> Setting {
            Setting(page: p, title: t, about: a, control: AnyView(Choice(title: t, all: all, name: name, on: bind(k))))
        }
        func tint(_ p: SettingsPage, _ t: String, _ all: [Tint], _ k: WritableKeyPath<PrefValues, Tint>) -> Setting { Setting(page: p, title: t, control: AnyView(Tints(title: t, all: all, on: bind(k)))) }
        func size(_ t: String, _ r: ClosedRange<Int>, _ k: WritableKeyPath<PrefValues, Int>) -> Setting { Setting(page: .text, title: t, control: AnyView(Steps(title: t, range: r, step: 1, name: { "\($0) pt" }, on: bind(k)))) }
        return [
            pick(.look, "Theme", PrefValues.Theme.allCases, \.title, \.theme),
            tint(.look, "Accent", [.iris, .blue, .green, .graphite], \.accent),
            pick(.look, "Row height", about: "In every list", PrefValues.Rows.allCases, \.title, \.rows),
            sw(.look, "Shade every other row", about: "Like a spreadsheet, in every list", \.zebra),
            pick(.look, "Dates", PrefValues.Dates.allCases, \.title, \.dates),

            Setting(page: .tabs, title: "Drag to arrange", about: "Tabs below the line go under More", below: true,
                    control: AnyView(OrderList(on: bind(\.bar), off: bind(\.more), line: "Under More", least: 1, most: 5, name: \.rawValue, icon: \.icon))),
            pick(.tabs, "Open the app on", about: "Automatic is Chat, or Bridge while there is no account", [nil] + AppModel.Tab.allCases.map(Optional.some), { $0?.rawValue ?? "Automatic" }, \.start),
            sw(.tabs, "Names under the icons", \.labels),

            sw(.files, "Show folders as a grid", \.grid),
            Setting(page: .files, title: "What each file shows", about: "Under its name, in this order", below: true,
                    control: AnyView(OrderList(on: bind(\.details), off: bind(\.detailsOff), line: "Not shown", name: \.title, icon: \.icon))),
            Setting(page: .files, title: "Quick views above the list", below: true,
                    control: AnyView(OrderList(on: bind(\.looks), off: bind(\.looksOff), line: "Not shown", name: \.title, icon: \.icon))),
            sw(.files, "Folders first", \.foldersFirst),
            sw(.files, "Endings of file names", about: "“notes.md”, or only “notes”", \.endings),
            sw(.files, "Hidden files", about: "Names that start with a dot", \.hidden),

            sw(.marks, "Colour files and folders agents are busy with", \.marks),
            tint(.marks, "Being worked on now", [.blue, .iris, .green, .amber, .red], \.working),
            tint(.marks, "Waiting for your yes", [.amber, .iris, .blue, .green, .red], \.waiting),
            tint(.marks, "Just changed", [.green, .iris, .blue, .amber, .red], \.fresh),
            pick(.marks, "“Just changed” lasts", [10, 60, 240, 1440], { $0 < 60 ? "\($0) minutes" : $0 == 60 ? "1 hour" : $0 < 1440 ? "\($0 / 60) hours" : "1 day" }, \.freshMinutes),
            sw(.marks, "Mark the folders above too", about: "So you see it from the top, and can follow it down", \.marksUp),

            pick(.review, "Group by", Review.Grouping.allCases, \.title, \.grouping),
            sw(.review, "After a decision, go to the next", \.next),
            sw(.review, "Timeline of the last weeks", \.timeline),
            pick(.review, "Ask for Face ID", about: "When you approve a change. Rules and new computers always ask.", [0, 5, 15], { $0 == 0 ? "Every time" : "Every \($0) minutes" }, \.faceMinutes),

            sw(.chat, "Show its thinking", \.thinking),
            sw(.chat, "Tokens and cost under each reply", \.costs),
            Setting(page: .usage, title: "Limit for a month", about: "For the Claude API key. Chats stop there.",
                    control: AnyView(Steps(title: "Limit for a month", range: 0...500, step: 5, name: { $0 == 0 ? "None" : "$\($0)" }, on: bind(\.budget)))),

            Setting(page: .agents, title: "Pause all agents", about: "Stops every request at once. What you do yourself is not affected.",
                    control: AnyView(Switch(title: "Pause all agents", on: Binding(get: { app.gateState.paused }, set: { on in Task { await app.act { try await $0.setPaused(on); return nil } } })))),
            pick(.agents, "New computers start as", Mode.allCases, \.title, \.newMode),
            pick(.agents, "New places start as", [Permission.off, .read, .readWrite], { $0 == .off ? "Off" : $0 == .read ? "Read" : "Ask" }, \.newPermission),

            pick(.swipes, "Swipe right", PrefValues.SwipeRight.allCases, \.title, \.swipeRight),
            sw(.swipes, "Swipe left opens the right side", \.swipeLeft),
            sw(.swipes, "Swipe along the tabs to change tab", \.swipeTabs),

            size("Editor text", 9...24, \.editorText),
            Setting(page: .text, title: "Terminal text", control: AnyView(Steps(title: "Terminal text", range: 8...22, step: 1, name: { "\($0) pt" },
                    on: Binding(get: { app.prefs.v.terminalText }, set: { app.prefs.v.terminalText = $0; if app.linux.state == .running { app.linux.setText($0) } })))),
        ]
    }
}
extension FileDetail {
    var icon: String {
        switch self {
        case .size: "internaldrive"; case .changed: "clock"; case .created: "calendar"; case .kind: "doc"; case .access: "shield"; case .by: "sparkles"; case .ending: "textformat"
        }
    }
}

private struct Switch: View {
    var title: String
    @Binding var on: Bool
    var body: some View { Toggle(LocalizedStringKey(title), isOn: $on).labelsHidden().tint(C.accent) }
}
private struct Choice<T: Hashable>: View {
    var title: String
    var all: [T]
    var name: (T) -> String
    @Binding var on: T
    var body: some View {
        Menu {
            ForEach(all, id: \.self) { v in Button { on = v } label: { if v == on { Label(name(v), systemImage: "checkmark") } else { Text(name(v)) } } }
        } label: { Chip(title: name(on), icon: nil, menu: true) }
            .accessibilityLabel("\(title): \(name(on))")
    }
}
private struct Tints: View {
    var title: String
    var all: [Tint]
    @Binding var on: Tint
    var body: some View {
        HStack(spacing: 2) {
            ForEach(all, id: \.self) { t in
                Button { on = t } label: {
                    Circle().fill(t.color).frame(width: 22, height: 22)
                        .overlay { if t == on { Circle().stroke(C.ink, lineWidth: 2).frame(width: 30, height: 30) } }
                        .frame(width: 36, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("\(title): \(t.title)").accessibilityAddTraits(t == on ? .isSelected : [])
            }
        }
    }
}
private struct Steps: View {
    var title: String
    var range: ClosedRange<Int>
    var step: Int
    var name: (Int) -> String
    @Binding var on: Int
    var body: some View {
        HStack(spacing: 0) {
            side("minus", "Less", on > range.lowerBound) { on = max(range.lowerBound, on - step) }
            Text(name(on)).font(.footnote.weight(.semibold)).foregroundStyle(C.ink).frame(minWidth: 52)
            side("plus", "More", on < range.upperBound) { on = min(range.upperBound, on + step) }
        }
        .background(C.raised, in: Capsule())
    }
    private func side(_ icon: String, _ label: String, _ can: Bool, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) { Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(can ? C.ink : C.faint).frame(width: 40, height: 36).contentShape(Rectangle()) }
            .buttonStyle(.plain).disabled(!can).accessibilityLabel("\(title), \(label)")
    }
}

/// A list to drag into order. What is below the line is left out, or goes elsewhere.
private struct OrderList<T: Hashable>: View {
    @Binding var on: [T]
    @Binding var off: [T]
    var line: String
    var least = 0
    var most = 99
    var name: KeyPath<T, String>
    var icon: KeyPath<T, String>
    private enum Slot: Hashable { case item(T), line }

    var body: some View {
        let all = on.map(Slot.item) + [.line] + off.map(Slot.item)
        List {
            ForEach(all, id: \.self) { s in
                Group {
                    switch s {
                    case .item(let t):
                        HStack(spacing: 12) {
                            Image(systemName: t[keyPath: icon]).font(.footnote).foregroundStyle(on.contains(t) ? C.accent : C.faint).frame(width: 24)
                            Text(t[keyPath: name]).font(.subheadline).foregroundStyle(on.contains(t) ? C.ink : C.faint)
                        }
                    case .line: Text(line).font(.caption.weight(.semibold)).foregroundStyle(C.faint)
                    }
                }
                .moveDisabled(s == .line)
                .listRowBackground(s == .line ? C.raised : C.field)
                .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 8))
            }
            .onMove { from, to in
                var new = all
                new.move(fromOffsets: from, toOffset: to)
                let cut = new.firstIndex(of: .line)!
                func items(_ s: ArraySlice<Slot>) -> [T] { s.compactMap { if case .item(let t) = $0 { return t }; return nil } }
                var a = items(new[..<cut]), b = items(new[cut...])
                while a.count > most { b.insert(a.removeLast(), at: 0) }
                if a.count >= least { withAnimation { on = a; off = b } }
            }
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 42)
        .environment(\.editMode, .constant(.active))
        .scrollDisabled(true)
        .frame(height: CGFloat(all.count) * 42)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// What the colours look like, as they are set now.
private struct MarksSample: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array([("Drafts", Heat(kind: .working, who: "Claude Code")), ("Notes", Heat(kind: .waiting, who: "Codex", count: 3)), ("Photos", Heat(kind: .fresh, who: "Claude Code"))].enumerated()), id: \.offset) { i, x in
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill").foregroundStyle(app.prefs.color(x.1.kind).color).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) { Text(x.0).font(.subheadline).foregroundStyle(C.ink); Text(x.1.words).font(.caption).foregroundStyle(C.faint) }
                    Spacer()
                    HeatMark(heat: x.1)
                }
                .listRow(i, app.prefs, busy: app.prefs.color(x.1.kind))
            }
        }
        .opacity(app.prefs.v.marks ? 1 : 0.35)
    }
}

// MARK: - The Claude plan

/// Chats on the real Claude Code, with the plan signed in to in Linux. An option, off until turned on.
struct PlanCard: View {
    @Environment(AppModel.self) private var app
    @State private var has: (program: Bool, account: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { app.prefs.v.claudeCode }, set: { app.useClaudeCode($0) })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Chat with your Claude plan").font(.subheadline.weight(.semibold)).foregroundStyle(C.ink)
                    Text("Runs Claude Code in Linux on this phone, signed in with your own plan. No API key.").font(.caption).foregroundStyle(C.dim)
                }
            }
            .tint(C.accent).accessibilityIdentifier("use-claude-code")
            if app.prefs.v.claudeCode {
                C.line.frame(height: 1)
                switch app.linux.state {
                case .running:
                    step(has?.program, "Claude Code is in Linux", "Claude Code is not in Linux yet", "Install") { terminal("install-claude\r") }
                    if has?.program ?? false { step(has?.account, "Signed in", "Not signed in yet", "Sign in") { terminal("claude\r") } }
                case .unpacking: HStack(spacing: 8) { ProgressView(); Text(app.linux.step).font(.footnote).foregroundStyle(C.dim) }
                case .off: step(false, "", app.linux.wanted ? "Linux starts with your first message" : "Linux is not set up yet", app.linux.wanted ? "Start now" : "Set it up") {
                    if app.linux.wanted { Task { await app.startLinux() } } else { app.go(.terminal) }
                }
                case .stopped(let why): Text(why).font(.footnote).foregroundStyle(C.bad)
                }
                Text("File-Bridge never sees the sign-in. Claude Code gets no tools here but File-Bridge's own, so your rules, approvals and undo apply. Pick Opus, Sonnet or Haiku under Claude Code in the chat's model list. The first message takes a few seconds longer.")
                    .font(.caption).foregroundStyle(C.faint)
            }
        }
        .card()
        .task(id: "\(app.linux.state) \(app.prefs.v.claudeCode) \(app.page)") {
            guard app.linux.state == .running, app.prefs.v.claudeCode else { return }
            has = (await app.linux.exists(ClaudeCode.program), await app.linux.exists(ClaudeCode.signIn))
        }
    }
    private func terminal(_ line: String) { app.go(.terminal); app.linux.type(line) }
    private func step(_ done: Bool?, _ yes: String, _ no: String, _ button: String, _ tap: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            if let done {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.footnote).foregroundStyle(done ? C.ok : C.wait)
                Text(done ? yes : no).font(.footnote).foregroundStyle(C.ink)
                Spacer()
                if !done { Button(button, action: tap).font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 36) }
            } else { ProgressView().controlSize(.small) }
        }
    }
}

// MARK: - Usage

private struct UsagePage: View {
    @Environment(AppModel.self) private var app
    private struct Row: Identifiable { var id: String; var title: String; var read = 0, written = 0, replies = 0; var cost: Double? }
    @State private var picked: Int?
    private static let days = 28

    var body: some View {
        let all = app.sessions.flatMap(\.messages).filter { $0.usage != nil }
        let c = Calendar.current, today = c.startOfDay(for: Date())
        let costs = all.reduce(into: [Int: Double]()) { sum, m in
            let ago = c.dateComponents([.day], from: c.startOfDay(for: m.time), to: today).day ?? 999
            if ago < Self.days, let p = Price.of(m) { sum[Self.days - 1 - ago, default: 0] += p }
        }
        let top = max(costs.values.max() ?? 0, 0.01)
        VStack(alignment: .leading, spacing: 0) {
            PlanMeters()
            MonthMeter()
            if !costs.isEmpty {
                Heading(text: "Cost by day, last four weeks")
                Text(picked.map { "\(day($0, today)): \(UsageSide.money(costs[$0] ?? 0))" } ?? "\(UsageSide.money(costs.values.reduce(0, +))) in all. Tap a bar for its day.").font(.footnote).foregroundStyle(C.dim).padding(.bottom, 8)
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<Self.days, id: \.self) { i in
                        let v = costs[i] ?? 0
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 3).fill(v == 0 ? C.raised : C.accent.opacity(picked == nil || picked == i ? 1 : 0.4)).frame(height: v == 0 ? 2 : max(4, 70 * v / top))
                        }
                        .frame(maxWidth: .infinity).frame(height: 74).contentShape(Rectangle())
                        .onTapGesture { picked = picked == i ? nil : i }
                        .accessibilityLabel("\(day(i, today)): \(UsageSide.money(v))")
                    }
                }
                HStack { Text(day(0, today)); Spacer(); Text("Today") }.font(.caption2).foregroundStyle(C.faint).padding(.top, 4)
            }
            Heading(text: "By model")
            let rows = table(all)
            ForEach(rows) { r in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(r.title).font(.footnote.weight(.medium)).foregroundStyle(C.ink)
                        Text("\(r.replies) \(r.replies == 1 ? "reply" : "replies"), \(UsageSide.tokens(r.read)) read, \(UsageSide.tokens(r.written)) written").font(.caption).foregroundStyle(C.faint)
                    }
                    Spacer()
                    Text(r.cost.map { UsageSide.money($0) } ?? "").font(.footnote).foregroundStyle(C.dim)
                }
                .padding(.vertical, 5)
            }
            Text(rows.isEmpty ? "Nothing used yet." : "Counted from the chats you still have. Costs are worked out from list prices, so the bill can differ a little.").font(.caption).foregroundStyle(C.faint).padding(.vertical, 8)
        }
    }
    private func day(_ i: Int, _ today: Date) -> String {
        (Calendar.current.date(byAdding: .day, value: i - Self.days + 1, to: today) ?? today).formatted(.dateTime.day().month(.abbreviated))
    }
    private func table(_ all: [ChatMessage]) -> [Row] {
        var by: [String: Row] = [:]
        for m in all {
            guard let u = m.usage, let model = m.model else { continue }
            var r = by[model.id] ?? Row(id: model.id, title: model.provider == .claudeCode ? "\(model.title), on your plan" : model.title)
            (r.read, r.written, r.replies) = (r.read + u.input, r.written + u.output, r.replies + 1)
            if let p = Price.of(m) { r.cost = (r.cost ?? 0) + p }
            by[model.id] = r
        }
        return by.values.sorted { ($0.cost ?? 0, $0.replies) > ($1.cost ?? 0, $1.replies) }
    }
}
