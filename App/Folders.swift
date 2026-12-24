import SwiftUI
import UIKit

// The Files tab: your own look at your places, without switching to the Files app. The agents' rules
// and masks do not apply here, it is your phone. Links are still never followed, and File-Bridge's own
// data stays closed (see Gate.browse). Each folder and file is a screen, so a back swipe walks up.

/// Every place. With many, find one by typing.
struct PlacesView: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""

    var body: some View {
        let all = app.gateState.places
        let list = all.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || $0.source.label.localizedCaseInsensitiveContains(search) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let pins = search.isEmpty ? app.prefs.v.pins.filter { p in all.contains { $0.id == p.place } } : []
        VStack(spacing: 0) {
            PageTitle(title: "Files", detail: all.isEmpty ? "" : "\(all.count) \(all.count == 1 ? "place" : "places")",
                      trailing: AnyView(IconButton(icon: "folder.badge.plus", label: "Add a place") { app.push(.newPlace) }))
            if all.isEmpty { empty } else {
                VStack(spacing: 8) {
                    if all.count > 7 { SearchField(prompt: "Find a place", text: $search) }
                    LookChips(place: nil, path: "")
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if !pins.isEmpty {
                            Heading(text: "Pinned").padding(.horizontal, 14)
                            ForEach(Array(pins.enumerated()), id: \.element) { i, p in pin(i, p) }
                            Heading(text: "Places").padding(.horizontal, 14)
                        }
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, p in row(i, p) }
                        if list.isEmpty { Text("No place has that name.").font(.subheadline).foregroundStyle(C.faint).padding(30) }
                    }
                    .padding(.bottom, 12)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            CarryBar(place: nil, path: "")
        }
        .background(C.card)
    }
    private func row(_ i: Int, _ p: Place) -> some View {
        let h = app.heat(p.id, ""), l = Level(p)
        return Button { app.push(.folder(place: p.id, path: "")) } label: {
            HStack(spacing: 12) {
                Image(systemName: "folder.fill").font(.system(size: 18)).foregroundStyle(h.map { app.prefs.color($0.kind).color } ?? C.accent).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.subheadline.weight(.medium)).foregroundStyle(C.ink).lineLimit(1)
                    Text(h?.words ?? p.source.label).font(.caption).foregroundStyle(h.map { app.prefs.color($0.kind).color } ?? C.faint).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if let h { HeatMark(heat: h) }
                Image(systemName: l.icon).font(.caption).foregroundStyle(C.faint).accessibilityLabel("Agents: \(l.title)")
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(C.faint)
            }
            .listRow(i, app.prefs, busy: h.map { app.prefs.color($0.kind) })
        }
        .buttonStyle(.plain)
    }
    private func pin(_ i: Int, _ p: PrefValues.Pin) -> some View {
        let place = app.gateState.places.first { $0.id == p.place }?.name ?? "", h = app.heat(p.place, p.path)
        return Button { app.openFolder(p.place, p.path) } label: {
            HStack(spacing: 12) {
                Image(systemName: "pin.fill").font(.footnote).foregroundStyle(C.faint).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.path.isEmpty ? place : Files.name(p.path)).font(.subheadline).foregroundStyle(C.ink).lineLimit(1)
                    Text(p.path.isEmpty ? "" : "\(place)/\(p.path)").font(.caption).foregroundStyle(C.faint).lineLimit(1).truncationMode(.head)
                }
                Spacer(minLength: 4)
                if let h { HeatMark(heat: h) }
            }
            .listRow(i, app.prefs, busy: h.map { app.prefs.color($0.kind) })
        }
        .buttonStyle(.plain)
    }
    private var empty: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "folder").font(.system(size: 30)).foregroundStyle(C.faint)
            Text("No folders yet").font(.headline).foregroundStyle(C.ink)
            Text("Add one, and you can browse it here and let agents work in it.").font(.subheadline).foregroundStyle(C.dim).multilineTextAlignment(.center)
            Button { app.push(.newPlace) } label: { Label("Add a place", systemImage: "folder.badge.plus") }.buttonStyle(PrimaryButton()).frame(width: 220)
            Spacer()
        }
        .padding(24).frame(maxWidth: .infinity)
    }
}

