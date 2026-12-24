import SwiftUI
import UIKit

// Review: everything agents did, want to do, or were stopped from doing, in one list. A task of sixty
// files is one row until you open it. What waits for a yes from you is always on top.

struct ReviewView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        ReviewList(filter: $app.filter, title: "Review")
    }
}
/// The same list, narrowed to one place, file, chat or agent, on top of where you came from.
struct HistoryView: View {
    @Environment(AppModel.self) private var app
    @State private var filter: Review.Filter
    init(start: Review.Filter) { _filter = State(initialValue: start) }
    private var title: String {
        if let p = filter.path, !p.isEmpty { return Files.name(p) }
        if let p = filter.place { return app.gateState.places.first { $0.id == p }?.name ?? "History" }
        if let s = filter.session { return app.sessions.first { $0.id == s }?.title ?? "History" }
        return filter.agents.first ?? "History"
    }
    var body: some View { ReviewList(filter: $filter, title: title) }
}

struct ReviewList: View {
    @Environment(AppModel.self) private var app
    @Binding var filter: Review.Filter
    var title: String
    @State private var open: Set<String> = []
    @State private var picked: Set<ReviewEntry.Source> = []
    @State private var selecting = false
    @State private var limit = 200

    private enum Line: Identifiable {
        case head(String), group(Review.Group, open: Bool), entry(ReviewEntry, inside: Bool), more(String, Int)
        var id: String {
            switch self {
            case .head(let t): "h\(t)"; case .group(let g, _): "g\(g.id)"; case .entry(let e, _): "e\(e.id)"; case .more(let g, _): "m\(g)"
            }
        }
    }
    private func lines(_ list: [ReviewEntry]) -> [Line] {
        let by = app.prefs.v.grouping
        var out: [Line] = [], section = ""
        func head(_ t: String) { if t != section { section = t; out.append(.head(t)) } }
        if by == .none {
            for e in list.prefix(limit) { head(e.state == .waiting ? "Waiting for you" : Self.day(e.time)); out.append(.entry(e, inside: false)) }
            return out
        }
        for g in Review.groups(list, by: by, titles: app.taskNames) {
            guard out.count < limit else { break }
            if by == .task { head(g.waiting > 0 ? "Waiting for you" : Self.day(g.time)) }
            if by == .task, g.entries.count == 1 { out.append(.entry(g.entries[0], inside: false)); continue }
            var shown = g
            if by == .day { shown.title = Self.day(g.time) }
            let on = open.contains(g.id) != (by == .day)
            out.append(.group(shown, open: on))
            if on {
                let cap = open.contains("all" + g.id) ? 1000 : 40
                out += g.entries.prefix(cap).map { .entry($0, inside: true) }
                if g.entries.count > cap { out.append(.more(g.id, g.entries.count - cap)) }
            }
        }
        return out
    }

