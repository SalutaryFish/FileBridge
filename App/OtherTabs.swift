import SwiftUI
import UniformTypeIdentifiers

// MARK: - Review

struct ReviewView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: "Review", detail: app.proposals.isEmpty ? "Nothing is waiting" : "\(app.proposals.count) waiting for you")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(app.proposals) { p in
                        VStack(alignment: .leading, spacing: 6) {
                            if let from = app.sources[p.session] {
                                Label("\(from) is waiting", systemImage: "laptopcomputer").font(.footnote.weight(.medium)).foregroundStyle(C.dim).frame(minHeight: 30)
                            } else {
                                Button { app.open(p.session) } label: {
                                    Label(app.sessions.first { $0.id == p.session }?.title ?? "Chat", systemImage: "bubble.left")
                                        .font(.footnote.weight(.medium)).foregroundStyle(C.accent).lineLimit(1).frame(minHeight: 30)
                                }
                                .buttonStyle(.plain)
                            }
                            ProposalCard(proposal: p)
                        }
                    }
                    if app.proposals.isEmpty {
                        Text("Changes that need a yes from you show up here.").font(.subheadline).foregroundStyle(C.dim)
                    }
                    let done = app.gateState.snapshots.reversed().prefix(30)
                    if !done.isEmpty {
                        Text("Recent changes").font(.headline).foregroundStyle(C.ink).padding(.top, 8)
                        VStack(spacing: 0) {
                            ForEach(Array(done)) { s in ChangeRow(change: s); if s.id != done.last?.id { C.line.frame(height: 1) } }
                        }
                        .card(0)
                    }
                }
                .padding(16)
            }
        }
    }
}

struct ChangeRow: View {
    @Environment(AppModel.self) private var app
    var change: Snapshot
    /// The place the change was in, while it still exists and the file is there to open.
    private var spot: AppModel.Screen? {
        guard let now = change.now, app.gateState.places.contains(where: { $0.id == now.place }) else { return nil }
        let folder = change.kind == .folder || (change.batch.map { b in b.items.first?.path != b.to && !b.items.isEmpty } ?? false)
        return folder ? .folder(place: now.place, path: now.path) : .file(place: now.place, path: now.path)
    }
    private var title: String {
        guard let b = change.batch, change.kind == .copy || change.kind == .move else { return "\(change.kind.verb) \(change.path)" }
        return "\(change.kind.verb) \(change.path) → \(b.placeID == change.placeID ? "" : b.placeName + "/")\(b.to)"
    }
    var body: some View {
        HStack(spacing: 10) {
            Button { if let spot { app.go(spot) } } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline).foregroundStyle(spot == nil ? C.ink : C.accent).lineLimit(1).truncationMode(.middle)
                    Text("\(change.agent) in \(change.placeName), \(change.time.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(C.faint).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(spot == nil)
            if change.undone { Text("Undone").font(.footnote).foregroundStyle(C.faint) } else {
                Button("Undo") { Task { await app.act { try await $0.undo(change.id) } } }
                    .font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }
}

// MARK: - Access

struct AccessView: View {
    @Environment(AppModel.self) private var app
    @State private var picking = false
    @State private var apps: [InstalledApp] = []
    @State private var reach: String?
    @State private var find = ""
    @FocusState private var typing: Bool
    @State private var path = ""
    @State private var open: UUID?

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: "Access", detail: "What agents may open, and how")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(app.gateState.places) { p in PlaceCard(place: p, open: $open).id(p) }
                    Button { picking = true } label: { Label("Add a folder", systemImage: "folder.badge.plus") }.buttonStyle(PrimaryButton())
                    Text("Works on every iPhone. Pick anything the Files app can show, including other apps' folders listed there.")
                        .font(.footnote).foregroundStyle(C.faint)
                    device
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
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
    private var shown: [InstalledApp] { Array(found.prefix(12)) }

    private var device: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Any file on this device").font(.headline).foregroundStyle(C.ink)
            Text("Opens an app's private data by its bundle ID, or any path. This only works where iOS allows it.").font(.subheadline).foregroundStyle(C.dim)
            HStack(spacing: 8) {
                TextField("/full/path/to/a/folder", text: $path)
                    .focused($typing)
                    .font(.mono).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 12).frame(height: 44)
                    .background(C.field, in: RoundedRectangle(cornerRadius: 10))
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
            if !apps.isEmpty {
                TextField("Search \(apps.count) apps", text: $find)
                    .font(.subheadline).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 12).frame(height: 44)
                    .background(C.field, in: RoundedRectangle(cornerRadius: 10))
            }
            ForEach(shown) { a in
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
            if found.count > shown.count { Text("\(found.count - shown.count) more. Search to narrow it down.").font(.footnote).foregroundStyle(C.faint) }
        }
        .card()
    }

    /// New places start read only. Two folders with the same name get a number.
    private func add(_ name: String, _ source: PlaceSource) {
        let taken = Set(app.gateState.places.map { $0.name.lowercased() })
        var n = name, i = 2
        while taken.contains(n.lowercased()) { n = "\(name) \(i)"; i += 1 }
        let p = Place(name: n, source: source)
        Task {
            await app.act { try await $0.savePlace(p); return nil }
            if app.gateState.places.contains(where: { $0.id == p.id }) { open = p.id }
        }
    }
}

