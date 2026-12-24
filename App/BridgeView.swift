import SwiftUI
import UIKit

/// Who can connect, and what each is doing now. What they did is in Review.
struct BridgeView: View {
    @Environment(AppModel.self) private var app
    @State private var search = ""

    var body: some View {
        let list = app.computers.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }.sorted { a, b in
            let x = order(a), y = order(b)
            return x != y ? x < y : (a.lastSeen ?? .distantPast) > (b.lastSeen ?? .distantPast)
        }
        VStack(spacing: 0) {
            PageTitle(title: "Bridge", detail: app.serving ? "On while File-Bridge stays open" : "Claude Code and Codex, from your computer", trailing: AnyView(buttons))
            if app.serving { address }
            if app.computers.count > 7 { SearchField(prompt: "Find a computer", text: $search).padding(.horizontal, 12).padding(.bottom, 8) }
            if app.computers.isEmpty { welcome } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, c in row(i, c) }
                        if app.serving, app.gateState.places.allSatisfy({ $0.permission == .off }) {
                            Button { app.go(.access) } label: { Label("No files are open to agents yet. Choose some in Access.", systemImage: "folder.badge.plus").font(.subheadline.weight(.medium)).foregroundStyle(C.wait).padding(16) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Text("\(app.computers.count) \(app.computers.count == 1 ? "computer" : "computers")").foregroundStyle(C.faint)
                    Spacer()
                    Button("What they did is in Review") { app.go(.review) }.foregroundStyle(C.accent)
                }
                .font(.footnote).padding(.horizontal, 14).frame(height: 40).overlay(alignment: .top) { C.line.frame(height: 1) }
            }
        }
        .background(C.card)
        .onAppear { app.findAddresses() }
    }

    private var buttons: some View {
        HStack(spacing: 2) {
            IconButton(icon: "plus", label: "Add a computer") { app.push(.newComputer) }
            if !app.computers.isEmpty {
                Button(app.serving ? "Stop" : "Start") { app.setBridge(!app.serving) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(app.serving ? C.bad : C.onInk)
                    .padding(.horizontal, 14).frame(height: 34).background(app.serving ? C.raised : C.ink, in: Capsule()).buttonStyle(.plain).padding(.trailing, 6)
            }
        }
    }
    private var address: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(app.addresses, id: \.self) { a in
                        let text = "\(a.ip):\(Bridge.port)"
                        Button { UIPasteboard.general.string = "http://" + text; app.notice = "Copied http://\(text)" } label: {
                            Chip(title: "\(a.kind == .wifi ? "Wi-Fi" : a.kind == .vpn ? "VPN" : "Hotspot")  \(text)", icon: "doc.on.doc")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
            Text(app.addresses.isEmpty ? "This phone is not on Wi-Fi or a VPN, so a computer cannot reach it." : "Keep File-Bridge on screen while an agent works. Wi-Fi is not encrypted, so use a network you trust, or a VPN.")
                .font(.caption).foregroundStyle(app.addresses.isEmpty ? C.wait : C.faint)
        }
        .padding(.horizontal, 14).padding(.bottom, 8)
    }

    private func waits(_ c: Computer) -> Int { app.proposals.filter { $0.agent == c.name }.count }
    private func order(_ c: Computer) -> Int { app.working(c.name) ? 0 : waits(c) > 0 ? 1 : 2 }
    private func row(_ i: Int, _ c: Computer) -> some View {
        let work = app.working(c.name), n = waits(c)
        return HStack(spacing: 12) {
            Button { app.push(.computer(c.id)) } label: {
                HStack(spacing: 12) {
                    Image(systemName: ReviewList.icon(c.name)).font(.system(size: 17)).foregroundStyle(C.dim).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name).font(.subheadline.weight(.medium)).foregroundStyle(C.ink).lineLimit(1)
                        Text(work ? app.active[c.name]?.task.flatMap { app.taskNames[$0] }.flatMap { $0.isEmpty ? nil : $0 } ?? "Working" : n > 0 ? "\(n) waiting for you" : ComputerView.seen(c, app.prefs))
                            .font(.caption).lineLimit(1).foregroundStyle(work ? app.prefs.v.working.color : n > 0 ? C.wait : C.faint)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                ForEach(Mode.allCases, id: \.self) { m in Button { Task { await app.setMode(c.id, m) } } label: { if m == c.mode { Label(m.title, systemImage: "checkmark") } else { Text(m.title) } } }
            } label: { Chip(title: c.mode.title, icon: nil, menu: true) }
                .accessibilityLabel("What \(c.name) may do: \(c.mode.title)")
        }
        .listRow(i, app.prefs, busy: work ? app.prefs.v.working : n > 0 ? app.prefs.v.waiting : nil)
    }

    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Use the agent you already pay for").font(.title2.weight(.semibold)).foregroundStyle(C.ink)
                Text("Claude Code or Codex runs on your computer with your own plan. It reads and changes files on this phone through File-Bridge, under your rules.")
                    .font(.subheadline).foregroundStyle(C.dim)
                Button { app.push(.newComputer) } label: { Label("Add a computer", systemImage: "plus") }.buttonStyle(PrimaryButton())
            }
            .padding(16)
        }
    }
}

