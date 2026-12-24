import SwiftUI

struct ChatView: View {
    @Environment(AppModel.self) private var app
    @State private var panel: Panel?
    @FocusState private var typing: Bool
    enum Panel { case model, mode, places }

    /// Kept per chat, so leaving a chat never loses what you were typing.
    private var draft: String {
        get { app.currentID.flatMap { app.drafts[$0] } ?? "" }
        nonmutating set { if let id = app.currentID { app.drafts[id] = newValue } }
    }
    private var draftText: Binding<String> { Binding(get: { draft }, set: { draft = $0 }) }

    var body: some View {
        VStack(spacing: 0) {
            header
            messages
            composer
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 4) {
            IconButton(icon: "sidebar.left", label: "Chats") { typing = false; withAnimation(.nav) { app.drawer = 1 } }
            VStack(alignment: .leading, spacing: 1) {
                Text(app.current?.title ?? "New chat").font(.headline).foregroundStyle(C.ink).lineLimit(1)
                Text(status).font(.caption).foregroundStyle(run?.waiting != nil ? C.wait : C.faint).lineLimit(1)
            }
            Spacer()
            if let f = fullness {
                ZStack {
                    Circle().stroke(C.line, lineWidth: 3)
                    Circle().trim(from: 0, to: f).stroke(f > 0.8 ? C.wait : C.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
                .accessibilityLabel("\(Int(f * 100)) percent of the model's memory used")
            }
            IconButton(icon: "square.and.pencil", label: "New chat") { app.newChat() }
        }
        .padding(.horizontal, 8)
        .frame(height: 52)
    }
    private var run: LiveRun? { app.currentID.flatMap { app.live[$0] } }
    private var status: String {
        if app.gateState.paused { return "File access is paused" }
        if let r = run { return r.waiting != nil ? "Waiting for you" : r.status }
        let n = app.gateState.places.filter { $0.permission != .off }.count
        return n == 0 ? "No places open yet" : "\(n) \(n == 1 ? "place" : "places") open"
    }
    private var fullness: Double? {
        guard let s = app.current, let size = s.model?.contextSize, size > 0, let u = s.messages.last(where: { $0.usage != nil })?.usage else { return nil }
        return min(1, Double(u.input + u.output) / Double(size))
    }

    // MARK: Messages

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if app.current?.messages.isEmpty ?? true { start }
                    ForEach(app.current?.messages ?? []) { m in MessageView(message: m, results: results) }
                    if let r = run { LiveView(run: r) }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
            .onChange(of: app.current?.messages.count) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            .onChange(of: run?.waiting) { _, _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
        }
    }
    private var results: [String: ToolResult] {
        Dictionary((app.current?.messages ?? []).flatMap(\.results).map { ($0.callID, $0) }, uniquingKeysWith: { $1 })
    }
    private var start: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What should we work on?").font(.title2.weight(.semibold)).foregroundStyle(C.ink).padding(.bottom, 4)
            if app.accounts.isEmpty {
                suggestion("Use Claude Code or Codex instead", "laptopcomputer.and.iphone") { app.go(.bridge) }
                suggestion("Add an API key to chat here", "key") { app.go(.accounts) }
            }
            if app.gateState.places.isEmpty {
                suggestion("Choose files agents may use", "folder.badge.plus") { app.go(.access) }
            } else {
                suggestion("Show me what you can see", "eye") { app.send("List the places you can open and what is in each one.") }
                suggestion("Find something in my files", "magnifyingglass") { draft = "Find "; typing = true }
            }
        }
        .padding(.top, 60)
    }
    private func suggestion(_ t: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Label(t, systemImage: icon).font(.subheadline.weight(.medium)).foregroundStyle(C.ink).card()
        }
        .buttonStyle(.plain)
    }

    // MARK: Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let p = panel { choices(p); C.line.frame(height: 1) }
            TextField("Ask about your files", text: draftText, axis: .vertical)
                .font(.body)
                .foregroundStyle(C.ink)
                .lineLimit(1...6)
                .focused($typing)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
            HStack(spacing: 6) {
                IconButton(icon: "at", label: "Mention a place") { toggle(.places) }
                pill((app.current?.mode ?? .manual).title, nil, "Mode", .mode)
                pill(app.current?.model?.title ?? "Choose model", app.current?.model == nil ? nil : app.current?.effort.title, "Model and effort", .model)
                Spacer(minLength: 0)
                if let id = app.currentID, run != nil {
                    round("stop.fill", "Stop") { app.stop(id) }
                } else {
                    round("arrow.up", "Send") { app.send(draft); draft = ""; panel = nil }
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || app.current?.model == nil)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .background(C.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(C.line, lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }
    private func toggle(_ p: Panel) { panel = panel == p ? nil : p }
    private func pill(_ a: String, _ b: String?, _ label: String, _ p: Panel) -> some View {
        Button { toggle(p) } label: {
            HStack(spacing: 5) {
                Text(a).foregroundStyle(C.ink)
                if let b { Text(b).foregroundStyle(C.faint) }
            }
            .font(.footnote.weight(.medium))
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(panel == p ? C.accentSoft : C.raised, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label): \(a) \(b ?? "")")
    }
    private func round(_ icon: String, _ label: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(C.onInk)
                .frame(width: 34, height: 34).background(C.ink, in: Circle()).frame(width: 40, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Opens inside the composer, so the chat and the tabs stay usable.
    @ViewBuilder private func choices(_ p: Panel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch p {
                case .mode:
                    ForEach(Mode.allCases, id: \.self) { m in
                        choice(m.title, m.detail, app.current?.mode == m) { app.setMode(m); panel = nil }
                    }
                case .places:
                    let open = app.gateState.places.filter { $0.permission != .off }
                    ForEach(open) { x in
                        choice(x.name, x.permission.title, false) { draft += (draft.isEmpty || draft.hasSuffix(" ") ? "" : " ") + x.name + " "; panel = nil; typing = true }
                    }
                    choice("Add a place", "Opens the Access tab", false) { panel = nil; app.go(.access) }
                case .model:
                    Segments(all: Effort.allCases, picked: app.current?.effort ?? .medium, title: \.title) { app.setEffort($0) }
                    .padding(12)
                    ForEach(ProviderID.allCases.filter { !(app.models[$0] ?? []).isEmpty }) { id in
                        Text(id.title).font(.caption.weight(.semibold)).foregroundStyle(C.faint).padding(.horizontal, 14).padding(.top, 6)
                        ForEach(app.models[id] ?? []) { m in
                            choice(m.title, nil, app.current?.model?.id == m.id) { app.setModel(m); panel = nil }
                        }
                    }
                    choice("Accounts", "Connect or sign out", false) { panel = nil; app.go(.accounts) }
                }
            }
            .padding(.vertical, 6)
        }
        .frame(maxHeight: 280)
        .fixedSize(horizontal: false, vertical: true)
    }
    private func choice(_ t: String, _ d: String?, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(t).font(.subheadline).foregroundStyle(C.ink)
                    if let d { Text(d).font(.caption).foregroundStyle(C.faint) }
                }
                Spacer()
                if on { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(C.accent) }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - One message

struct MessageView: View {
    var message: ChatMessage
    var results: [String: ToolResult]
    var body: some View {
        switch message.role {
        case .user:
            Text(message.text)
                .font(.body).foregroundStyle(C.bubbleInk).textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(C.bubble, in: RoundedRectangle(cornerRadius: 18))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                if !message.thinking.isEmpty { ThinkingView(text: message.thinking) }
                if !message.text.isEmpty { Prose(text: message.text) }
                ForEach(message.calls) { c in if let r = results[c.id] { ToolRow(call: c, result: r) } }
                if message.stopped { Text("Stopped").font(.caption).foregroundStyle(C.faint) }
            }
        case .tool:
            EmptyView() // Shown with the call it answers.
        }
    }
}

struct Prose: View {
    var text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(Block.parse(text).enumerated()), id: \.offset) { _, b in
                switch b {
                case .text(let s): Text(Self.inline(s)).font(.body)
                case .heading(let s): Text(Self.inline(s)).font(.headline).padding(.top, 4)
                case .item(let m, let s, let level):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(m).foregroundStyle(C.faint)
                        Text(Self.inline(s))
                    }
                    .font(.body)
                    .padding(.leading, CGFloat(level) * 16)
                case .code(let s):
                    // Wrapped, so a sideways swipe always means navigation.
                    Text(s).font(.mono).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(C.field, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .foregroundStyle(C.ink)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    static func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

struct ThinkingView: View {
    var text: String
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                Label(open ? "Hide thinking" : "Show thinking", systemImage: "brain").font(.caption.weight(.medium)).foregroundStyle(C.faint).frame(minHeight: 28)
            }
            .buttonStyle(.plain)
            if open { Text(text).font(.footnote).foregroundStyle(C.dim).textSelection(.enabled) }
        }
    }
}

struct ToolRow: View {
    var call: ToolCall
    var result: ToolResult
    @State private var open = false
    private var verb: String {
        switch call.name {
        case "inspect": call.input["search"] != nil ? "Searched" : "Read"
        case "find": "Looked in"
        case "search": "Searched"
        case "copy": "Copied"
        case "move": "Moved"
        case "mkdir": "Made folder"
        case "diff": "Compared"
        case "patch": call.input["content"] == nil ? "Edited" : call.input["overwrite"] == true ? "Replaced" : "Created"
        case "delete": "Deleted"
        default: call.name
        }
    }
    private var target: String {
        let t = [call.input["place"]?.stringValue, call.input["path"]?.stringValue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "/")
        let to = [call.input["to_place"]?.stringValue, call.input["to"]?.stringValue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "/")
        return (t.isEmpty ? "places" : t) + (to.isEmpty ? "" : " → " + to)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { open.toggle() } label: {
                HStack(spacing: 8) {
                    Circle().fill(result.isError ? (result.decision == nil ? C.bad : C.faint) : C.ok).frame(width: 7, height: 7)
                    Text(result.isError ? (result.decision ?? "Blocked") : verb).font(.footnote.weight(.semibold)).foregroundStyle(C.ink)
                    Text(target).font(.monoSmall).foregroundStyle(C.dim).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(C.faint)
                }
                .frame(minHeight: 30)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                if let edits = call.input["edits"]?.arrayValue {
                    ForEach(Array(edits.enumerated()), id: \.offset) { _, e in
                        DiffView(lines: Diff.make(e["old"]?.stringValue ?? "", e["new"]?.stringValue ?? ""))
                    }
                }
                Text(String(result.text.prefix(4000))).font(.monoSmall).foregroundStyle(C.dim).textSelection(.enabled)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(C.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(C.line, lineWidth: 1))
    }
}

struct LiveView: View {
    @Environment(AppModel.self) private var app
    var run: LiveRun
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !run.text.isEmpty { Prose(text: run.text) }
            if let id = run.waiting, let p = app.proposals.first(where: { $0.id == id }) {
                ProposalCard(proposal: p)
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(run.status).font(.footnote).foregroundStyle(C.dim)
                    Text(run.started, style: .timer).font(.monoSmall).foregroundStyle(C.faint)
                }
            }
        }
    }
}