    var body: some View {
        let list = app.entries.filter { Review.matches($0, filter, titles: app.taskNames) }, rows = lines(list), n = app.proposals.count
        VStack(spacing: 0) {
            PageTitle(title: title, detail: n == 0 ? "Nothing is waiting" : "\(n) waiting for you", warn: n > 0, trailing: AnyView(menu(list)))
            VStack(spacing: 8) {
                Segments(all: Review.Show.allCases, picked: filter.show, title: \.title) { filter.show = $0; limit = 200; picked = [] }
                SearchField(prompt: "Search files, tasks and changed text", text: $filter.query)
                if app.prefs.v.timeline { Timeline(days: Review.days(app.entries.filter { Review.matches($0, filter, titles: app.taskNames, but: "day") }), picked: $filter.day) }
                chips
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { i, l in
                        switch l {
                        case .head(let t):
                            Text(t).font(.footnote.weight(.semibold)).foregroundStyle(t == "Waiting for you" ? C.wait : C.faint)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 5)
                        case .group(let g, let on): group(g, on).listRow(i, app.prefs, picked: !g.entries.isEmpty && g.entries.allSatisfy { picked.contains($0.id) })
                        case .entry(let e, let inside): entry(e, inside).listRow(i, app.prefs, picked: picked.contains(e.id))
                        case .more(let g, let n): Button("\(n) more") { open.insert("all" + g) }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44)
                        }
                    }
                    if rows.count >= limit { Button("Show older entries") { limit += 300 }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 50) }
                    if list.isEmpty { empty }
                }
                .padding(.bottom, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            if selecting { selection(list) } else { foot(list) }
        }
        .background(C.card)
        .task(id: filter.query) {
            // Looking inside the changes themselves takes a moment longer than names.
            guard filter.query.count > 1 else { filter.textHits = []; return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if !Task.isCancelled { filter.textHits = await app.changes(containing: filter.query) }
        }
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "checklist").font(.system(size: 30)).foregroundStyle(C.faint)
            Text(filter.isOn ? "Nothing matches" : filter.show == .waiting ? "All caught up" : "Nothing here yet").font(.headline).foregroundStyle(C.ink)
            if filter.isOn { Button("Clear the filters") { filter.clear() }.font(.subheadline.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44) }
            else { Text("What agents ask for and do shows up here.").font(.subheadline).foregroundStyle(C.dim) }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 50)
    }
    @ViewBuilder private var chips: some View {
        let words: [(String, () -> Void)] = (filter.day.map { d in [(Self.day(d), { filter.day = nil })] } ?? [])
            + filter.agents.sorted().map { a in (a, { filter.agents.remove(a) }) } + filter.places.sorted().map { p in (p, { filter.places.remove(p) }) }
            + filter.whats.map { w in (w.title, { filter.whats.remove(w) }) }
        if !words.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Array(words.enumerated()), id: \.offset) { _, w in Button { w.1() } label: { Chip(title: w.0, icon: "xmark", on: true) }.buttonStyle(.plain) }
                }
            }
            .scrollIndicators(.hidden)
        }
    }
    private func foot(_ list: [ReviewEntry]) -> some View {
        let c = list.filter(\.isChange), a = c.reduce(0) { $0 + $1.added }, r = c.reduce(0) { $0 + $1.removed }
        return HStack(spacing: 6) {
            Text("\(c.reduce(0) { $0 + $1.files }) files" + (a + r > 0 ? ", +\(a) −\(r) lines" : ""))
            Spacer()
            if let b = app.broken { Label("Log changed at line \(b)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(C.bad) }
            else { Label("\(app.gateState.log.entries.count) logged, intact", systemImage: "checkmark.seal") }
        }
        .font(.caption).foregroundStyle(C.faint).lineLimit(1)
        .padding(.horizontal, 14).frame(height: 34).overlay(alignment: .top) { C.line.frame(height: 1) }
    }

    private func menu(_ list: [ReviewEntry]) -> some View {
        let waits = list.compactMap { e -> UUID? in if case .proposal(let id) = e.id { return id }; return nil }
        return Menu {
            if waits.count > 1 { Button { Task { await app.approve(waits) } } label: { Label("Approve all \(waits.count) shown", systemImage: "faceid") } }
            Button { selecting.toggle(); picked = [] } label: { Label(selecting ? "Stop selecting" : "Select", systemImage: "checkmark.circle") }
            Divider()
            Picker("Group by", selection: Binding(get: { app.prefs.v.grouping }, set: { app.prefs.v.grouping = $0; open = [] })) {
                ForEach(Review.Grouping.allCases, id: \.self) { g in Text(g == .none ? "No groups" : "By \(g.title.lowercased())").tag(g) }
            }
            Divider()
            Button { UIPasteboard.general.string = table(list) } label: { Label("Copy as a table", systemImage: "doc.on.doc") }
            Button { app.settings(.review) } label: { Label("Review settings", systemImage: "gearshape") }
        } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .medium)).foregroundStyle(C.ink).frame(width: 44, height: 44) }
            .accessibilityLabel("Group and more")
    }
    private func table(_ list: [ReviewEntry]) -> String {
        (["time\tagent\ttask\twhat\tstate\tpath\tadded\tremoved"] + list.map { e in
            [e.time.formatted(.iso8601), e.agent, e.task.flatMap { app.taskNames[$0] } ?? "", e.what.title, e.code ?? e.state.title, "\(e.place)/\(e.path)", "\(e.added)", "\(e.removed)"].joined(separator: "\t")
        }).joined(separator: "\n")
    }

    // MARK: Rows

    private func group(_ g: Review.Group, _ on: Bool) -> some View {
        HStack(spacing: 4) {
            Button { if open.remove(g.id) == nil { open.insert(g.id) } } label: {
                Image(systemName: on ? "chevron.down" : "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(C.faint).frame(width: 30, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(on ? "Fold \(g.title)" : "Unfold \(g.title)")
            Button {
                if selecting { toggle(g.entries.map(\.id)) }
                else if let t = g.task { app.push(.task(t)) } else if open.remove(g.id) == nil { open.insert(g.id) }
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.title).font(.subheadline.weight(.semibold)).foregroundStyle(C.ink).lineLimit(1)
                        Text(([g.files > 0 ? "\(g.files) \(g.files == 1 ? "file" : "files")" : "\(g.entries.count) entries"] + (app.prefs.v.grouping == .place ? [] : Array(g.places.prefix(2)))
                              + (app.prefs.v.grouping == .agent ? [] : [g.agent])).joined(separator: "  ·  ")).font(.caption).foregroundStyle(C.faint).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if g.waiting > 0 { Pill(text: "\(g.waiting) waiting", ink: C.wait, back: C.waitSoft) }
                    PlusMinus(added: g.added, removed: g.removed)
                    if g.waiting == 0 { Text(Self.short(g.time)).font(.caption).foregroundStyle(C.faint) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
    private func entry(_ e: ReviewEntry, _ inside: Bool) -> some View {
        Button { if selecting { toggle([e.id]) } else { app.push(.change(e.id)) } } label: {
            HStack(spacing: 10) {
                if selecting { Image(systemName: picked.contains(e.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(picked.contains(e.id) ? C.accent : C.faint) }
                StateIcon(entry: e)
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.files > 1 && e.what != .edited ? "\(e.files) files, \(e.what.title.lowercased())" : e.name).font(.subheadline)
                        .foregroundStyle([.undone, .declined].contains(e.state) ? C.faint : C.ink).strikethrough([.undone, .declined].contains(e.state)).lineLimit(1).truncationMode(.middle)
                    Text(([e.folder] + (inside ? [] : [e.task.flatMap { app.taskNames[$0] } ?? ""])).filter { !$0.isEmpty }.joined(separator: "  ·  ")).font(.caption).foregroundStyle(C.faint).lineLimit(1)
                }
                Spacer(minLength: 4)
                if [.undone, .declined].contains(e.state) { Pill(text: e.state.title, ink: C.dim, back: C.raised) }
                if e.state == .stopped { Pill(text: "Stopped", ink: C.bad, back: C.badSoft) }
                PlusMinus(added: e.added, removed: e.removed)
                Text(Self.short(e.time)).font(.caption).foregroundStyle(C.faint)
            }
            .padding(.leading, inside ? 18 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    private func toggle(_ ids: [ReviewEntry.Source]) { if ids.allSatisfy(picked.contains) { picked.subtract(ids) } else { picked.formUnion(ids) } }

    private func selection(_ list: [ReviewEntry]) -> some View {
        let on = list.filter { picked.contains($0.id) }
        let waits = on.compactMap { e -> UUID? in if case .proposal(let id) = e.id { return id }; return nil }
        let done = Set(on.compactMap { e -> UUID? in if case .change(let id) = e.id, e.state == .saved { return id }; return nil })
        return HStack(spacing: 8) {
            Text("\(on.count) selected").font(.footnote.weight(.semibold)).foregroundStyle(C.ink)
            Spacer()
            if !waits.isEmpty {
                Button("Decline \(waits.count)") { Task { await app.decline(waits); picked = [] } }.foregroundStyle(C.ink)
                Button("Approve \(waits.count)") { Task { await app.approve(waits); picked = [] } }.foregroundStyle(C.accent)
            }
            if !done.isEmpty { Button("Undo \(done.count)") { Task { await app.undo(done); picked = [] } }.foregroundStyle(C.accent) }
            Button("Done") { selecting = false; picked = [] }.foregroundStyle(C.ink)
        }
        .font(.footnote.weight(.semibold)).padding(.horizontal, 14).frame(height: 48).background(C.accentSoft)
    }

    // MARK: Words

    static func day(_ d: Date) -> String {
        let c = Calendar.current
        if c.isDateInToday(d) { return "Today" }
        if c.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
    static func short(_ d: Date) -> String { Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened) : d.formatted(.dateTime.day().month(.abbreviated)) }
    static func icon(_ agent: String) -> String {
        if agent == "You" { return "person" }
        if agent == ProviderID.claudeCode.title || ProviderID.allCases.contains(where: { $0.title == agent }) { return "bubble.left" }
        return agent.hasPrefix("Linux") ? "terminal" : "laptopcomputer"
    }
}

// MARK: - Pieces

struct StateIcon: View {
    var entry: ReviewEntry
    var size: CGFloat = 30
    static func icon(_ w: ReviewEntry.What) -> String {
        switch w {
        case .edited: "pencil"; case .created: "doc.badge.plus"; case .moved: "arrow.turn.down.right"; case .copied: "doc.on.doc"; case .deleted: "trash"
        case .folder: "folder.badge.plus"; case .uploaded: "square.and.arrow.down"; case .handed: "square.and.arrow.up"
        case .read: "eye"; case .searched: "magnifyingglass"; case .rules: "shield"; case .other: "circle.dotted"
        }
    }
    var body: some View {
        let (ink, back): (Color, Color) = switch entry.state {
        case .waiting: (C.wait, C.waitSoft)
        case .stopped: (C.bad, C.badSoft)
        case .saved: (C.dim, C.raised)
        default: (C.faint, C.raised)
        }
        Image(systemName: Self.icon(entry.what)).font(.system(size: size * 0.45, weight: .medium)).foregroundStyle(ink)
            .frame(width: size, height: size).background(back, in: RoundedRectangle(cornerRadius: size * 0.28))
            .accessibilityLabel("\(entry.what.title), \(entry.state.title.lowercased())")
    }
}
struct PlusMinus: View {
    var added: Int
    var removed: Int
    var body: some View {
        HStack(spacing: 5) {
            if added > 0 { Text("+\(added)").foregroundStyle(C.ok) }
            if removed > 0 { Text("−\(removed)").foregroundStyle(C.bad) }
        }
        .font(.monoSmall).lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }
}
/// Two weeks at a glance. A tap on a day shows only that day.
struct Timeline: View {
    var days: [Review.Day]
    @Binding var picked: Date?
    var body: some View {
        let top = CGFloat(max(4, days.map(\.total).max() ?? 0)), high: CGFloat = 34
        func h(_ n: Int) -> CGFloat { n == 0 ? 0 : max(3, CGFloat(n) / top * high) }
        return VStack(spacing: 4) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(days) { d in
                    Button { picked = picked == d.day ? nil : d.day } label: {
                        VStack(spacing: 2) {
                            Spacer(minLength: 0)
                            if d.stopped > 0 { RoundedRectangle(cornerRadius: 1.5).fill(C.bad).frame(height: h(d.stopped)) }
                            if d.waiting > 0 { RoundedRectangle(cornerRadius: 1.5).fill(C.wait).frame(height: h(d.waiting)) }
                            if d.saved > 0 { RoundedRectangle(cornerRadius: 1.5).fill(C.accent.opacity(0.65)).frame(height: h(d.saved)) }
                        }
                        .frame(maxWidth: .infinity).frame(height: high + 8)
                        .background(picked == d.day ? C.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(ReviewList.day(d.day)): \(d.saved) done, \(d.waiting) waiting, \(d.stopped) stopped")
                }
            }
            HStack {
                Text(days.first.map { ReviewList.short($0.day) } ?? "")
                Spacer()
                key(C.accent.opacity(0.65), "Done"); key(C.wait, "Waiting"); key(C.bad, "Stopped")
                Spacer()
                Text("Today")
            }
            .font(.caption2).foregroundStyle(C.faint)
        }
    }
    private func key(_ c: Color, _ t: String) -> some View { HStack(spacing: 3) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 7, height: 7); Text(t) } }
}

// MARK: - One task

struct TaskView: View {
    @Environment(AppModel.self) private var app
    var id: UUID
    @State private var limit = 100

    var body: some View {
        let all = app.entries.filter { $0.task == id }, changes = all.filter(\.isChange), first = all.last
        let waits = changes.compactMap { e -> UUID? in if case .proposal(let id) = e.id { return id }; return nil }
        let saved = Set(changes.compactMap { e -> UUID? in if case .change(let id) = e.id, e.state == .saved { return id }; return nil })
        let looked = all.filter { $0.state == .looked }.count, stopped = all.filter { $0.state == .stopped }
        let group = Review.groups(changes.isEmpty ? all : changes, by: .task, titles: app.taskNames).first
        VStack(spacing: 0) {
            PageTitle(title: group?.title ?? "Task", detail: first?.agent ?? "")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 22) {
                        number(changes.filter { $0.state == .waiting }.reduce(0) { $0 + $1.files }, "waiting", C.wait)
                        number(changes.filter { $0.state == .saved }.reduce(0) { $0 + $1.files }, "changed", C.ink)
                        number(changes.filter { $0.state == .undone }.count, "undone", C.dim)
                        number(changes.filter { $0.state == .declined }.count, "declined", C.dim)
                        number(stopped.count, "stopped", C.bad)
                        number(looked, "looked at", C.ink)
                    }
                    .padding(.horizontal, 16).padding(.top, 6)
                    if let first, let last = all.first {
                        Text(first.time.formatted(date: .abbreviated, time: .shortened) + (last.time.timeIntervalSince(first.time) > 60 ? " to " + last.time.formatted(date: .omitted, time: .shortened) : ""))
                            .font(.footnote).foregroundStyle(C.faint).padding(.horizontal, 16).padding(.top, 6)
                    }
                    files(changes)
                    if !stopped.isEmpty { Heading(text: "Stopped by your rules", color: C.bad).padding(.horizontal, 16); files(stopped) }
                    if looked > 0 { Button("Everything it looked at") { app.history { ($0.show, $0.task) = (.all, id) } }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).padding(.horizontal, 16).frame(minHeight: 48) }
                }
                .padding(.bottom, 20)
            }
            if !waits.isEmpty {
                HStack(spacing: 10) {
                    Button(waits.count > 1 ? "Decline all" : "Decline") { Task { await app.decline(waits) } }.buttonStyle(QuietButton())
                    Button { Task { await app.approve(waits) } } label: { Label(waits.count > 1 ? "Approve all \(waits.count)" : "Approve", systemImage: "faceid") }.buttonStyle(PrimaryButton())
                }
                .disabled(app.approving).padding(12).background(C.side)
            } else if !saved.isEmpty {
                Button { Task { await app.undo(saved) } } label: { Label(saved.count > 1 ? "Undo all \(saved.count) changes" : "Undo this change", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(QuietButton()).padding(12).background(C.side)
            }
        }
        .background(C.card)
    }
    @ViewBuilder private func number(_ n: Int, _ t: String, _ c: Color) -> some View {
        if n > 0 {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(n)").font(.title2.weight(.semibold)).foregroundStyle(c)
                Text(t).font(.caption).foregroundStyle(C.faint)
            }
        }
    }
    /// By folder. When nearly every file has a folder of its own, the folder goes under the name instead.
    @ViewBuilder private func files(_ list: [ReviewEntry]) -> some View {
        let shown = Array(list.prefix(limit)), folders = shown.reduce(into: [String]()) { if !$0.contains($1.folder) { $0.append($1.folder) } }
        let flat = folders.count > 3 && folders.count * 2 > shown.count
        ForEach(flat ? [""] : folders, id: \.self) { f in
            if !flat { Heading(text: f.isEmpty ? "Other" : f).padding(.horizontal, 16) }
            ForEach(Array(shown.filter { flat || $0.folder == f }.enumerated()), id: \.element.id) { i, e in
                Button { app.push(.change(e.id)) } label: {
                    HStack(spacing: 10) {
                        StateIcon(entry: e, size: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.name).font(.subheadline).foregroundStyle([.undone, .declined].contains(e.state) ? C.faint : C.ink).lineLimit(1)
                            if flat { Text(e.folder).font(.caption).foregroundStyle(C.faint).lineLimit(1).truncationMode(.head) }
                        }
                        Spacer()
                        if [.undone, .declined].contains(e.state) { Pill(text: e.state.title, ink: C.dim, back: C.raised) }
                        PlusMinus(added: e.added, removed: e.removed)
                    }
                    .listRow(i, app.prefs)
                }
                .buttonStyle(.plain)
            }
        }
        if list.count > limit { Button("\(list.count - limit) more") { limit += 300 }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).padding(.horizontal, 16).frame(minHeight: 48) }
    }
}

