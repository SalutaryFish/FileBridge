import SwiftUI
import UniformTypeIdentifiers

/// How much agents may do in a place, in one word. Behind it are the place's permission and whether it asks.
enum Level: String, CaseIterable, Hashable {
    case off = "Off", read = "Read", ask = "Ask", edit = "Edit"
    init(_ p: Place) { self = p.permission == .off ? .off : p.permission == .read ? .read : p.requireApproval ? .ask : .edit }
    var title: String { rawValue }
    var icon: String { switch self { case .off: "nosign"; case .read: "eye"; case .ask: "hand.raised"; case .edit: "pencil" } }
    var detail: String {
        switch self {
        case .off: "Agents do not know it is there"; case .read: "Agents can look, never change"
        case .ask: "Every change waits for your yes"; case .edit: "Agents change files, and you can undo"
        }
    }
    var ink: Color { switch self { case .off: C.faint; case .read: C.blue; case .ask: C.wait; case .edit: C.ok } }
    func apply(_ p: Place) -> Place {
        var p = p
        switch self {
        case .off: p.permission = .off; case .read: p.permission = .read
        case .ask: (p.permission, p.requireApproval) = (.readWrite, true); case .edit: (p.permission, p.requireApproval) = (.readWrite, false)
        }
        return p
    }
    /// What agents may do with one path.
    static func words(_ p: Place, _ path: String) -> (text: String, icon: String, blocked: Bool) {
        if !path.isEmpty, let r = p.blocker(path) { return ("Blocked by \(r)", "shield.slash", true) }
        let l = Level(p)
        return (l.detail, l.icon, l == .off)
    }
}