struct PlaceCard: View {
    @Environment(AppModel.self) private var app
    var place: Place
    @Binding var open: UUID?
    @State private var rule = ""
    @State private var ruleDenies = true
    @State private var removing = false
    private var isOpen: Bool { open == place.id }

    private var typed: String { rule.trimmingCharacters(in: .whitespaces) }
    private func change(_ edit: (inout Place) -> Void) {
        var p = place
        edit(&p)
        let new = p
        Task { await app.act { try await $0.savePlace(new); return nil } }
    }
    private func bind(_ get: KeyPath<Place, Bool>, _ set: @escaping (inout Place, Bool) -> Void) -> Binding<Bool> {
        Binding(get: { place[keyPath: get] }, set: { v in change { set(&$0, v) } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                Button { open = isOpen ? nil : place.id } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.name).font(.headline).foregroundStyle(C.ink)
                            Text(place.source.label).font(.monoSmall).foregroundStyle(C.faint).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(place.permission.title).font(.footnote.weight(.medium)).foregroundStyle(place.permission == .off ? C.faint : C.accent)
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(C.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                IconButton(icon: "folder", label: "Browse \(place.name)") { app.go(.folder(place: place.id, path: "")) }
            }
            if isOpen { rules }
        }
        .card()
    }

    @ViewBuilder private var rules: some View {
        Segments(all: Permission.allCases, picked: place.permission, title: \.title) { v in change { $0.permission = v } }
        if place.permission == .readWrite {
            Toggle("Ask me before every change", isOn: bind(\.requireApproval) { $0.requireApproval = $1 })
            Toggle("Allow deleting", isOn: bind(\.allowDelete) { $0.allowDelete = $1 })
        }
        list("Allowed", place.allowed) { g in change { $0.allowed.removeAll { $0 == g } } }
        list("Blocked, even if allowed above", place.denied) { g in change { $0.denied.removeAll { $0 == g } } }
        HStack(spacing: 8) {
            TextField("Drafts/** or **/*.txt", text: $rule)
                .font(.mono).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.horizontal, 12).frame(height: 44)
                .background(C.field, in: RoundedRectangle(cornerRadius: 10))
            Button("Allow") { let r = typed; rule = ""; change { if !r.isEmpty, !$0.allowed.contains(r) { $0.allowed.append(r) } } }
                .foregroundStyle(C.accent).frame(minHeight: 44)
            Button("Block") { let r = typed; rule = ""; change { if !r.isEmpty, !$0.denied.contains(r) { $0.denied.append(r) } } }
                .foregroundStyle(C.bad).frame(minHeight: 44)
        }
        .font(.subheadline.weight(.semibold))
        .opacity(rule.isEmpty ? 0.5 : 1)
        Button(removing ? "Tap again to remove \(place.name)" : "Remove this place") {
            if removing { Task { await app.act { try await $0.removePlace(place.id); return nil } } } else { removing = true }
        }
        .buttonStyle(QuietButton(tint: C.bad))
    }
    @ViewBuilder private func list(_ title: String, _ globs: [String], _ remove: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(C.faint)
            ForEach(globs, id: \.self) { g in
                HStack {
                    Text(g == "**" ? "** (everything)" : g).font(.mono).foregroundStyle(C.ink)
                    Spacer()
                    Button { remove(g) } label: { Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(C.faint).frame(width: 40, height: 34) }
                        .buttonStyle(.plain).accessibilityLabel("Remove \(g)")
                }
            }
            if globs.isEmpty { Text("None").font(.footnote).foregroundStyle(C.faint).padding(.vertical, 6) }
        }
    }
}

