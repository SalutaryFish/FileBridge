import SwiftUI
import UIKit

/// Where to look: chats, places or filters, whichever belongs to the tab.
struct LeftSide: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        switch app.tab {
        case .chat: ChatsSide()
        case .review: FiltersSide()
        default: PlacesSide()
        }
    }
}
/// What is in front of you: this chat, or this file or folder.
struct RightSide: View {
    @Environment(AppModel.self) private var app
    var body: some View { if app.tab == .chat, app.stack.isEmpty { UsageSide() } else { DetailsSide() } }
}
struct SideTitle<V: View>: View {
    var text: String
    @ViewBuilder var trailing: V
    var body: some View {
        HStack {
            Text(text).font(.title3.weight(.semibold)).foregroundStyle(C.ink)
            Spacer()
            trailing
        }
        .padding(.leading, 16).padding(.trailing, 4).frame(height: 52)
    }
}

// MARK: - Chats

struct ChatsSide: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""

    private var found: [ChatSession] {
        app.sessions.filter { s in
            !s.messages.isEmpty && (search.isEmpty || s.title.localizedCaseInsensitiveContains(search)
                || s.messages.contains { $0.text.localizedCaseInsensitiveContains(search) })
        }
    }
    private static let groups = ["Pinned", "Today", "Yesterday", "This week", "This month", "Older"]
    private func group(_ s: ChatSession) -> String {
        if s.pinned == true { return "Pinned" }
        let c = Calendar.current, days = c.dateComponents([.day], from: c.startOfDay(for: s.updated), to: c.startOfDay(for: Date())).day ?? 0
        return days <= 0 ? "Today" : days == 1 ? "Yesterday" : days < 7 ? "This week" : days < 31 ? "This month" : "Older"
    }

    var body: some View {
        let by = Dictionary(grouping: found, by: group)
        VStack(alignment: .leading, spacing: 0) {
            SideTitle(text: "Chats") { IconButton(icon: "square.and.pencil", label: "New chat") { withAnimation(.nav) { _ = app.newChat() } } }
            SearchField(prompt: "Search chats", text: $search).padding(.horizontal, 12).padding(.bottom, 4)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Self.groups.filter { by[$0] != nil }, id: \.self) { g in
                        Text(g).font(.caption.weight(.semibold)).foregroundStyle(C.faint).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4)
                        ForEach(by[g] ?? []) { row($0) }
                    }
                    if found.isEmpty {
                        Text(search.isEmpty ? "Your chats will be listed here." : "No chat mentions that.").font(.subheadline).foregroundStyle(C.faint).padding(16)
                    }
                }
                .padding(.bottom, 16)
            }
        }
    }
    private func row(_ s: ChatSession) -> some View {
        let run = app.live[s.id]
        return HStack(spacing: 0) {
            Button { withAnimation(.nav) { app.open(s.id) } } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.title).font(.subheadline).foregroundStyle(C.ink).lineLimit(1)
                    Text(run.map { $0.waiting != nil ? "Waiting for you" : $0.status } ?? app.prefs.date(s.updated))
                        .font(.caption).lineLimit(1).foregroundStyle(run == nil ? C.faint : run?.waiting != nil ? C.wait : C.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { ChatMenu(chat: s) } label: { Image(systemName: "ellipsis").font(.footnote).foregroundStyle(C.faint).frame(width: 40, height: 44) }
                .accessibilityLabel("More for \(s.title)")
        }
        .padding(.leading, 12).padding(.vertical, 3)
        .background(s.id == app.currentID ? C.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 4)
    }
}
struct ChatMenu: View {
    @Environment(AppModel.self) private var app
    var chat: ChatSession
    var rename: (() -> Void)?
    var body: some View {
        if let rename { Button { rename() } label: { Label("Rename", systemImage: "pencil") } }
        Button { app.pin(chat.id) } label: { Label(chat.pinned == true ? "Unpin" : "Pin to the top", systemImage: "pin") }
        Button { if app.tab != .chat { app.open(chat.id) }; app.history { $0.show = .changes; $0.session = chat.id } } label: { Label("What it changed", systemImage: "checklist") }
        Button { UIPasteboard.general.string = chat.messages.filter { $0.role != .tool && !$0.text.isEmpty }.map { ($0.role == .user ? "You: " : "Agent: ") + $0.text }.joined(separator: "\n\n") } label: {
            Label("Copy the whole chat", systemImage: "doc.on.doc")
        }
        Divider()
        Button { Task { await app.delete(chat.id) } } label: { Label("Delete this chat", systemImage: "trash") }
    }
}