/// What agents may open, and how. One row for each place.
struct AccessView: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""
    @State private var only: Level?
    @State private var secrets = false
    @State private var picked: Set<UUID> = []
    @State private var selecting = false
    @State private var found: [Gate.Found]?

    /// "Notes/drafts/a.txt" in the search box asks what the rules say about that path.
    private var test: (place: Place, path: String)? {
        guard let i = search.firstIndex(of: "/"), let p = app.gateState.places.first(where: { $0.name.lowercased() == search[..<i].lowercased() }) else { return nil }
        let path = String(search[search.index(after: i)...])
        return path.isEmpty ? nil : (p, path)
    }
    var body: some View {
        let all = app.gateState.places, open = all.filter { $0.permission != .off }.count
        let list = all.filter { p in (only == nil || Level(p) == only) && (search.isEmpty || test?.place.id == p.id || p.name.localizedCaseInsensitiveContains(search) || p.source.label.localizedCaseInsensitiveContains(search)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        VStack(spacing: 0) {
            PageTitle(title: "Access", detail: app.gateState.paused ? "All agents are paused" : all.isEmpty ? "What agents may open, and how" : "\(open) of \(all.count) places open to agents", trailing: AnyView(buttons))
            if all.isEmpty { empty } else {
                VStack(spacing: 8) {
                    Segments(all: [false, true], picked: secrets, title: \.accessTitle) { secrets = $0; search = "" }
                    SearchField(prompt: secrets ? "Find a file" : "Find a place, or type a path to test it", text: $search)
                    if !secrets {
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(Level.allCases, id: \.self) { l in
                                    Button { only = only == l ? nil : l } label: { Chip(title: "\(l.title) \(all.filter { Level($0) == l }.count)", icon: l.icon, on: only == l) }.buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                    if let (p, path) = test {
                        let w = Level.words(p, path)
                        Label("\(p.name)/\(path): \(w.text)", systemImage: w.icon).font(.footnote).foregroundStyle(w.blocked ? C.bad : C.ink)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10).background(C.field, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if secrets { hidden } else { ForEach(Array(list.enumerated()), id: \.element.id) { i, p in row(i, p) } }
                        if !secrets, list.isEmpty { Text("No place matches.").font(.subheadline).foregroundStyle(C.faint).padding(30) }
                    }
                }
                if selecting { bulk }
            }
        }
        .background(C.card)
        .task(id: secrets) { if secrets { found = nil; found = try? await app.looking(.hidden, nil, "") } }
    }
    private var buttons: some View {
        HStack(spacing: 0) {
            if !app.gateState.paused, !app.gateState.places.isEmpty {
                IconButton(icon: "pause", label: "Pause all agents") { Task { await app.act { try await $0.setPaused(true); return nil } } }
            }
            if app.gateState.places.count > 1 { IconButton(icon: selecting ? "checkmark.circle.fill" : "checkmark.circle", label: "Select") { selecting.toggle(); picked = [] } }
            IconButton(icon: "plus", label: "Add a place") { app.push(.newPlace) }
        }
    }
    private func row(_ i: Int, _ p: Place) -> some View {
        let l = Level(p), h = app.heat(p.id, ""), last = app.entries.first { $0.placeID == p.id && $0.agent != "You" }
        return HStack(spacing: 10) {
            Button {
                if selecting { if picked.remove(p.id) == nil { picked.insert(p.id) } } else { app.push(.place(p.id)) }
            } label: {
                HStack(spacing: 12) {
                    if selecting { Image(systemName: picked.contains(p.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(picked.contains(p.id) ? C.accent : C.faint) }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) { Text(p.name).font(.subheadline.weight(.medium)).foregroundStyle(l == .off ? C.faint : C.ink).lineLimit(1); if let h { HeatMark(heat: h) } }
                        Text(last.map { "\($0.agent), \(app.prefs.date($0.time))" } ?? p.source.label).font(.caption).foregroundStyle(C.faint).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                ForEach(Level.allCases, id: \.self) { v in Button { set([p.id], v) } label: { Label("\(v.title): \(v.detail)", systemImage: v == l ? "checkmark" : v.icon) } }
            } label: {
                HStack(spacing: 5) { Image(systemName: l.icon).font(.caption); Text(l.title) }.font(.footnote.weight(.semibold)).foregroundStyle(l.ink)
                    .padding(.horizontal, 11).frame(height: 32).background(C.raised, in: Capsule())
            }
            .accessibilityLabel("What agents may do in \(p.name): \(l.title)")
        }
        .listRow(i, app.prefs, busy: h.flatMap { $0.kind == .fresh ? nil : app.prefs.color($0.kind) }, picked: picked.contains(p.id))
    }
    private func set(_ ids: Set<UUID>, _ l: Level) {
        let new = app.gateState.places.filter { ids.contains($0.id) }.map(l.apply)
        Task { await app.act { try await $0.savePlaces(new); return nil } }
    }
    private var bulk: some View {
        HStack(spacing: 6) {
            Text("\(picked.count) selected").font(.footnote.weight(.semibold)).foregroundStyle(C.ink)
            Spacer()
            ForEach(Level.allCases, id: \.self) { l in
                Button { set(picked, l); selecting = false; picked = [] } label: { Text(l.title).font(.footnote.weight(.semibold)).foregroundStyle(l.ink).padding(.horizontal, 10).frame(height: 34).background(C.card, in: Capsule()) }
                    .buttonStyle(.plain).disabled(picked.isEmpty)
            }
        }
        .padding(.horizontal, 14).frame(height: 52).background(C.accentSoft)
    }
    @ViewBuilder private var hidden: some View {
        if let f = found {
            let shown = f.filter { search.isEmpty || $0.entry.path.localizedCaseInsensitiveContains(search) }
            ForEach(Array(shown.enumerated()), id: \.element.id) { i, x in
                let p = app.gateState.places.first { $0.id == x.place }, blocked = p?.blocker(x.entry.path) != nil
                Button { app.push(.file(place: x.place, path: x.entry.path)) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Files.name(x.entry.path)).font(.subheadline).foregroundStyle(C.ink).lineLimit(1)
                            Text("\(p?.name ?? "")/\(x.entry.path)").font(.caption).foregroundStyle(C.faint).lineLimit(1).truncationMode(.head)
                        }
                        Spacer(minLength: 4)
                        Text(x.note ?? "").font(.caption).foregroundStyle(C.dim)
                        Pill(text: blocked ? "Blocked" : "Hidden", ink: blocked ? C.bad : C.dim, back: blocked ? C.badSoft : C.raised)
                    }
                    .listRow(i, app.prefs)
                }
                .buttonStyle(.plain)
            }
            Text(f.isEmpty ? "Nothing in your places looks like a password or a key." : "Agents get a label in place of each value. Files that are blocked they cannot open at all.").font(.footnote).foregroundStyle(C.faint).padding(16)
        } else { ProgressView().padding(40) }
    }
    private var empty: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Choose what agents may open").font(.title2.weight(.semibold)).foregroundStyle(C.ink)
                Text("Nothing is open yet. Each place you add has its own rules, and starts in \(Level(Place(name: "", source: .path(""), permission: app.prefs.v.newPermission)).title).").font(.subheadline).foregroundStyle(C.dim)
                Button { app.push(.newPlace) } label: { Label("Add a place", systemImage: "folder.badge.plus") }.buttonStyle(PrimaryButton())
            }
            .padding(16)
        }
    }
}
private extension Bool { var accessTitle: String { self ? "Private values" : "Places" } }