struct ComputerView: View {
    @Environment(AppModel.self) private var app
    var id: UUID
    @State private var removing = false
    static func seen(_ c: Computer, _ prefs: Prefs) -> String {
        guard let seen = c.lastSeen else { return "Not connected yet" }
        let who = switch c.client { case "claude-code": "Claude Code"; case let x? where x.contains("codex"): "Codex"; default: c.client ?? "Connected" }
        return "\(who), \(prefs.date(seen))"
    }
    var body: some View {
        if let c = app.computers.first(where: { $0.id == id }) {
            let list = app.entries.filter { $0.agent == c.name }, groups = Review.groups(list, by: .task, titles: app.taskNames)
            VStack(spacing: 0) {
                PageTitle(title: c.name, detail: Self.seen(c, app.prefs))
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Heading(text: "What it may do without asking")
                        ForEach(Mode.allCases, id: \.self) { m in
                            Button { Task { await app.setMode(id, m) } } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(m.title).font(.subheadline).foregroundStyle(C.ink)
                                        Text(m.detail).font(.caption).foregroundStyle(C.faint)
                                    }
                                    Spacer()
                                    if m == c.mode { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(C.accent) }
                                }
                                .frame(minHeight: 48).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        Text("The rules of each place come first, whatever is chosen here.").font(.footnote).foregroundStyle(C.faint)
                        if !groups.isEmpty {
                            Heading(text: "Last tasks")
                            ForEach(groups.prefix(8)) { g in
                                Button { if let t = g.task { app.push(.task(t)) } } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(g.title).font(.subheadline).foregroundStyle(C.ink).lineLimit(1)
                                            Text((g.files > 0 ? "\(g.files) \(g.files == 1 ? "file" : "files")" : "only looked") + ", " + app.prefs.date(g.time)).font(.caption).foregroundStyle(C.faint)
                                        }
                                        Spacer()
                                        if g.waiting > 0 { Pill(text: "\(g.waiting) waiting", ink: C.wait, back: C.waitSoft) }
                                        PlusMinus(added: g.added, removed: g.removed)
                                    }
                                    .frame(minHeight: 48).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            Button("Everything it did") { app.history { ($0.show, $0.agents) = (.all, [c.name]) } }.font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 44)
                        }
                        Button(removing ? "Tap again to remove \(c.name)" : "Remove this computer") {
                            if removing { app.back(); Task { await app.removeComputer(id) } } else { removing = true }
                        }
                        .buttonStyle(QuietButton(tint: C.bad)).padding(.top, 20)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .background(C.card)
        } else { PageTitle(title: "Computer", detail: "It was removed").frame(maxHeight: .infinity, alignment: .top) }
    }
}

struct NewComputerView: View {
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var busy = false
    @FocusState private var typing: Bool
    private var host: String? { app.addresses.first.map { "\($0.ip):\(Bridge.port)" } }

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: app.newCode == nil ? "Add a computer" : "Finish on the computer", detail: "")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let n = app.newCode { pairing(n.code) } else {
                        TextField("Name, like Work laptop", text: $name)
                            .font(.subheadline).focused($typing).padding(.horizontal, 12).frame(height: 46)
                            .background(C.field, in: RoundedRectangle(cornerRadius: 12))
                        Text("It starts in \(app.prefs.v.newMode.title). You can change that for each computer, or for all new ones in Settings.").font(.footnote).foregroundStyle(C.faint)
                        Button { add() } label: { Label("Get a code", systemImage: "faceid") }
                            .buttonStyle(PrimaryButton()).disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(C.card)
        .onAppear { typing = app.newCode == nil }
    }
    private func add() {
        (busy, typing) = (true, false)
        Task { if await app.addComputer(name) { name = "" }; busy = false }
    }
    @ViewBuilder private func pairing(_ code: String) -> some View {
        step(1, "Open this address in its browser") {
            Text(host.map { "http://\($0)" } ?? "Join Wi-Fi first").font(.mono).foregroundStyle(C.accent).textSelection(.enabled)
        }
        step(2, "Type this code there") {
            Text(code).font(.system(size: 26, weight: .semibold, design: .monospaced)).foregroundStyle(C.ink)
                .minimumScaleFactor(0.6).lineLimit(1).textSelection(.enabled).accessibilityIdentifier("code")
        }
        step(3, "Copy the command it shows for Claude Code or Codex") { EmptyView() }
        if let host {
            ShareLink(item: "Claude Code:\n\(Setup.claude(host, code))\n\nCodex, at the end of ~/.codex/config.toml:\n\(Setup.codex(host, code))") {
                Label("Or send it over, for example with AirDrop", systemImage: "square.and.arrow.up").font(.subheadline.weight(.medium)).foregroundStyle(C.accent)
            }
        }
        Text("The code is shown only now. Anyone who has it can use your open places while the bridge is on.").font(.footnote).foregroundStyle(C.dim)
        Button("Done") { app.newCode = nil; app.back() }.buttonStyle(PrimaryButton())
    }
    private func step<V: View>(_ n: Int, _ t: String, @ViewBuilder _ more: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.subheadline.weight(.semibold)).foregroundStyle(C.faint)
            VStack(alignment: .leading, spacing: 4) { Text(t).font(.subheadline).foregroundStyle(C.dim); more() }
        }
    }
}
