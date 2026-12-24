import SwiftUI

/// First run, and later the Accounts page. Each account opens in place.
struct SignInView: View {
    @Environment(AppModel.self) private var app
    var firstRun: Bool
    @State private var open: ProviderID?

    var body: some View {
        VStack(spacing: 0) {
            if !firstRun { PageTitle(title: "Accounts", detail: "What chats on this phone can use") }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if firstRun {
                        Text("Connect an agent").font(.largeTitle.weight(.bold)).foregroundStyle(C.ink).padding(.top, 40).padding(.bottom, 8)
                        VStack(alignment: .leading, spacing: 14) {
                            Image(systemName: "laptopcomputer.and.iphone").font(.system(size: 26)).foregroundStyle(C.accent)
                            Text("Claude Code or Codex").font(.title3.weight(.semibold)).foregroundStyle(C.ink)
                            Text("Runs on your computer with the plan you already have. It reaches your files through this phone, and you sign in nowhere new.")
                                .font(.subheadline).foregroundStyle(C.dim)
                            Button("Connect a computer") { app.setupDone = true; if app.tab != .bridge { app.go(.bridge) } }.buttonStyle(PrimaryButton())
                        }
                        .card(18)
                        Text("Or chat on this phone").font(.headline).foregroundStyle(C.ink).padding(.top, 16)
                        Text("With your Claude or ChatGPT plan, or an API key.").font(.subheadline).foregroundStyle(C.dim)
                    }
                    if firstRun {
                        Button { app.setupDone = true; if app.tab != .chat { app.go(.chat) }; app.settings(.chat) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Your Claude plan").font(.headline).foregroundStyle(C.ink)
                                    Text("Runs Claude Code in Linux on this phone").font(.footnote).foregroundStyle(C.faint)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(C.faint)
                            }
                            .card()
                        }
                        .buttonStyle(.plain)
                    } else { PlanCard() }
                    ForEach(ProviderID.withAccounts) { p in
                        AccountCard(provider: p, open: $open)
                    }
                    Label("Keys and sign-ins are kept in this phone's Keychain. They are sent only to the company they belong to.", systemImage: "key.fill")
                        .font(.footnote).foregroundStyle(C.faint).padding(.top, 8)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            if firstRun {
                Button(app.accounts.isEmpty ? "Skip for now" : "Continue") { app.setupDone = true }
                    .buttonStyle(FirstRunButton(strong: !app.accounts.isEmpty))
                    .padding(16)
            }
        }
    }
}

private struct FirstRunButton: ButtonStyle {
    var strong: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(strong ? C.onInk : C.dim)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(strong ? C.ink : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct AccountCard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    var provider: ProviderID
    @Binding var open: ProviderID?
    @State private var key = ""
    @State private var useKey = false
    @State private var busy = false
    @State private var problem: String?

    private var account: Accounts.Kind? { app.accounts[provider] }
    private var isOpen: Bool { open == provider }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                open = isOpen ? nil : provider
                problem = nil
            } label: {
                HStack(spacing: 12) {
                    Text(String(provider.title.prefix(1)))
                        .font(.headline).foregroundStyle(C.accent)
                        .frame(width: 40, height: 40)
                        .background(C.accentSoft, in: RoundedRectangle(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(provider.title).font(.headline).foregroundStyle(C.ink)
                        Text(subtitle).font(.footnote).foregroundStyle(account == nil ? C.faint : C.ok).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(C.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen { detail }
        }
        .card()
        .animation(.easeOut(duration: 0.18), value: isOpen)
    }

    private var subtitle: String {
        switch account {
        case .key(let end): "Connected with a key ending \(end)"
        case .plan(let who): "Connected as \(who)"
        case nil:
            switch provider {
            case .claude, .claudeCode: "Uses an Anthropic API key"
            case .chatgpt: "Sign in with your ChatGPT plan, or a key"
            case .gemini: "Uses a Google AI Studio key"
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if account != nil {
            Text("\(app.models[provider]?.count ?? 0) models available.").font(.subheadline).foregroundStyle(C.dim)
            Button("Sign out of \(provider.title)") { Task { await app.signOut(provider) } }.buttonStyle(QuietButton(tint: C.bad))
        } else if provider == .chatgpt && !useKey {
            Text("Uses the Codex and ChatGPT work allowance in your Plus or Pro plan. OpenAI will ask you to allow it.")
                .font(.subheadline).foregroundStyle(C.dim)
            Button { run { await app.signInWithChatGPT() } } label: { label("Continue with ChatGPT") }
                .buttonStyle(PrimaryButton()).disabled(busy)
            trouble
            Button("Use an API key instead") { useKey = true; problem = nil }
                .font(.subheadline.weight(.medium)).foregroundStyle(C.accent).frame(maxWidth: .infinity, minHeight: 36)
        } else {
            Text(how).font(.subheadline).foregroundStyle(C.dim)
            Button { openURL(URL(string: page)!) } label: { Label("Get a key from \(site)", systemImage: "arrow.up.right.square") }
                .font(.subheadline.weight(.medium)).foregroundStyle(C.accent)
            SecureField("Paste your key", text: $key)
                .font(.mono)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(C.field, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(problem == nil ? C.line : C.bad, lineWidth: 1))
            trouble
            Button {
                run {
                    let p = await app.connect(provider, key: key)
                    if p == nil { key = "" }
                    return p
                }
            } label: { label("Connect") }
                .buttonStyle(PrimaryButton()).disabled(busy || key.trimmingCharacters(in: .whitespaces).isEmpty)
            if provider == .chatgpt {
                Button("Sign in with ChatGPT instead") { useKey = false; problem = nil }
                    .font(.subheadline.weight(.medium)).foregroundStyle(C.accent).frame(maxWidth: .infinity, minHeight: 36)
            }
        }
    }
    @ViewBuilder private var trouble: some View {
        if let problem { Text(problem).font(.footnote).foregroundStyle(C.bad) }
    }
    @ViewBuilder private func label(_ t: String) -> some View {
        HStack(spacing: 8) {
            if busy { ProgressView().tint(C.onInk) }
            Text(busy ? "Checking" : t)
        }
    }
    private func run(_ work: @escaping () async -> String?) {
        busy = true
        problem = nil
        Task {
            problem = await work()
            busy = false
            if problem == nil { open = nil }
        }
    }
    private var how: String {
        switch provider {
        case .claude, .claudeCode: "A key is billed for what you use, apart from a Claude plan. To chat on your plan instead, turn on “Chat with your Claude plan”."
        case .chatgpt: "A key is billed separately from your ChatGPT plan, for what you use."
        case .gemini: "Google does not let other apps use a Google AI plan sign-in. A key works instead, and can be billed for what you use."
        }
    }
    private var site: String { switch provider { case .claude, .claudeCode: "Claude Console"; case .chatgpt: "OpenAI"; case .gemini: "Google AI Studio" } }
    private var page: String {
        switch provider {
        case .claude, .claudeCode: "https://platform.claude.com/settings/keys"
        case .chatgpt: "https://platform.openai.com/api-keys"
        case .gemini: "https://aistudio.google.com/apikey"
        }
    }
}