// MARK: - Usage of a chat

struct UsageSide: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let s = app.current, replies = (s?.messages ?? []).filter { $0.usage != nil }
        VStack(spacing: 0) {
            SideTitle(text: "Usage") { IconButton(icon: "xmark", label: "Close") { withAnimation(.nav) { app.right = 0 } } }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let u = replies.last?.usage {
                        Heading(text: "Memory of this chat")
                        Text(Self.tokens(u.input + u.output)).font(.title2.weight(.semibold)).foregroundStyle(C.ink)
                        if let all = s?.model?.contextSize, all > 0 {
                            Text("of \(Self.tokens(all)) the model can hold").font(.footnote).foregroundStyle(C.faint).padding(.bottom, 6)
                            Meter(part: Double(u.input + u.output) / Double(all), color: Double(u.input + u.output) / Double(all) > 0.8 ? C.wait : C.accent)
                        }
                    }
                    Heading(text: "This chat")
                    let read = replies.reduce(0) { $0 + $1.usage!.input }, cached = replies.reduce(0) { $0 + ($1.usage!.cached ?? 0) }
                    Fact(name: "Replies", value: "\(replies.count)")
                    Fact(name: "Read", value: Self.tokens(read) + (cached > 0 ? ", \(Int(Double(cached) / Double(max(read, 1)) * 100))% from cache" : ""))
                    Fact(name: "Written", value: Self.tokens(replies.reduce(0) { $0 + $1.usage!.output }))
                    let cost = replies.compactMap(Price.of)
                    if !cost.isEmpty { Fact(name: "Cost", value: "about " + Self.money(cost.reduce(0, +))) }
                    PlanMeters()
                    if s?.model?.provider != .claudeCode, app.monthCost > 0 || app.prefs.v.budget > 0 { MonthMeter() }
                    files(s)
                    Button("All usage and limits") { app.settings(.usage) }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44)
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
        }
    }
    @ViewBuilder private func files(_ s: ChatSession?) -> some View {
        let changed = app.entries.filter { $0.session == s?.id && $0.isChange }
        if !changed.isEmpty {
            Heading(text: "What it changed")
            ForEach(changed.prefix(8)) { e in
                Button { app.push(.change(e.id)) } label: {
                    HStack(spacing: 8) {
                        StateIcon(entry: e, size: 24)
                        Text(e.name).font(.footnote).foregroundStyle(C.ink).lineLimit(1)
                        Spacer()
                        PlusMinus(added: e.added, removed: e.removed)
                    }
                    .frame(minHeight: 38).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
    static func tokens(_ n: Int) -> String { n < 1000 ? "\(n)" : n < 1_000_000 ? String(format: n < 10_000 ? "%.1fK" : "%.0fK", Double(n) / 1000) : String(format: "%.1fM", Double(n) / 1e6) }
    static func money(_ d: Double) -> String { d > 0 && d < 0.005 ? "under 1¢" : String(format: "$%.2f", d) }
}
/// The Claude plan's own limits, as Claude Code reports them.
struct PlanMeters: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if app.prefs.v.claudeCode {
            Heading(text: "Your Claude plan")
            if let l = app.limits {
                if let w = l.session { row("This session", w) }
                if let w = l.week { row("This week", w) }
                Text("From Claude Code, \(l.time.formatted(.relative(presentation: .named))).").font(.caption).foregroundStyle(C.faint).padding(.top, 4)
            } else { Text("Shows up after the first reply from Claude Code.").font(.footnote).foregroundStyle(C.faint) }
        }
    }
    private func row(_ t: String, _ w: PlanLimits.Window) -> some View {
        let over = w.resets.map { $0 < Date() } ?? false, used = over ? 0 : w.used
        return VStack(alignment: .leading, spacing: 5) {
            HStack { Text(t).foregroundStyle(C.ink); Spacer(); Text("\(Int((used * 100).rounded()))%").foregroundStyle(C.dim) }.font(.footnote.weight(.medium))
            Meter(part: used, color: used > 0.8 ? C.wait : C.accent)
            if let r = w.resets, !over { Text("Starts over \(r.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(C.faint) }
        }
        .padding(.vertical, 6)
    }
}
struct MonthMeter: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let limit = Double(app.prefs.v.budget), spent = app.monthCost
        Heading(text: "This month, Claude API key")
        HStack { Text("about " + UsageSide.money(spent)).foregroundStyle(C.ink); Spacer(); Text(limit > 0 ? "of $\(app.prefs.v.budget)" : "no limit set").foregroundStyle(C.faint) }
            .font(.footnote.weight(.medium)).padding(.bottom, 5)
        if limit > 0 { Meter(part: spent / limit, color: spent / limit > 0.8 ? C.wait : C.accent) }
    }
}

// MARK: - Filters of Review

struct FiltersSide: View {
    @Environment(AppModel.self) private var app
    @State private var all: Set<String> = []
    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            SideTitle(text: "Filters") {
                if app.filter.isOn { Button("Clear") { app.filter.clear() }.font(.subheadline.weight(.semibold)).foregroundStyle(C.accent).frame(minWidth: 60, minHeight: 44) }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    facet("Who", "agent", \.agent, { $0 }, { ReviewList.icon($0) }, app.filter.agents) { v in flip(&app.filter.agents, v) }
                    facet("Place", "place", \.place, { $0 }, { _ in "folder" }, app.filter.places) { v in flip(&app.filter.places, v) }
                    facet("What", "what", \.what, { $0.title }, { StateIcon.icon($0) }, app.filter.whats) { v in flip(&app.filter.whats, v) }
                }
                .padding(.horizontal, 8).padding(.bottom, 24)
            }
        }
    }
    private func flip<T: Hashable>(_ s: inout Set<T>, _ v: T) { if s.remove(v) == nil { s.insert(v) } }
    @ViewBuilder private func facet<T: Hashable>(_ title: String, _ key: String, _ of: KeyPath<ReviewEntry, T>, _ name: @escaping (T) -> String, _ icon: @escaping (T) -> String,
                                                 _ on: Set<T>, _ tap: @escaping (T) -> Void) -> some View {
        let count = app.entries.reduce(into: [T: Int]()) { if Review.matches($1, app.filter, titles: app.taskNames, but: key) { $0[$1[keyPath: of], default: 0] += 1 } }
        let list = count.filter { !name($0.key).isEmpty }.sorted { a, b in on.contains(a.key) != on.contains(b.key) ? on.contains(a.key) : a.value != b.value ? a.value > b.value : name(a.key) < name(b.key) }
        let shown = all.contains(key) ? list.count : 8
        if !list.isEmpty {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(C.faint).padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 4)
            ForEach(list.prefix(shown), id: \.key) { v, n in
                Button { tap(v) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: icon(v)).font(.footnote).foregroundStyle(on.contains(v) ? C.accent : C.faint).frame(width: 22)
                        Text(name(v)).font(.subheadline).foregroundStyle(on.contains(v) ? C.accent : C.ink).lineLimit(1)
                        Spacer()
                        Text("\(n)").font(.caption).foregroundStyle(C.faint)
                    }
                    .padding(.horizontal, 8).frame(minHeight: 42)
                    .background(on.contains(v) ? C.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on.contains(v) ? .isSelected : [])
            }
            if list.count > shown { Button("\(list.count - shown) more") { all.insert(key) }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).padding(.horizontal, 8).frame(minHeight: 40) }
        }
    }
}

