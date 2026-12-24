import SafariServices
import SwiftTerm
import SwiptermKit
import SwiftUI
import UIKit

/// Linux on this iPhone, for running Claude Code, Codex or anything else with your own sign-in.
struct TerminalTab: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let m = app.linux
        VStack(spacing: 0) {
            PageTitle(title: "Terminal", detail: detail(m.state), trailing: m.state == .running ? AnyView(tools(m)) : nil)
            switch m.state {
            case .off: if m.crashed { crashed(m) } else { welcome }
            case .unpacking:
                VStack(spacing: 12) {
                    Spacer()
                    ProgressView()
                    Text(m.step.isEmpty ? "Starting Linux" : m.step).font(.subheadline).foregroundStyle(C.dim)
                    if !LinuxRootImage.isInstalled(at: m.root) {
                        Text("Setting up happens once and needs the internet.").font(.footnote).foregroundStyle(C.faint)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            case .running:
                TerminalHost(view: m.view)
                    .background(Color(uiColor: m.view.nativeBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 8).padding(.bottom, 6)
                    .onAppear { m.setText(app.prefs.v.terminalText) }
            case .stopped(let why):
                VStack(alignment: .leading, spacing: 14) {
                    Text(why).font(.subheadline).foregroundStyle(C.bad)
                    ShareLink(item: m.log) { Label("Share the Linux log", systemImage: "square.and.arrow.up") }.buttonStyle(QuietButton())
                }
                .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .sheet(item: Binding(get: { app.linux.link }, set: { app.linux.link = $0 })) { l in
            Browser(url: l.url).ignoresSafeArea()
        }
        .onAppear {
            if m.wanted, !m.crashed, m.state == .off { Task { await app.startLinux() } }
        }
    }

    private func detail(_ s: LinuxMachine.State) -> String {
        switch s {
        case .off: "Linux on this iPhone"
        case .unpacking: "Setting up"
        case .running: "Alpine Linux, running on this iPhone"
        case .stopped: "Stopped"
        }
    }

    private func crashed(_ m: LinuxMachine) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Linux closed the app").font(.title2.weight(.semibold)).foregroundStyle(C.ink)
                Text("The last time Linux started, File-Bridge closed. It will not start again on its own. The log says how far it got.")
                    .font(.subheadline).foregroundStyle(C.dim)
                ShareLink(item: m.log) { Label("Share the Linux log", systemImage: "square.and.arrow.up") }.buttonStyle(PrimaryButton())
                Button { Task { await app.startLinux() } } label: { Label("Try again", systemImage: "arrow.clockwise") }.buttonStyle(QuietButton())
                Button { try? m.reset(); Task { await app.startLinux() } } label: { Label("Set Linux up again and start", systemImage: "trash") }
                    .buttonStyle(QuietButton(tint: C.bad))
                Text("Setting it up again deletes everything installed in Linux, such as Claude Code and its sign-in.").font(.footnote).foregroundStyle(C.faint)
            }
            .padding(16)
        }
    }

    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Run your agent on this phone").font(.title2.weight(.semibold)).foregroundStyle(C.ink)
                Text("Starts a small Linux inside File-Bridge. Install Claude Code or Codex there and sign in with the plan you already have. No computer is needed.")
                    .font(.subheadline).foregroundStyle(C.dim)
                Text("The agent reaches your places through File-Bridge, so your rules, approvals and undo still apply. Keep File-Bridge on screen while it works.")
                    .font(.subheadline).foregroundStyle(C.dim)
                Button { Task { await app.startLinux() } } label: { Label("Start Linux", systemImage: "terminal") }
                    .buttonStyle(PrimaryButton())
                Text("Downloads about 4 MB of Alpine Linux the first time, then about 30 MB of tools. Each agent adds about 300 MB when you install it.")
                    .font(.footnote).foregroundStyle(C.faint)
            }
            .padding(16)
        }
    }

    /// In the title row, so everything below it is terminal.
    private func tools(_ m: LinuxMachine) -> some View {
        HStack(spacing: 0) {
            if m.lastLink != nil { IconButton(icon: "safari", label: "Open the last link") { m.openLastLink() } }
            IconButton(icon: "doc.on.clipboard", label: "Paste") { if let s = UIPasteboard.general.string { m.view.send(txt: s) } }
            Menu {
                Button("Start Claude Code") { m.type("claude\r") }
                Button("Start Codex") { m.type("codex\r") }
                Button("Sign in to Codex") { m.type("codex login\r") }
                Divider()
                Button("Install Claude Code") { m.type("install-claude\r") }
                Button("Install Codex") { m.type("install-codex\r") }
                Divider()
                Button { app.settings(.text) } label: { Label("Text size", systemImage: "textformat.size") }
                Button { app.settings(.chat) } label: { Label("Chat with your Claude plan", systemImage: "bubble.left") }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18, weight: .medium)).foregroundStyle(C.ink).frame(width: 44, height: 44) }
                .accessibilityLabel("Agents and more")
        }
    }
}

/// The terminal itself. The same view is handed back every time, so nothing on it is lost.
struct TerminalHost: UIViewRepresentable {
    let view: TerminalView
    func makeUIView(context: Context) -> TerminalView { view }
    func updateUIView(_ v: TerminalView, context: Context) {}
}

/// Safari inside File-Bridge. The app stays on screen, so Linux keeps running while you sign in,
/// and pages that call back to the agent on this phone can reach it.
struct Browser: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ c: SFSafariViewController, context: Context) {}
}