// MARK: - One place

struct PlaceView: View {
    @Environment(AppModel.self) private var app
    var id: UUID
    @State private var rules = false
    @State private var rule = ""
    @State private var removing = false
    @State private var paths: [String]?
    @State private var kids: [String: [FileEntry]] = [:]
    @State private var open: Set<String> = []

    private var place: Place? { app.gateState.places.first { $0.id == id } }
    private func change(_ edit: (inout Place) -> Void) {
        guard var p = place else { return }
        edit(&p)
        let new = p
        Task { await app.act { try await $0.savePlace(new); return nil } }
    }
    var body: some View {
        if let p = place {
            VStack(spacing: 0) {
                PageTitle(title: p.name, detail: p.source.label, trailing: AnyView(HStack(spacing: 0) {
                    IconButton(icon: "folder", label: "Browse \(p.name)") { app.push(.folder(place: id, path: "")) }
                    IconButton(icon: "checklist", label: "What agents did here") { app.history { $0.place = id } }
                }))
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Segments(all: Level.allCases, picked: Level(p), title: \.title) { l in change { $0 = l.apply($0) } }
                        Text(Level(p).detail + ".").font(.footnote).foregroundStyle(C.dim)
                        if p.permission == .readWrite {
                            Toggle("Agents may delete", isOn: Binding(get: { p.allowDelete }, set: { v in change { $0.allowDelete = v } })).font(.subheadline)
                            Text("Deleting always asks first, and a copy is kept.").font(.footnote).foregroundStyle(C.faint)
                        }
                        Segments(all: [false, true], picked: rules, title: \.rulesTitle) { rules = $0 }
                        if rules { ruleList(p) } else { tree(p) }
                    }
                    .padding(14)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(C.card)
            .task { await load(""); paths = await app.paths(id) }
        } else { PageTitle(title: "Place", detail: "It was removed").frame(maxHeight: .infinity, alignment: .top) }
    }