/// Quick views of a folder and all under it, in one row that scrolls: recent, largest, duplicates and so on.
struct LookChips: View {
    @Environment(AppModel.self) private var app
    var place: UUID?
    var path: String
    var on: Gate.Look?
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(app.prefs.v.looks, id: \.self) { l in
                    Button {
                        // From one view to the next stays one step from the folder.
                        if on == nil { app.push(.look(l, place: place, path: path)) } else if on == l { app.back() } else { app.replace(.look(l, place: place, path: path)) }
                    } label: { Chip(title: l.title, icon: l.icon, on: on == l) }
                        .buttonStyle(.plain).accessibilityAddTraits(on == l ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}
extension Gate.Look {
    var icon: String {
        switch self {
        case .recent: "clock"; case .largest: "chart.bar"; case .duplicates: "square.on.square"; case .agents: "sparkles"; case .hidden: "key"; case .deleted: "trash"
        }
    }
    var about: String {
        switch self {
        case .recent: "Changed in the last two weeks"; case .largest: "Largest first"; case .duplicates: "The same content more than once"
        case .agents: "Last changed by an agent"; case .hidden: "Holds something like a password or a key"; case .deleted: "Deleted here, with a copy kept"
        }
    }
    var nothing: String {
        switch self {
        case .recent: "Nothing changed here in the last two weeks."; case .largest: "No files here."; case .duplicates: "No two files here are the same."
        case .agents: "No agent has changed anything here."; case .hidden: "Nothing here looks like a password or a key."; case .deleted: "Nothing was deleted here."
        }
    }
}

/// Files picked up with Move, waiting for the folder they go into.
struct CarryBar: View {
    @Environment(AppModel.self) private var app
    var place: UUID?
    var path: String
    var body: some View {
        if let c = app.carrying {
            let here = place == c.place
            HStack(spacing: 14) {
                Text(here ? "Moving \(c.paths.count == 1 ? Files.name(c.paths[0]) : "\(c.paths.count) items")" : place == nil ? "Open the folder to move to" : "Moving works inside one place")
                    .font(.footnote.weight(.semibold)).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Cancel") { app.carrying = nil }.foregroundStyle(C.ink)
                if here {
                    Button("Move here") {
                        app.carrying = nil
                        app.tidy(c.paths.count == 1 ? "Moved \(Files.name(c.paths[0]))." : "Moved \(c.paths.count) items.") { try await $0.ownerMove(c.place, c.paths, into: path) }
                    }
                    .foregroundStyle(C.accent)
                }
            }
            .font(.footnote.weight(.semibold)).padding(.horizontal, 14).frame(height: 48).background(C.accentSoft)
        }
    }
}

// MARK: - A folder

struct FolderView: View {
    @Environment(AppModel.self) private var app
    var place: UUID
    var path: String
    @State private var entries: [FileEntry]?
    @State private var more = false
    @State private var problem: String?
    @State private var search = ""
    @State private var deep = false
    @State private var found: [FileEntry]?
    @State private var kinds: Set<String> = []
    @State private var selecting = false
    @State private var picked: Set<String> = []
    @State private var naming: Naming?
    @State private var name = ""
    @FocusState private var typing: Bool
    private enum Naming: Equatable { case file, folder, rename(String) }

    private var home: Place? { app.gateState.places.first { $0.id == place } }
    private var placeName: String { home?.name ?? "Place" }
    private var shows: Bool { app.page.screen == .folder(place: place, path: path) }

    private var list: [FileEntry] {
        let v = app.prefs.v
        var l = (deep ? found : entries) ?? []
        if !v.hidden { l.removeAll { Files.name($0.path).hasPrefix(".") } }
        if !search.isEmpty, !deep { l.removeAll { !Files.name($0.path).localizedCaseInsensitiveContains(search) } }
        if !kinds.isEmpty { l.removeAll { !kinds.contains(Files.kind($0)) } }
        return Files.sorted(l, v)
    }

    var body: some View {
        let shown = list
        VStack(spacing: 0) {
            PageTitle(title: path.isEmpty ? placeName : Files.name(path), detail: path.isEmpty ? summary(shown) : "\(placeName)/\(path)", trailing: AnyView(buttons))
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    SearchField(prompt: deep ? "Find in all folders below" : "Find in this folder", text: $search)
                    if !search.isEmpty { Button { deep.toggle() } label: { Chip(title: "Below too", icon: "arrow.turn.down.right", on: deep) }.buttonStyle(.plain) }
                }
                LookChips(place: place, path: path)
            }
            .padding(.horizontal, 12).padding(.bottom, 6)
            if naming != nil { nameRow }
            sortRow(shown)
            if let problem { Text(problem).font(.subheadline).foregroundStyle(C.bad).padding(16).frame(maxHeight: .infinity, alignment: .top) }
            else if entries == nil || (deep && found == nil) { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                ScrollView {
                    if app.prefs.v.grid { grid(shown) } else {
                        LazyVStack(spacing: 0) { ForEach(Array(shown.enumerated()), id: \.element.path) { i, e in row(i, e) } }
                    }
                    if shown.isEmpty { nothing }
                    if more { Text("Only the first 5,000 items are shown.").font(.footnote).foregroundStyle(C.faint).padding(12) }
                }
                .scrollDismissesKeyboard(.interactively)
            }
            if selecting { selection(shown) } else { CarryBar(place: place, path: path) }
        }
        .background(C.card)
        // Again when something changed, but only while this folder is the one on screen.
        .task(id: shows ? app.version : -1) { if shows || entries == nil { await load() } }
        .task(id: deep ? search : "") {
            guard deep, !search.isEmpty else { found = nil; deep = false; return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if !Task.isCancelled { found = await app.named(search, place, path) }
        }
    }
    private func load() async {
        do { let r = try await app.browse(place, path); (entries, more, problem) = (r.entries, r.more, nil) }
        catch { problem = AppModel.words(error) }
    }
    private func summary(_ l: [FileEntry]) -> String { home.map { Level.words($0, path).text } ?? "" }

    // MARK: Bars

    private var buttons: some View {
        HStack(spacing: 0) {
            IconButton(icon: "info.circle", label: "Details") { withAnimation(.nav) { app.right = 1 } }
            Menu {
                Button { begin(.file) } label: { Label("New file", systemImage: "doc.badge.plus") }
                Button { begin(.folder) } label: { Label("New folder", systemImage: "folder.badge.plus") }
                Button { selecting.toggle(); picked = [] } label: { Label(selecting ? "Stop selecting" : "Select", systemImage: "checkmark.circle") }
                Divider()
                Button { app.prefs.v.grid.toggle() } label: { Label(app.prefs.v.grid ? "Show as a list" : "Show as a grid", systemImage: app.prefs.v.grid ? "list.bullet" : "square.grid.2x2") }
                Button { app.prefs.v.hidden.toggle() } label: { Label(app.prefs.v.hidden ? "Leave out hidden files" : "Show hidden files", systemImage: app.prefs.v.hidden ? "eye.slash" : "eye") }
                Button { pin(path) } label: { Label(isPinned(path) ? "Unpin this folder" : "Pin this folder", systemImage: "pin") }
                Button { app.settings(.files) } label: { Label("What each file shows", systemImage: "slider.horizontal.3") }
                Divider()
                Button { app.history { ($0.place, $0.path) = (place, path.isEmpty ? nil : path) } } label: { Label("What agents did here", systemImage: "checklist") }
                Button { app.push(.place(place)) } label: { Label("What agents may do", systemImage: "shield") }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .medium)).foregroundStyle(C.ink).frame(width: 44, height: 44) }
                .accessibilityLabel("More")
        }
    }
    private func sortRow(_ l: [FileEntry]) -> some View {
        let v = app.prefs.v, all = Dictionary(grouping: entries ?? [], by: Files.kind).mapValues(\.count)
        return HStack(spacing: 14) {
            Text("\(l.count) \(l.count == 1 ? "item" : "items")").foregroundStyle(C.faint)
            Spacer()
            if all.count > 1 {
                Menu {
                    ForEach(all.keys.sorted(), id: \.self) { k in
                        Button { if kinds.remove(k) == nil { kinds.insert(k) } } label: { if kinds.contains(k) { Label("\(k) (\(all[k]!))", systemImage: "checkmark") } else { Text("\(k) (\(all[k]!))") } }
                    }
                    if !kinds.isEmpty { Divider(); Button("Every kind") { kinds = [] } }
                } label: { HStack(spacing: 4) { Text(kinds.isEmpty ? "Kind" : kinds.count == 1 ? kinds.first! : "\(kinds.count) kinds"); Image(systemName: "chevron.down").font(.caption2) }.foregroundStyle(kinds.isEmpty ? C.dim : C.accent) }
            }
            Menu {
                ForEach(PrefValues.Sort.allCases, id: \.self) { s in
                    Button { if v.sort == s { app.prefs.v.down.toggle() } else { app.prefs.v.sort = s; app.prefs.v.down = s != .name && s != .kind } } label: {
                        if v.sort == s { Label(s.title, systemImage: v.down ? "arrow.down" : "arrow.up") } else { Text(s.title) }
                    }
                }
                Divider()
                Button { app.prefs.v.foldersFirst.toggle() } label: { if v.foldersFirst { Label("Folders first", systemImage: "checkmark") } else { Text("Folders first") } }
            } label: { HStack(spacing: 4) { Text(v.sort.title); Image(systemName: v.down ? "arrow.down" : "arrow.up").font(.caption2) }.foregroundStyle(C.dim) }
                .accessibilityLabel("Sorted by \(v.sort.title)")
        }
        .font(.footnote.weight(.medium)).padding(.horizontal, 14).frame(height: 34)
        .overlay(alignment: .bottom) { C.line.frame(height: 1) }
    }
    private var nothing: some View {
        VStack(spacing: 10) {
            Text(!search.isEmpty || !kinds.isEmpty ? "Nothing here matches." : "This folder is empty.").font(.subheadline).foregroundStyle(C.dim)
            if !search.isEmpty, !deep { Button("Look in the folders below too") { deep = true }.font(.subheadline.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44) }
        }
        .frame(maxWidth: .infinity).padding(40)
    }

    // MARK: Names

    private func begin(_ n: Naming) {
        naming = n
        if case .rename(let p) = n { name = Files.name(p) } else { name = "" }
        typing = true
    }
    private var nameRow: some View {
        HStack(spacing: 8) {
            TextField(naming == .folder ? "Name of the folder" : naming == .file ? "Name, like notes.txt" : "New name", text: $name)
                .font(.subheadline).focused($typing).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit { saveName() }
                .padding(.horizontal, 12).frame(height: 40).background(C.field, in: RoundedRectangle(cornerRadius: 10))
            Button("Cancel") { naming = nil }.foregroundStyle(C.dim)
            Button("Save") { saveName() }.foregroundStyle(C.accent).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8).background(C.accentSoft)
    }
    private func saveName() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard let what = naming, !n.isEmpty else { return }
        let to = path.isEmpty ? n : "\(path)/\(n)"
        naming = nil
        switch what {
        case .file: Task { if await app.own({ try await $0.ownerNewFile(place, to) }) { app.push(.file(place: place, path: to)) } }
        case .folder: Task { await app.own { try await $0.ownerNewFolder(place, to) } }
        case .rename(let from): app.tidy("Renamed to \(n).") { try await $0.ownerMove(place, [from], as: n) }
        }
    }

    // MARK: Rows

    private func open(_ e: FileEntry) {
        if selecting { if picked.remove(e.path) == nil { picked.insert(e.path) }; return }
        switch e.kind {
        case .folder: app.push(.folder(place: place, path: e.path))
        case .file: app.push(.file(place: place, path: e.path))
        case .link: app.notice = "\(Files.name(e.path)) is a link. Links are never followed."
        }
    }
    private func row(_ i: Int, _ e: FileEntry) -> some View {
        let h = app.heat(place, e.path), blocked = home?.blocker(e.path) != nil
        return HStack(spacing: 0) {
            Button { open(e) } label: {
                HStack(spacing: 12) {
                    if selecting { Image(systemName: picked.contains(e.path) ? "checkmark.circle.fill" : "circle").foregroundStyle(picked.contains(e.path) ? C.accent : C.faint) }
                    Image(systemName: Files.icon(e)).font(.system(size: 17)).foregroundStyle(h.map { app.prefs.color($0.kind).color } ?? (e.kind == .folder ? C.accent : C.faint)).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Files.title(e, app.prefs.v)).font(.subheadline).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                        let t = deep ? e.path : details(e)
                        if !t.isEmpty { Text(t).font(.caption).foregroundStyle(C.faint).lineLimit(app.prefs.v.rows == .roomy ? 2 : 1).truncationMode(deep ? .head : .tail) }
                    }
                    Spacer(minLength: 4)
                    if let h { HeatMark(heat: h) }
                    if blocked { Image(systemName: "shield.slash").font(.caption).foregroundStyle(C.faint).accessibilityLabel("Blocked for agents") }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !selecting {
                Menu { actions(e) } label: { Image(systemName: "ellipsis").font(.footnote).foregroundStyle(C.faint).frame(width: 40, height: 44) }
                    .accessibilityLabel("More for \(Files.name(e.path))")
            }
        }
        .listRow(i, app.prefs, busy: h.map { app.prefs.color($0.kind) }, picked: picked.contains(e.path))
        .contextMenu { actions(e) }
    }
    private func details(_ e: FileEntry) -> String {
        app.prefs.v.details.compactMap { d -> String? in
            switch d {
            case .size: e.kind == .file ? Files.size(e.size) : nil
            case .changed: app.prefs.date(e.modified)
            case .created: e.created.map { "made \(app.prefs.date($0))" }
            case .kind: Files.kind(e)
            case .access: home.map { Level.words($0, e.path).blocked ? "blocked" : Level($0).title.lowercased() }
            case .by: app.changers[AppModel.key(place, e.path)].map { "by \($0)" }
            case .ending: e.kind == .file ? (e.path as NSString).pathExtension.uppercased() : nil
            }
        }
        .filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }
    private func grid(_ l: [FileEntry]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
            ForEach(l, id: \.path) { e in
                let h = app.heat(place, e.path)
                Button { open(e) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: Files.icon(e)).font(.system(size: 30)).foregroundStyle(h.map { app.prefs.color($0.kind).color } ?? (e.kind == .folder ? C.accent : C.faint)).frame(height: 44)
                        Text(Files.title(e, app.prefs.v)).font(.caption).foregroundStyle(C.ink).lineLimit(2).multilineTextAlignment(.center).frame(height: 32, alignment: .top)
                        HStack(spacing: 4) { if let h { HeatMark(heat: h) }; Text(e.kind == .file ? Files.size(e.size) : " ").font(.caption2).foregroundStyle(C.faint) }
                    }
                    .frame(maxWidth: .infinity).padding(8)
                    .background(picked.contains(e.path) ? C.accentSoft : h.map { app.prefs.color($0.kind).color.opacity(0.09) } ?? C.field, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .contextMenu { actions(e) }
            }
        }
        .padding(12)
    }

    // MARK: Doing things

    private func isPinned(_ p: String) -> Bool { app.prefs.v.pins.contains(.init(place: place, path: p)) }
    private func pin(_ p: String) {
        let x = PrefValues.Pin(place: place, path: p)
        if isPinned(p) { app.prefs.v.pins.removeAll { $0 == x } } else { app.prefs.v.pins.append(x) }
    }
    private func delete(_ l: [String]) {
        app.tidy(l.count == 1 ? "Deleted \(Files.name(l[0])). A copy is kept." : "Deleted \(l.count) items. Copies are kept.") { _ = try await $0.ownerDelete(place, l) }
    }
    private func block(_ l: [String], _ on: Bool) {
        guard var p = home else { return }
        let rules = l.map(Place.exactly)
        p.denied.removeAll { rules.contains($0) }
        if on { p.denied += rules }
        let new = p
        Task { await app.act { try await $0.savePlace(new); return nil } }
    }
    @ViewBuilder private func actions(_ e: FileEntry) -> some View {
        if e.kind != .link {
            Button { begin(.rename(e.path)) } label: { Label("Rename", systemImage: "pencil") }.disabled(deep)
            Button { app.carrying = (place, [e.path]) } label: { Label("Move", systemImage: "folder") }
            if e.kind == .file { Button { Task { await app.own { _ = try await $0.ownerDuplicate(place, e.path) } } } label: { Label("Duplicate", systemImage: "plus.square.on.square") } }
            if e.kind == .folder { Button { pin(e.path) } label: { Label(isPinned(e.path) ? "Unpin" : "Pin", systemImage: "pin") } }
            Button { UIPasteboard.general.string = "\(placeName)/\(e.path)" } label: { Label("Copy the path", systemImage: "doc.on.doc") }
            Divider()
            Button { app.drafts[app.newChat(), default: ""] += "\(placeName)/\(e.path) " } label: { Label("Ask about it in a chat", systemImage: "bubble.left") }
            Button { app.history { ($0.place, $0.path) = (place, e.path) } } label: { Label("What agents did to it", systemImage: "checklist") }
            if let p = home {
                let own = p.denied.contains(Place.exactly(e.path))
                if own || p.blocker(e.path) == nil { Button { block([e.path], !own) } label: { Label(own ? "Let agents use it" : "Block for agents", systemImage: own ? "shield" : "shield.slash") } }
            }
            Divider()
            Button(role: .destructive) { delete([e.path]) } label: { Label("Delete", systemImage: "trash") }
        }
    }
    private func selection(_ l: [FileEntry]) -> some View {
        let on = l.filter { picked.contains($0.path) && $0.kind != .link }.map(\.path)
        func done() { selecting = false; picked = [] }
        return HStack(spacing: 2) {
            Button(picked.count == l.count ? "None" : "All") { picked = picked.count == l.count ? [] : Set(l.map(\.path)) }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minWidth: 44, minHeight: 44)
            Text("\(on.count) selected").font(.footnote.weight(.semibold)).foregroundStyle(C.ink)
            Spacer()
            Group {
                IconButton(icon: "folder", label: "Move") { app.carrying = (place, on); done() }
                IconButton(icon: "shield.slash", label: "Block for agents") { block(on, true); done() }
                IconButton(icon: "trash", label: "Delete") { delete(on); done() }
            }
            .disabled(on.isEmpty).opacity(on.isEmpty ? 0.4 : 1)
            Button("Done") { done() }.font(.footnote.weight(.semibold)).foregroundStyle(C.ink).frame(minWidth: 50, minHeight: 44)
        }
        .padding(.horizontal, 10).frame(height: 50).background(C.accentSoft)
    }
}