// MARK: - Safety

struct SafetyView: View {
    @Environment(AppModel.self) private var app
    @State private var shown = 40

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: "Safety", detail: app.gateState.paused ? "File access is paused" : "Agents can use open places")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if app.gateState.paused {
                        Button { Task { await app.act { try await $0.setPaused(false); return nil } } } label: { Label("Resume file access", systemImage: "faceid") }.buttonStyle(PrimaryButton())
                    } else {
                        Button { Task { await app.act { try await $0.setPaused(true); return nil } } } label: { Label("Pause all file access", systemImage: "pause.fill") }
                            .buttonStyle(QuietButton(tint: C.bad))
                    }
                    Text("Pausing is instant and drops anything waiting for approval.").font(.footnote).foregroundStyle(C.faint)
                    HStack {
                        Text("Log").font(.headline).foregroundStyle(C.ink)
                        Spacer()
                        intact
                    }
                    .padding(.top, 8)
                    LazyVStack(spacing: 0) {
                        ForEach(Array(app.gateState.log.entries.reversed().prefix(shown))) { e in row(e) }
                        if app.gateState.log.entries.isEmpty {
                            Text("Every request an agent makes is listed here, including the ones that were blocked.").font(.subheadline).foregroundStyle(C.dim).padding(14)
                        }
                    }
                    .card(0)
                    if app.gateState.log.entries.count > shown { Button("Show more") { shown += 100 }.buttonStyle(QuietButton()) }
                }
                .padding(16)
            }
        }
    }
    @ViewBuilder private var intact: some View {
        if let bad = app.gateState.log.firstBroken() {
            Label("Changed at line \(bad)", systemImage: "exclamationmark.triangle.fill").font(.caption.weight(.semibold)).foregroundStyle(C.bad)
        } else {
            Label("Untouched", systemImage: "checkmark.seal.fill").font(.caption.weight(.semibold)).foregroundStyle(C.ok)
        }
    }
    private func row(_ e: LogEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle().fill(e.result == "OK" ? C.ok : e.result == "ASKED" ? C.wait : C.bad).frame(width: 7, height: 7).padding(.top, 6)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(e.agent): \(e.action)\(e.place.isEmpty ? "" : " in \(e.place)")").font(.subheadline).foregroundStyle(C.ink)
                if let p = app.gateState.log.path(e.seq) {
                    if !p.isEmpty { Text(p).font(.monoSmall).foregroundStyle(C.dim).lineLimit(1).truncationMode(.middle) }
                } else { Text("File name forgotten").font(.caption).foregroundStyle(C.faint) }
                if e.result != "OK" && e.result != "ASKED" { Text(e.result).font(.monoSmall).foregroundStyle(C.bad) }
            }
            Spacer()
            Text(e.time.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(C.faint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .contextMenu {
            Button("Forget this file name") { Task { await app.act { try await $0.forgetName(e.seq); return nil } } }
        }
    }
}