/// A change waiting for a yes or no. The same card shows in the chat and in Review.
struct ProposalCard: View {
    @Environment(AppModel.self) private var app
    var proposal: Proposal
    @State private var note = ""
    private var count: (added: Int, removed: Int) { Diff.counts(proposal.diff) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(proposal.kind.verb) \(proposal.path.split(separator: "/").last.map(String.init) ?? proposal.placeName)").font(.headline).foregroundStyle(C.ink)
                    Text("\(proposal.placeName)/\(proposal.path)").font(.monoSmall).foregroundStyle(C.faint).lineLimit(2)
                    if let to = proposal.destination { Text("→ \(to)").font(.monoSmall).foregroundStyle(C.dim).lineLimit(2) }
                }
                Spacer()
                if !proposal.diff.isEmpty {
                    Text("+\(count.added)").font(.mono).foregroundStyle(C.ok)
                    Text("−\(count.removed)").font(.mono).foregroundStyle(C.bad)
                }
            }
            if !proposal.note.isEmpty { Text("\(proposal.agent): \(proposal.note)").font(.subheadline).foregroundStyle(C.dim) }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(proposal.reasons, id: \.self) { r in
                    Label(r.text, systemImage: r == .suspicious ? "exclamationmark.triangle.fill" : "hand.raised")
                        .font(.caption.weight(.medium)).foregroundStyle([.suspicious, .delete, .holdsPrivate, .unhides].contains(r) ? C.bad : C.wait)
                }
            }
            if !proposal.lines.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(proposal.lines.enumerated()), id: \.offset) { _, l in
                            Text(l).font(.monoSmall).foregroundStyle(C.dim).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 160)
                .fixedSize(horizontal: false, vertical: true)
            }
            if proposal.diff.isEmpty, !proposal.lines.isEmpty { EmptyView() } else if proposal.diff.isEmpty {
                Text("This file is not text, so there is no preview.").font(.footnote).foregroundStyle(C.faint)
            } else {
                ScrollView { DiffView(lines: proposal.diff, limit: 400) }
                    .frame(maxHeight: 260)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField("Say what to do instead (optional)", text: $note, axis: .vertical)
                .font(.subheadline).lineLimit(1...3).padding(10)
                .background(C.field, in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 10) {
                Button("Decline") { Task { await app.decline(proposal, note: note) } }.buttonStyle(QuietButton())
                Button { Task { await app.approve(proposal) } } label: { Label(proposal.kind == .delete ? "Delete" : "Approve", systemImage: "faceid") }
                    .buttonStyle(PrimaryButton())
            }
            .disabled(app.approving != nil)
        }
        .card()
    }
}
