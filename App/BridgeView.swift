import SwiftUI
import UIKit

/// Lets Claude Code and Codex on a computer use this phone's files.
struct BridgeView: View {
    @Environment(AppModel.self) private var app
    @State private var adding = false
    @State private var name = ""
    @State private var busy = false
    @State private var open: UUID?
    @FocusState private var typing: Bool

    private var host: String? { app.addresses.first.map { "\($0.ip):\(Bridge.port)" } }

    var body: some View {
        VStack(spacing: 0) {
            PageTitle(title: "Bridge", detail: app.serving ? "On while File-Bridge stays open" : "Claude Code and Codex, from your computer")
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if app.computers.isEmpty && !adding { welcome } else {
                        power
                        if let n = app.newCode { pairing(n.code) }
                        ForEach(app.computers) { c in ComputerCard(computer: c, open: $open) }
                        if adding { form } else {
                            Button { adding = true; typing = true } label: { Label("Add a computer", systemImage: "plus") }.buttonStyle(QuietButton())
                        }
                    }
                    if app.serving && app.gateState.places.filter({ $0.permission != .off }).isEmpty {
                        Button { app.go(.access) } label: {
                            Label("No files are open to agents yet. Choose some in Access.", systemImage: "folder.badge.plus")
                                .font(.subheadline.weight(.medium)).foregroundStyle(C.wait).multilineTextAlignment(.leading).card()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { app.findAddresses() }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Use the agent you already pay for").font(.title2.weight(.semibold)).foregroundStyle(C.ink)
            Text("Claude Code or Codex on your computer connects to this phone and works on the files you open to it. Your rules, approvals and undo apply to everything it does.")
                .font(.subheadline).foregroundStyle(C.dim)
            Button("Add a computer") { adding = true; typing = true }.buttonStyle(PrimaryButton())
        }
        .padding(.top, 12)
    }

    private var power: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle().fill(app.serving ? C.ok : C.faint).frame(width: 10, height: 10)
                Text(app.serving ? "Bridge is on" : "Bridge is off").font(.headline).foregroundStyle(C.ink)
                Spacer()
                Button(app.serving ? "Stop" : "Start") { app.setBridge(!app.serving) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(app.serving ? C.bad : C.onInk)
                    .padding(.horizontal, 18).frame(height: 40)
                    .background(app.serving ? C.raised : C.ink, in: Capsule())
                    .buttonStyle(.plain)
            }
            if app.serving {
                if app.addresses.isEmpty {
                    Text("This phone is not on Wi-Fi or a VPN, so a computer cannot reach it.").font(.footnote).foregroundStyle(C.wait)
                }
                ForEach(app.addresses, id: \.self) { a in
                    HStack {
                        Text(verbatim: "\(a.ip):\(Bridge.port)").font(.mono).foregroundStyle(C.ink).textSelection(.enabled)
                        Spacer()
                        Text(a.kind == .wifi ? "Wi-Fi" : a.kind == .vpn ? "VPN" : "Hotspot").font(.caption).foregroundStyle(C.faint)
                    }
                }
                Text("Keep File-Bridge on screen while an agent works. iOS stops it when you switch apps.").font(.footnote).foregroundStyle(C.dim)
                Text("Wi-Fi traffic is not encrypted. Use a network you trust, or a VPN such as Tailscale.").font(.footnote).foregroundStyle(C.dim)
            }
        }
        .card()
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a computer").font(.headline).foregroundStyle(C.ink)
            TextField("Name, like Work laptop", text: $name)
                .font(.subheadline).focused($typing).padding(.horizontal, 12).frame(height: 46)
                .background(C.field, in: RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 10) {
                Button("Cancel") { adding = false; name = "" }.buttonStyle(QuietButton())
                Button { add() } label: { Label("Get a code", systemImage: "faceid") }
                    .buttonStyle(PrimaryButton()).disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .card()
    }
    private func add() {
        busy = true
        typing = false
        Task {
            if await app.addComputer(name) { name = ""; adding = false }
            busy = false
        }
    }

    private func pairing(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Finish on the computer").font(.headline).foregroundStyle(C.ink)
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
            Button("Done") { app.newCode = nil }.buttonStyle(PrimaryButton())
        }
        .card()
    }
    private func step<V: View>(_ n: Int, _ t: String, @ViewBuilder _ more: () -> V) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.subheadline.weight(.semibold)).foregroundStyle(C.faint)
            VStack(alignment: .leading, spacing: 4) {
                Text(t).font(.subheadline).foregroundStyle(C.dim)
                more()
            }
        }
    }
}

struct ComputerCard: View {
    @Environment(AppModel.self) private var app
    var computer: Computer
    @Binding var open: UUID?
    @State private var removing = false
    private var isOpen: Bool { open == computer.id }
    private var status: String {
        guard let seen = computer.lastSeen else { return "Not connected yet" }
        let who = switch computer.client { case "claude-code": "Claude Code"; case let c? where c.contains("codex"): "Codex"; default: computer.client ?? "Connected" }
        return "\(who), \(seen.formatted(.relative(presentation: .named)))"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { open = isOpen ? nil : computer.id; removing = false } label: {
                HStack(spacing: 12) {
                    Image(systemName: "laptopcomputer").font(.system(size: 18)).foregroundStyle(C.accent)
                        .frame(width: 40, height: 40).background(C.accentSoft, in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(computer.name).font(.headline).foregroundStyle(C.ink).lineLimit(1)
                        Text(status).font(.footnote).foregroundStyle(C.faint).lineLimit(1)
                    }
                    Spacer()
                    Text(computer.mode.title).font(.footnote.weight(.medium)).foregroundStyle(C.accent)
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(C.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(Mode.allCases, id: \.self) { m in
                        Button { Task { await app.setMode(computer.id, m) } } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(m.title).font(.subheadline).foregroundStyle(C.ink)
                                    Text(m.detail).font(.caption).foregroundStyle(C.faint)
                                }
                                Spacer()
                                if m == computer.mode { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(C.accent) }
                            }
                            .frame(minHeight: 46).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("A place set to always ask still asks, whatever you pick here.").font(.caption).foregroundStyle(C.faint)
                Button(removing ? "Tap again to remove \(computer.name)" : "Remove this computer") {
                    if removing { Task { await app.removeComputer(computer.id) } } else { removing = true }
                }
                .buttonStyle(QuietButton(tint: C.bad))
            }
        }
        .card()
    }
}