// MARK: - One change

struct ChangeView: View {
    @Environment(AppModel.self) private var app
    var id: ReviewEntry.Source
    @State private var note = ""
    @State private var lines: [DiffLine]?
    @State private var loaded = false
    @State private var whole = false

    private var entry: ReviewEntry? { app.entries.first { $0.id == id } }
    private var proposal: Proposal? { if case .proposal(let p) = id { return app.proposals.first { $0.id == p } }; return nil }

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: entry?.name ?? "Change", detail: entry?.folder ?? "", trailing: AnyView(menu))
            if let e = entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            StateIcon(entry: e, size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(e.what.title) by \(e.agent)").font(.subheadline.weight(.medium)).foregroundStyle(C.ink)
                                Text(e.time.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(C.faint)
                            }
                            Spacer()
                            if e.state != .saved, e.state != .looked, e.state != .note {
                                Pill(text: e.state.title, ink: e.state == .waiting ? C.wait : e.state == .stopped ? C.bad : C.dim, back: e.state == .waiting ? C.waitSoft : e.state == .stopped ? C.badSoft : C.raised)
                            }
                            PlusMinus(added: e.added, removed: e.removed)
                        }
                        if !e.note.isEmpty { Text(e.note).font(.subheadline).foregroundStyle(C.dim).padding(.leading, 10).overlay(alignment: .leading) { C.line.frame(width: 3) } }
                        if let to = e.to { Label(to, systemImage: "arrow.right").font(.monoSmall).foregroundStyle(C.dim) }
                        task(e)
                        if let p = proposal { ProposalBody(proposal: p, limit: 1500) } else { past(e) }
                    }
                    .padding(14)
                }
                .scrollDismissesKeyboard(.interactively)
                foot(e)
            } else {
                Text("This is no longer waiting.").font(.subheadline).foregroundStyle(C.dim).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(C.card)
        .task(id: whole) {
            if case .change(let c) = id { lines = await app.difference(c, whole: whole); loaded = true }
        }
    }

    @ViewBuilder private func task(_ e: ReviewEntry) -> some View {
        let mates = e.task.map { t in app.entries.filter { $0.task == t && $0.isChange }.count } ?? 0
        if let t = e.task, mates > 1, app.stack.dropLast().last != .task(t) {
            Button { app.push(.task(t)) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.stack").font(.footnote).foregroundStyle(C.faint)
                    Text(app.taskNames[t].flatMap { $0.isEmpty ? nil : $0 } ?? "The whole task").font(.footnote).foregroundStyle(C.ink).lineLimit(1)
                    Spacer()
                    Text("\(mates) changes").font(.caption).foregroundStyle(C.faint)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(C.faint)
                }
                .padding(.horizontal, 12).frame(minHeight: 40).background(C.field, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
    @ViewBuilder private func past(_ e: ReviewEntry) -> some View {
        switch e.state {
        case .saved, .undone:
            if let l = lines {
                if l.isEmpty { Text("The text did not change.").font(.footnote).foregroundStyle(C.faint) } else {
                    Button { whole.toggle() } label: { Chip(title: "Whole file", icon: nil, on: whole) }.buttonStyle(.plain)
                    DiffView(lines: l, limit: 3000)
                }
            } else if loaded { Text(e.files > 1 ? "\(e.files) files." : "There is no text to compare.").font(.footnote).foregroundStyle(C.faint) }
            else { ProgressView().frame(maxWidth: .infinity).padding(20) }
        case .stopped:
            Text(Self.why(e.code)).font(.subheadline).foregroundStyle(C.dim)
            if let c = e.code { Text("The agent was told \(c)").font(.monoSmall).foregroundStyle(C.faint) }
        case .looked: Text("Nothing was changed. Private values in it stayed hidden.").font(.subheadline).foregroundStyle(C.dim)
        case .declined: Text("You said no, so nothing was changed.").font(.subheadline).foregroundStyle(C.dim)
        case .waiting, .note: EmptyView()
        }
    }
    static func why(_ code: String?) -> String {
        switch code.flatMap(GateError.Code.init(rawValue:)) {
        case .excluded: "Your rules block this path, so the agent got an error and no content."
        case .notAllowed: "This path is not in the list your rules allow."
        case .readOnly: "This place is read only for agents, so nothing was changed."
        case .deleteOff: "Deleting is turned off for this place."
        case .paused: "Agents were paused at the time."
        case .planMode: "The agent was in Plan mode, which changes nothing."
        case .pathEscape, .symlink: "The path led out of the place, so it was refused."
        case .notFound, .unknownPlace: "There was nothing with that name."
        case .editMismatch, .conflict, .badArguments, .exists: "The request did not fit the file as it was, so nothing was changed."
        default: "This was refused, so nothing was changed."
        }
    }

    @ViewBuilder private func foot(_ e: ReviewEntry) -> some View {
        if let p = proposal {
            VStack(spacing: 8) {
                TextField("Say what to do instead (optional)", text: $note, axis: .vertical).font(.subheadline).lineLimit(1...3).padding(10)
                    .background(C.field, in: RoundedRectangle(cornerRadius: 10))
                HStack(spacing: 10) {
                    Button("Decline") { Task { let n = next(e); await app.decline(p, note: note); move(n) } }.buttonStyle(QuietButton())
                    Button { Task { let n = next(e); await app.approve(p); if proposal == nil { move(n) } } } label: { Label(ProposalBody.approve(p, app.leftOut[p.id]), systemImage: "faceid") }
                        .buttonStyle(PrimaryButton()).disabled(p.total > 0 && app.leftOut[p.id]?.count == p.total)
                }
                .disabled(app.approving)
            }
            .padding(12).background(C.side)
        } else if e.state == .saved, case .change(let c) = id {
            Button { Task { await app.undo([c]) } } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.buttonStyle(QuietButton()).padding(12).background(C.side)
        } else if e.state == .stopped, let p = e.placeID {
            Button { app.push(.place(p)) } label: { Label("Change the rules", systemImage: "shield") }.buttonStyle(QuietButton()).padding(12).background(C.side)
        }
    }
    /// The next change that waits: first in the same task, then anywhere.
    private func next(_ e: ReviewEntry) -> ReviewEntry.Source? {
        let w = app.entries.filter { $0.state == .waiting && $0.id != e.id }
        return (w.first { $0.task == e.task } ?? w.first)?.id
    }
    private func move(_ n: ReviewEntry.Source?) {
        if app.prefs.v.next, let n, app.entries.contains(where: { $0.id == n }) { app.replace(.change(n)) } else { withAnimation(.nav) { app.back() } }
    }

    private var menu: some View {
        Menu {
            if let e = entry, let p = e.placeID, !e.path.isEmpty {
                Button { app.push(.file(place: p, path: now(e))) } label: { Label("Open the file", systemImage: "doc.text") }
                Button { app.history { ($0.place, $0.path) = (p, e.path) } } label: { Label("Everything on this file", systemImage: "clock.arrow.circlepath") }
            }
            if let e = entry {
                Button { app.history { ($0.show, $0.agents) = (.all, [e.agent]) } } label: { Label("Only \(e.agent)", systemImage: ReviewList.icon(e.agent)) }
                if e.isChange {
                    Divider()
                    Button { Task { await app.undo(await app.changes(since: e.time)) } } label: { Label("Undo this and all agents' changes after it", systemImage: "arrow.uturn.backward.circle") }
                }
                if case .line(let n) = e.id { Button { Task { await app.act { try await $0.forgetName(n); return nil } } } label: { Label("Forget this file name", systemImage: "eye.slash") } }
            }
        } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .medium)).foregroundStyle(C.ink).frame(width: 44, height: 44) }
            .accessibilityLabel("More")
    }
    private func now(_ e: ReviewEntry) -> String {
        if case .change(let c) = e.id, let s = app.gateState.snapshots.first(where: { $0.id == c })?.now { return s.path }
        return e.path
    }
}