    // Blocking is one tap on the thing itself. No pattern to write.
    private func load(_ path: String) async { if kids[path] == nil { kids[path] = (try? await app.browse(id, path).entries) ?? [] } }
    private func rows(_ path: String, _ depth: Int) -> [(entry: FileEntry, depth: Int)] {
        (kids[path] ?? []).prefix(500).flatMap { e in [(e, depth)] + (e.kind == .folder && open.contains(e.path) ? rows(e.path, depth + 1) : []) }
    }
    private func tree(_ p: Place) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(rows("", 0).enumerated()), id: \.element.entry.path) { i, r in
                let e = r.entry, by = p.blocker(e.path), own = p.denied.contains(Place.exactly(e.path))
                HStack(spacing: 8) {
                    Button {
                        guard e.kind == .folder else { return app.push(.file(place: id, path: e.path)) }
                        if open.remove(e.path) == nil { open.insert(e.path); Task { await load(e.path) } }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: e.kind == .folder ? (open.contains(e.path) ? "chevron.down" : "chevron.right") : "circle").font(.caption2).foregroundStyle(C.faint).opacity(e.kind == .folder ? 1 : 0).frame(width: 12)
                            Image(systemName: Files.icon(e)).font(.subheadline).foregroundStyle(by != nil ? C.faint : e.kind == .folder ? C.accent : C.faint).frame(width: 22)
                            Text(Files.name(e.path)).font(.subheadline).foregroundStyle(by != nil ? C.faint : C.ink).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 4)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let by, !own { Text(by).font(.monoSmall).foregroundStyle(C.faint).lineLimit(1) } else {
                        Button { change { q in if own { q.denied.removeAll { $0 == Place.exactly(e.path) } } else { q.denied.append(Place.exactly(e.path)) } } } label: {
                            Text(own ? "Blocked" : "Block").font(.caption.weight(.semibold)).foregroundStyle(own ? C.bad : C.dim).padding(.horizontal, 10).frame(height: 28).background(own ? C.badSoft : C.raised, in: Capsule())
                        }
                        .buttonStyle(.plain).accessibilityLabel("\(own ? "Unblock" : "Block") \(Files.name(e.path))")
                    }
                }
                .padding(.leading, CGFloat(r.depth) * 16).frame(minHeight: 42)
                .background(app.prefs.v.zebra && i % 2 == 1 ? C.stripe : Color.clear)
            }
            if kids[""]?.isEmpty ?? false { Text("This place is empty, or could not be opened.").font(.footnote).foregroundStyle(C.faint).padding(20) }
        }
    }

    @ViewBuilder private func ruleList(_ p: Place) -> some View {
        let typed = rule.trimmingCharacters(in: .whitespaces)
        list("Blocked, even if allowed below", p.denied, { Place.blocks($0, $1) }) { g in change { $0.denied.removeAll { $0 == g } } }
        list("Allowed", p.allowed, { Glob.matches($0, $1) }) { g in change { $0.allowed.removeAll { $0 == g } } }
        Heading(text: "Add a rule")
        TextField("Drafts/** or **/*.txt", text: $rule).font(.mono).textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(.horizontal, 12).frame(height: 44).background(C.field, in: RoundedRectangle(cornerRadius: 10))
        if !typed.isEmpty, let paths {
            let hit = paths.filter { Place.blocks(typed, $0) }
            Text("Matches \(hit.count) \(hit.count == 1 ? "file" : "files")" + (hit.isEmpty ? "." : ": " + hit.prefix(3).map(Files.name).joined(separator: ", ") + (hit.count > 3 ? " and more." : "."))).font(.footnote).foregroundStyle(C.dim)
        } else { Text("A * stands for any part of a name, ** for any folders.").font(.footnote).foregroundStyle(C.faint) }
        HStack(spacing: 10) {
            Button("Allow") { rule = ""; change { if !$0.allowed.contains(typed) { $0.allowed.append(typed) } } }.buttonStyle(QuietButton())
            Button("Block") { rule = ""; change { if !$0.denied.contains(typed) { $0.denied.append(typed) } } }.buttonStyle(QuietButton(tint: C.bad))
        }
        .disabled(typed.isEmpty)
        Button(removing ? "Tap again to remove \(p.name)" : "Remove this place") {
            if removing { app.back(); Task { await app.act { try await $0.removePlace(id); return nil } } } else { removing = true }
        }
        .buttonStyle(QuietButton(tint: C.bad)).padding(.top, 16)
    }
    @ViewBuilder private func list(_ title: String, _ globs: [String], _ hits: @escaping (String, String) -> Bool, _ remove: @escaping (String) -> Void) -> some View {
        Heading(text: title)
        ForEach(globs, id: \.self) { g in
            HStack {
                Text(g).font(.mono).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                Spacer()
                if g == "**" { Text("everything").font(.caption).foregroundStyle(C.dim) } else if let paths { let n = paths.filter { hits(g, $0) }.count; Text("\(n) \(n == 1 ? "file" : "files")").font(.caption).foregroundStyle(n == 0 ? C.faint : C.dim) }
                Button { remove(g) } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(C.faint).frame(width: 40, height: 36) }
                    .buttonStyle(.plain).accessibilityLabel("Remove \(g)")
            }
        }
        if globs.isEmpty { Text("None").font(.footnote).foregroundStyle(C.faint) }
    }
}
private extension Bool { var rulesTitle: String { self ? "Rules" : "Folders" } }