// MARK: - Quick views

struct LookView: View {
    @Environment(AppModel.self) private var app
    var look: Gate.Look
    var place: UUID?
    var path: String
    @State private var found: [Gate.Found]?
    @State private var problem: String?
    @State private var search = ""

    private func name(_ id: UUID) -> String { app.gateState.places.first { $0.id == id }?.name ?? "" }
    private var shows: Bool { app.page.screen == .look(look, place: place, path: path) }
    var body: some View {
        let list = (found ?? []).filter { search.isEmpty || $0.entry.path.localizedCaseInsensitiveContains(search) || name($0.place).localizedCaseInsensitiveContains(search) }
        VStack(spacing: 0) {
            PageTitle(title: look.title, detail: place.map { path.isEmpty ? name($0) : "\(name($0))/\(path)" } ?? "All places")
            VStack(spacing: 8) {
                SearchField(prompt: "Find in these files", text: $search)
                LookChips(place: place, path: path, on: look)
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
            HStack {
                Text(found == nil ? "Looking through the files" : "\(list.count) \(list.count == 1 ? "file" : "files"), \(Files.size(list.reduce(0) { $0 + $1.entry.size }))")
                Spacer()
                Text(look.about)
            }
            .font(.footnote).foregroundStyle(C.faint).lineLimit(1).padding(.horizontal, 14).frame(height: 30).overlay(alignment: .bottom) { C.line.frame(height: 1) }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(C.bad).padding(16).frame(maxHeight: .infinity, alignment: .top) }
            else if found == nil { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, f in
                            if look == .duplicates, i == 0 || list[i - 1].twin != f.twin { same(list.filter { $0.twin == f.twin }) }
                            row(i, f)
                        }
                        if list.isEmpty { Text(search.isEmpty ? look.nothing : "Nothing here matches.").font(.subheadline).foregroundStyle(C.dim).padding(40) }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(C.card)
        .task(id: shows ? app.version : -1) {
            guard shows else { return }
            do { found = try await app.looking(look, place, path) } catch { problem = AppModel.words(error) }
        }
    }
    /// Copies of one file. The newest stays, and the rest can go in one tap.
    private func same(_ l: [Gate.Found]) -> some View {
        HStack {
            Text("\(l.count) times, \(Files.size(l[0].entry.size)) each").foregroundStyle(C.faint)
            Spacer()
            Button("Keep only the newest") {
                let old = l.sorted { $0.entry.modified > $1.entry.modified }.dropFirst()
                app.tidy("Deleted \(old.count) \(old.count == 1 ? "copy" : "copies").") { g in
                    for (p, x) in Dictionary(grouping: old, by: \.place) { _ = try await g.ownerDelete(p, x.map(\.entry.path)) }
                }
            }
            .foregroundStyle(C.accent)
        }
        .font(.footnote.weight(.semibold)).padding(.horizontal, 14).padding(.top, 10).frame(minHeight: 44)
    }
    private func row(_ i: Int, _ f: Gate.Found) -> some View {
        let folder = ([name(f.place)] + f.entry.path.split(separator: "/").dropLast().map(String.init)).joined(separator: "/")
        return HStack(spacing: 8) {
            Button { if let c = f.change { app.push(.change(.change(c))) } else { app.push(.file(place: f.place, path: f.entry.path)) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: Files.icon(f.entry)).font(.system(size: 17)).foregroundStyle(C.faint).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Files.title(f.entry, app.prefs.v)).font(.subheadline).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                        Text(folder).font(.caption).foregroundStyle(C.faint).lineLimit(1).truncationMode(.head)
                    }
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Files.size(f.entry.size)).font(.caption.weight(.medium)).foregroundStyle(C.dim)
                        Text(f.note ?? app.prefs.date(f.entry.modified)).font(.caption).foregroundStyle(C.faint).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let c = f.change { Button("Put back") { Task { await app.undo([c]) } }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44) }
        }
        .listRow(i, app.prefs, busy: app.heat(f.place, f.entry.path).map { app.prefs.color($0.kind) })
        .contextMenu {
            Button { app.openFolder(f.place, f.entry.path.split(separator: "/").dropLast().joined(separator: "/")) } label: { Label("Show in its folder", systemImage: "folder") }
            if f.change == nil {
                Button(role: .destructive) { app.tidy("Deleted \(Files.name(f.entry.path)). A copy is kept.") { _ = try await $0.ownerDelete(f.place, [f.entry.path]) } } label: { Label("Delete", systemImage: "trash") }
            }
        }
    }
}