/// What a waiting change would do: its reasons, then the text or the list of files. In Review and in the chat.
struct ProposalBody: View {
    @Environment(AppModel.self) private var app
    var proposal: Proposal
    var limit = 200
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(proposal.reasons, id: \.self) { r in
                    Label(r.text, systemImage: r == .suspicious ? "exclamationmark.triangle.fill" : "hand.raised")
                        .font(.caption.weight(.medium)).foregroundStyle([.suspicious, .delete, .holdsPrivate, .unhides].contains(r) ? C.bad : C.wait)
                }
            }
            if !proposal.lines.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(proposal.lines.prefix(limit).enumerated()), id: \.offset) { _, l in
                        Text(l).font(.monoSmall).foregroundStyle(C.dim).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if proposal.lines.count > limit { Text("\(proposal.lines.count - limit) more").font(.caption).foregroundStyle(C.faint) }
                }
                .padding(10).background(C.field, in: RoundedRectangle(cornerRadius: 10))
            }
            if !proposal.diff.isEmpty {
                let parts = proposal.total > 1 ? proposal.parts : []
                DiffView(lines: proposal.diff, limit: limit, parts: parts, out: app.leftOut[proposal.id] ?? [], toggle: parts.isEmpty ? nil : { n in
                    var s = app.leftOut[proposal.id] ?? []
                    if s.remove(n) == nil { s.insert(n) }
                    app.leftOut[proposal.id] = s
                })
            } else if proposal.lines.isEmpty { Text("This file is not text, so there is no preview.").font(.footnote).foregroundStyle(C.faint) }
        }
    }
    static func approve(_ p: Proposal, _ out: Set<Int>?) -> String { if let n = out?.count, n > 0 { "Approve \(p.total - n) of \(p.total)" } else { p.kind == .delete ? "Delete" : "Approve" } }
}