// MARK: - A new place

struct NewPlaceView: View {
    @Environment(AppModel.self) private var app
    @State private var picking = false
    @State private var apps: [InstalledApp] = []
    @State private var reach: String?
    @State private var find = ""
    @State private var path = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: "Add a place", detail: "")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button { picking = true } label: { Label("Pick a folder", systemImage: "folder.badge.plus") }.buttonStyle(PrimaryButton())
                    Text("Works on every iPhone. Pick anything the Files app can show, including other apps' folders listed there.").font(.footnote).foregroundStyle(C.faint)
                    device
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(C.card)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { r in
            switch r {
            case .success(let url):
                do { add(url.lastPathComponent, .folder(bookmark: try DeviceOpener.bookmark(url))) } catch { app.notice = AppModel.words(error) }
            case .failure(let e): app.notice = e.localizedDescription
            }
        }
    }
    /// Apps you installed come before the many that belong to iOS.
    private var found: [InstalledApp] {
        let hits = find.isEmpty ? apps : apps.filter { $0.bundleID.localizedCaseInsensitiveContains(find) }
        return hits.filter { !$0.bundleID.hasPrefix("com.apple.") } + hits.filter { $0.bundleID.hasPrefix("com.apple.") }
    }
    private var device: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Any file on this device").font(.headline).foregroundStyle(C.ink)
            Text("Opens an app's private data by its bundle ID, or any path. This only works where iOS allows it.").font(.subheadline).foregroundStyle(C.dim)
            HStack(spacing: 8) {
                TextField("/full/path/to/a/folder", text: $path)
                    .focused($typing).font(.mono).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 12).frame(height: 44).background(C.field, in: RoundedRectangle(cornerRadius: 10))
                Button("Add") { add(String(path.split(separator: "/").last ?? "Device"), .path(path)); path = ""; typing = false }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(C.accent).frame(minWidth: 44, minHeight: 44).disabled(!path.hasPrefix("/"))
            }
            Button("Check what this device allows") {
                switch app.installedApps() {
                case .success(let a):
                    // Seeing only ourselves means the rest is closed.
                    apps = a.filter { $0.bundleID != Bundle.main.bundleIdentifier }
                    reach = apps.isEmpty ? "iOS shows File-Bridge only its own folder here." : "\(apps.count) apps can be read. Tap one to add it."
                case .failure(let e): apps = []; reach = e.message + " This is normal on an iPhone."
                }
            }
            .buttonStyle(QuietButton())
            if let reach { Text(reach).font(.footnote.weight(.medium)).foregroundStyle(apps.isEmpty ? C.wait : C.ok) }
            if !apps.isEmpty { SearchField(prompt: "Search \(apps.count) apps", text: $find) }
            LazyVStack(spacing: 0) {
                ForEach(found) { a in
                    Button { add(a.bundleID.split(separator: ".").last.map { $0.capitalized } ?? a.bundleID, .app(bundleID: a.bundleID)) } label: {
                        HStack {
                            Text(a.bundleID).font(.mono).foregroundStyle(C.ink).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Image(systemName: "plus").foregroundStyle(C.accent)
                        }
                        .frame(minHeight: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
    }
    /// Two folders with the same name get a number.
    private func add(_ name: String, _ source: PlaceSource) {
        let taken = Set(app.gateState.places.map { $0.name.lowercased() })
        var n = name, i = 2
        while taken.contains(n.lowercased()) { n = "\(name) \(i)"; i += 1 }
        let p = Place(name: n, source: source, permission: app.prefs.v.newPermission)
        Task {
            await app.act { try await $0.savePlace(p); return nil }
            if app.gateState.places.contains(where: { $0.id == p.id }) { app.replace(.place(p.id)) }
        }
    }
}