// MARK: - Places

/// Places, and the folders you pinned. With many places, find one by typing.
struct PlacesSide: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""
    var body: some View {
        let places = app.gateState.places.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.source.label.localizedCaseInsensitiveContains(search) }
        let pins = app.prefs.v.pins.filter { p in app.gateState.places.contains { $0.id == p.place } && (search.isEmpty || p.path.localizedCaseInsensitiveContains(search)) }
        VStack(spacing: 0) {
            SideTitle(text: "Places") { IconButton(icon: "folder.badge.plus", label: "Add a place") { app.push(.newPlace) } }
            SearchField(prompt: "Find a place", text: $search).padding(.horizontal, 12).padding(.bottom, 4)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !pins.isEmpty {
                        head("Pinned")
                        ForEach(pins, id: \.self) { p in
                            row(Files.name(p.path).isEmpty ? name(p.place) : Files.name(p.path), "pin", app.heat(p.place, p.path), "") { app.openFolder(p.place, p.path) }
                        }
                    }
                    ForEach([true, false], id: \.self) { apps in
                        let list = places.filter { if case .app = $0.source { return apps }; return !apps }
                        if !list.isEmpty {
                            head(apps ? "Apps" : "Folders")
                            ForEach(list) { p in row(p.name, "folder", app.heat(p.id, ""), Level(p).icon) { app.openFolder(p.id, "") } }
                        }
                    }
                    if places.isEmpty { Text(search.isEmpty ? "Add a folder, and it shows up here." : "No place has that name.").font(.subheadline).foregroundStyle(C.faint).padding(16) }
                }
                .padding(.bottom, 24)
            }
        }
    }
    private func name(_ id: UUID) -> String { app.gateState.places.first { $0.id == id }?.name ?? "" }
    private func head(_ t: String) -> some View { Text(t).font(.caption.weight(.semibold)).foregroundStyle(C.faint).padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 4) }
    private func row(_ t: String, _ icon: String, _ h: Heat?, _ level: String, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.nav) { tap() } } label: {
            HStack(spacing: 11) {
                Image(systemName: icon).font(.subheadline).foregroundStyle(h.map { app.prefs.color($0.kind).color } ?? C.faint).frame(width: 24)
                Text(t).font(.subheadline).foregroundStyle(C.ink).lineLimit(1)
                Spacer()
                if let h { HeatMark(heat: h) }
                if !level.isEmpty { Image(systemName: level).font(.caption).foregroundStyle(C.faint).frame(width: 20) }
            }
            .padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Details of a file or folder

struct DetailsSide: View {
    @Environment(AppModel.self) private var app
    @State private var weight: (files: Int, size: Int, more: Bool)?
    @State private var entry: FileEntry?

    private var spot: (place: UUID, path: String)? {
        switch app.stack.last { case .folder(let p, let s), .file(let p, let s): (p, s); default: nil }
    }
    var body: some View {
        VStack(spacing: 0) {
            SideTitle(text: "Details") { IconButton(icon: "xmark", label: "Close") { withAnimation(.nav) { app.right = 0 } } }
            if let (id, path) = spot, let place = app.gateState.places.first(where: { $0.id == id }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(path.isEmpty ? place.name : Files.name(path)).font(.headline).foregroundStyle(C.ink)
                        if let h = app.heat(id, path) { Text(h.words).font(.footnote.weight(.medium)).foregroundStyle(app.prefs.color(h.kind).color).padding(.top, 2) }
                        Heading(text: "Details")
                        Fact(name: "Where", value: path.isEmpty ? place.source.label : ([place.name] + path.split(separator: "/").dropLast().map(String.init)).joined(separator: "/"))
                        if let e = entry {
                            if e.kind == .file { Fact(name: "Size", value: Int64(e.size).formatted(.byteCount(style: .file))) }
                            Fact(name: "Changed", value: e.modified.formatted(date: .abbreviated, time: .shortened))
                            if let c = e.created { Fact(name: "Created", value: c.formatted(date: .abbreviated, time: .shortened)) }
                        }
                        if let w = weight {
                            Fact(name: "Files inside", value: "\(w.files)\(w.more ? " or more" : "")")
                            Fact(name: "Size of all", value: Int64(w.size).formatted(.byteCount(style: .file)))
                        }
                        Heading(text: "Agents")
                        let may = Level.words(place, path)
                        Label(may.text, systemImage: may.icon).font(.footnote).foregroundStyle(may.blocked ? C.bad : C.ink)
                        Button("Change the rules") { app.push(.place(id)) }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44)
                        did(id, path)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
                .task(id: path) { await look(id, path) }
            } else { Spacer() }
        }
    }
    private func look(_ id: UUID, _ path: String) async {
        (entry, weight) = (nil, nil)
        let above = path.split(separator: "/").dropLast().joined(separator: "/")
        if !path.isEmpty { entry = try? await app.browse(id, above).entries.first { $0.path == path } }
        if entry?.kind != .file { weight = await app.weigh(id, path) }
    }
    @ViewBuilder private func did(_ id: UUID, _ path: String) -> some View {
        let list = app.entries.filter { $0.isChange && Review.matches($0, .init(show: .changes, place: id, path: path), titles: [:]) }
        if !list.isEmpty {
            Heading(text: "What they did here")
            ForEach(list.prefix(5)) { e in
                Button { app.push(.change(e.id)) } label: {
                    HStack(spacing: 8) {
                        StateIcon(entry: e, size: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.name).font(.footnote).foregroundStyle(C.ink).lineLimit(1)
                            Text("\(e.agent), \(app.prefs.date(e.time))").font(.caption).foregroundStyle(C.faint).lineLimit(1)
                        }
                        Spacer()
                    }
                    .frame(minHeight: 42).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if list.count > 5 { Button("All \(list.count)") { app.history { ($0.place, $0.path) = (id, path) } }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44) }
        }
    }
}