/// A change waiting for a yes or no, in the chat that asked for it.
struct ProposalCard: View {
    @Environment(AppModel.self) private var app
    var proposal: Proposal
    @State private var note = ""
    private var count: (added: Int, removed: Int) { Diff.counts(proposal.diff) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { app.push(.change(.proposal(proposal.id))) } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(proposal.kind.verb) \(proposal.path.split(separator: "/").last.map(String.init) ?? proposal.placeName)").font(.headline).foregroundStyle(C.ink)
                        Text("\(proposal.placeName)/\(proposal.path)").font(.monoSmall).foregroundStyle(C.faint).lineLimit(2)
                        if let to = proposal.destination { Text("→ \(to)").font(.monoSmall).foregroundStyle(C.dim).lineLimit(2) }
                    }
                    Spacer()
                    PlusMinus(added: count.added, removed: count.removed)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !proposal.note.isEmpty { Text(proposal.note).font(.subheadline).foregroundStyle(C.dim) }
            ProposalBody(proposal: proposal, limit: 40)
            TextField("Say what to do instead (optional)", text: $note, axis: .vertical)
                .font(.subheadline).lineLimit(1...3).padding(10)
                .background(C.field, in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 10) {
                Button("Decline") { Task { await app.decline(proposal, note: note) } }.buttonStyle(QuietButton())
                Button { Task { await app.approve(proposal) } } label: { Label(ProposalBody.approve(proposal, app.leftOut[proposal.id]), systemImage: "faceid") }
                    .buttonStyle(PrimaryButton()).disabled(proposal.total > 0 && app.leftOut[proposal.id]?.count == proposal.total)
            }
            .disabled(app.approving)
        }
        .card()
    }
}
