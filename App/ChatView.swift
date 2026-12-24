import SwiftUI
import UIKit

struct ChatView: View {
    @Environment(AppModel.self) private var app
    @State private var panel: Panel?
    @State private var renaming = false
    @State private var title = ""
    @State private var files: [(place: String, path: String)] = []
    @FocusState private var typing: Bool
    @FocusState private var naming: Bool
    enum Panel { case model, mode }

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
        .onChange(of: app.currentID) { (panel, renaming) = (nil, false) }
        .task(id: mention) {
            guard let q = mention, q.count > 1 else { files = []; return }
            try? await Task.sleep(nanoseconds: 200_000_000)
            var all: [(place: String, path: String)] = []
            for p in open where !Task.isCancelled && all.count < 30 {
                all += await app.named(q, p.id, "").filter { $0.kind != .link && p.blocker($0.path) == nil }.prefix(12).map { (p.name, $0.path) }
            }
            if !Task.isCancelled { files = all }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 2) {
            IconButton(icon: "sidebar.left", label: "Chats") { typing = false; withAnimation(.nav) { app.left = 1 } }
            if renaming {
                TextField("Name of this chat", text: $title).font(.headline).focused($naming).onSubmit { rename() }
                Button("Save") { rename() }.font(.subheadline.weight(.semibold)).foregroundStyle(C.accent).frame(minWidth: 56, minHeight: 44)
            } else if let s = app.current, !s.messages.isEmpty {
                Menu { ChatMenu(chat: s) { (title, renaming, naming) = (s.title, true, true) } } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) { Text(s.title).font(.headline).foregroundStyle(C.ink).lineLimit(1); Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(C.faint) }
                        line
                    }
                }
                .accessibilityLabel("\(s.title), more")
            } else {
                VStack(alignment: .leading, spacing: 1) { Text("New chat").font(.headline).foregroundStyle(C.ink); line }
            }
            Spacer(minLength: 4)
            Button { typing = false; withAnimation(.nav) { app.right = 1 } } label: { Ring(part: used).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(used.map { "Usage, \(Int($0 * 100)) percent of \(onPlan ? "this session's plan" : "the model's memory")" } ?? "Usage")
            IconButton(icon: "square.and.pencil", label: "New chat") { app.newChat() }
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
    }
    private var line: some View { Text(status).font(.caption).foregroundStyle(run?.waiting != nil ? C.wait : C.faint).lineLimit(1) }
    private func rename() { if let id = app.currentID { app.rename(id, title) }; (renaming, naming) = (false, false) }
    private var run: LiveRun? { app.currentID.flatMap { app.live[$0] } }
    private var open: [Place] { app.gateState.places.filter { $0.permission != .off } }
    private var status: String {
        if app.gateState.paused { return "File access is paused" }
        if let r = run { return r.waiting != nil ? "Waiting for you" : r.status }
        return open.isEmpty ? "No places open yet" : "\(open.count) \(open.count == 1 ? "place" : "places") open"
    }
    private var onPlan: Bool { app.current?.model?.provider == .claudeCode }
    /// How full the model's memory is. On a Claude plan, how much of this session's plan is used.
    private var used: Double? {
        if onPlan { return app.limits?.session.map { ($0.resets ?? .distantFuture) < Date() ? 0 : $0.used } }
        guard let s = app.current, let size = s.model?.contextSize, size > 0, let u = s.messages.last(where: { $0.usage != nil })?.usage else { return nil }
        return min(1, Double(u.input + u.output) / Double(size))
    }

    // MARK: Messages

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    let all = app.current?.messages ?? [], last = all.last { $0.role == .assistant }?.id
                    if all.isEmpty, app.allModels.isEmpty { connect }
                    ForEach(all) { m in MessageView(message: m, results: results, last: m.id == last && run == nil) }
                    if let r = run { LiveView(run: r) }
                    else if let l = all.last, l.role != .assistant {
                        // Something went wrong before an answer came.
                        Button { app.retry() } label: { Label("Ask again", systemImage: "arrow.clockwise").font(.footnote.weight(.semibold)).foregroundStyle(C.accent).frame(minHeight: 36) }
                            .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .trailing)
                    }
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
    /// Only while there is no model at all, as nothing can be sent then.
    private var connect: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Chatting here needs a model.").font(.subheadline).foregroundStyle(C.dim)
            Button("Use your Claude plan") { app.settings(.chat) }.frame(minHeight: 40)
            Button("Add an API key, or sign in with ChatGPT") { app.push(.accounts) }.frame(minHeight: 40)
        }
        .font(.subheadline.weight(.medium)).foregroundStyle(C.accent).buttonStyle(.plain)
    }

    // MARK: Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let c = commands { list { ForEach(c, id: \.name) { x in choice("/" + x.name, x.about, false) { draft = ""; x.act() } } }; C.line.frame(height: 1) }
            else if mention != nil { list { mentions }; C.line.frame(height: 1) }
            else if let p = panel { list { choices(p) }; C.line.frame(height: 1) }
            TextField("Ask about your files", text: draftText, axis: .vertical)
                .font(.body)
                .foregroundStyle(C.ink)
                .lineLimit(1...6)
                .focused($typing)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 4)
            HStack(spacing: 6) {
                IconButton(icon: "at", label: "Mention a file") { draft += draft.isEmpty || draft.hasSuffix(" ") ? "@" : " @"; typing = true }
                pill((app.current?.mode ?? .manual).title, nil, "Mode", .mode)
                pill(app.current?.model?.title ?? "Choose model", app.current?.model == nil ? nil : app.current?.effort.title, "Model and effort", .model)
                Spacer(minLength: 0)
                if let id = app.currentID, run != nil {
                    round("stop.fill", "Stop") { app.stop(id) }
                } else {
                    round("arrow.up", "Send") { let t = draft; draft = ""; panel = nil; app.send(t) }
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

    // MARK: Commands and files

    /// What typing / offers.
    private var commands: [(name: String, about: String, act: () -> Void)]? {
        guard draft.hasPrefix("/"), !draft.contains(" "), !draft.contains("\n") else { return nil }
        let id = app.currentID, chat = app.current
        let done = app.entries.first { $0.session == id && $0.state == .saved }?.task
        let last = Set(app.entries.compactMap { e -> UUID? in if e.session == id, e.task == done, e.state == .saved, case .change(let c) = e.id { return c }; return nil })
        var all: [(name: String, about: String, act: () -> Void)] = [
            ("new", "Start a new chat", { app.newChat() }),
            ("model", "Choose the model and effort", { panel = .model }),
            ("mode", "What it may do without asking", { panel = .mode }),
            ("usage", "Memory, cost and plan limits", { typing = false; withAnimation(.nav) { app.right = 1 } }),
        ]
        if let id, let chat, !chat.messages.isEmpty {
            all.append(("changes", "What this chat changed", { app.history { ($0.show, $0.session) = (.changes, id) } }))
            if !last.isEmpty { all.append(("undo", "Take back the \(last.count == 1 ? "last change" : "\(last.count) changes of the last task")", { Task { await app.undo(last) } })) }
            all.append(("retry", "Ask the last message again", { app.retry() }))
            all.append(("rename", "Name this chat", { (title, renaming, naming) = (chat.title, true, true) }))
        }
        let typed = draft.dropFirst().lowercased()
        let hits = all.filter { $0.name.hasPrefix(typed) }
        return hits.isEmpty ? nil : hits
    }
    /// The word being typed after an @.
    private var mention: String? {
        guard let word = draft.split(separator: " ", omittingEmptySubsequences: false).last, word.hasPrefix("@"), !word.contains("\n") else { return nil }
        return String(word.dropFirst())
    }
    private func put(_ t: String) { draft = String(draft.dropLast((mention?.count ?? -1) + 1)) + t + " "; typing = true }
    @ViewBuilder private var mentions: some View {
        let q = mention ?? ""
        ForEach(open.filter { q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) }) { p in choice(p.name, Level(p).detail, false) { put(p.name) } }
        ForEach(files, id: \.path) { f in choice(Files.name(f.path), "\(f.place)/\(f.path)", false) { put("\(f.place)/\(f.path)") } }
        if q.isEmpty { choice("Add a place", "Choose a folder agents may use", false) { put(""); app.push(.newPlace) } }
    }

    /// Opens inside the composer, so the chat and the tabs stay usable.
    private func list<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        ScrollView { VStack(alignment: .leading, spacing: 0) { content() }.padding(.vertical, 6) }
            .frame(maxHeight: 280)
            .fixedSize(horizontal: false, vertical: true)
    }
    @ViewBuilder private func choices(_ p: Panel) -> some View {
        switch p {
        case .mode:
            ForEach(Mode.allCases, id: \.self) { m in
                choice(m.title, m.detail, app.current?.mode == m) { app.setMode(m); panel = nil }
            }
        case .model:
            Segments(all: Effort.allCases, picked: app.current?.effort ?? .medium, title: \.title) { app.setEffort($0) }.padding(12)
            ForEach(ProviderID.allCases.filter { !(app.models[$0] ?? []).isEmpty }) { id in
                Text(id == .claudeCode ? "Claude Code, on your plan" : id.title).font(.caption.weight(.semibold)).foregroundStyle(C.faint).padding(.horizontal, 14).padding(.top, 6)
                ForEach(app.models[id] ?? []) { m in
                    choice(m.title, nil, app.current?.model?.id == m.id) { app.setModel(m); panel = nil }
                }
            }
            if !app.prefs.v.claudeCode { choice("Use your Claude plan", "Runs Claude Code in Linux on this phone", false) { panel = nil; app.settings(.chat) } }
            choice("Accounts", "Connect or sign out", false) { panel = nil; app.push(.accounts) }
        }
    }
    private func choice(_ t: String, _ d: String?, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(t).font(.subheadline).foregroundStyle(C.ink).lineLimit(1)
                    if let d { Text(d).font(.caption).foregroundStyle(C.faint).lineLimit(1).truncationMode(.middle) }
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

/// How much is used, as a ring that fills.
struct Ring: View {
    var part: Double?
    var body: some View {
        ZStack {
            Circle().stroke(C.line, lineWidth: 3)
            if let part { Circle().trim(from: 0, to: part).stroke(part > 0.8 ? C.wait : C.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90)) }
        }
        .frame(width: 19, height: 19)
    }
}

// MARK: - One message

struct MessageView: View {
    var message: ChatMessage
    var results: [String: ToolResult]
    /// The newest reply can be asked for again.
    var last = false
    @Environment(AppModel.self) private var app
    var body: some View {
        switch message.role {
        case .user:
            Text(message.text)
                .font(.body).foregroundStyle(C.bubbleInk).textSelection(.enabled)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(C.bubble, in: RoundedRectangle(cornerRadius: 18))
                .contextMenu {
                    Button { UIPasteboard.general.string = message.text } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Button { app.rewind(message.id) } label: { Label("Change and ask again", systemImage: "pencil") }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                if !message.thinking.isEmpty, app.prefs.v.thinking { ThinkingView(text: message.thinking) }
                if !message.text.isEmpty { Prose(text: message.text) }
                ForEach(message.calls) { c in if let r = results[c.id] { ToolRow(call: c, result: r) } }
                if message.stopped { Text("Stopped").font(.caption).foregroundStyle(C.faint) }
                if !message.text.isEmpty, message.calls.isEmpty { foot }
            }
        case .tool:
            EmptyView() // Shown with the call it answers.
        }
    }
    private var foot: some View {
        HStack(spacing: 0) {
            Button { UIPasteboard.general.string = message.text; app.notice = "Copied." } label: { small("doc.on.doc") }.accessibilityLabel("Copy this reply")
            if last { Button { app.retry() } label: { small("arrow.clockwise") }.accessibilityLabel("Ask again") }
            if app.prefs.v.costs, let u = message.usage {
                Text(["\(UsageSide.tokens(u.input)) read", "\(UsageSide.tokens(u.output)) written", Price.of(message).map(UsageSide.money)].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.caption).foregroundStyle(C.faint).lineLimit(1).padding(.leading, 6)
            }
        }
        .buttonStyle(.plain).padding(.leading, -9)
    }
    private func small(_ icon: String) -> some View { Image(systemName: icon).font(.footnote).foregroundStyle(C.faint).frame(width: 34, height: 30).contentShape(Rectangle()) }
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
    @Environment(AppModel.self) private var app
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
    private func at(_ place: String, _ path: String) -> String { [call.input[place]?.stringValue, call.input[path]?.stringValue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "/") }
    private var target: String {
        let t = at("place", "path"), to = at("to_place", "to")
        return (t.isEmpty ? "places" : t) + (to.isEmpty ? "" : " → " + to)
    }
    /// What it was about, as it is now: a moved file is where it went.
    private func show() {
        let from = call.input["place"]?.stringValue ?? "", moved = !result.isError && ["copy", "move"].contains(call.name)
        guard let p = app.gateState.places.first(where: { $0.name.lowercased() == (moved ? call.input["to_place"]?.stringValue ?? from : from).lowercased() }) else { return open.toggle() }
        app.openAnything(p.id, (moved ? call.input["to"] : call.input["path"])?.stringValue ?? "")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Button { show() } label: {
                    HStack(spacing: 8) {
                        Circle().fill(result.isError ? (result.decision == nil ? C.bad : C.faint) : C.ok).frame(width: 7, height: 7)
                        Text(result.isError ? (result.decision ?? "Blocked") : verb).font(.footnote.weight(.semibold)).foregroundStyle(C.ink)
                        Text(target).font(.monoSmall).foregroundStyle(C.accent).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 36).contentShape(Rectangle())
                }
                .accessibilityLabel("\(verb) \(target). Open it")
                Button { open.toggle() } label: { Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(C.faint).frame(width: 40, height: 36).contentShape(Rectangle()) }
                    .accessibilityLabel(open ? "Hide what it did" : "Show what it did")
            }
            .buttonStyle(.plain)
            if open {
                Group {
                    if let edits = call.input["edits"]?.arrayValue {
                        ForEach(Array(edits.enumerated()), id: \.offset) { _, e in
                            DiffView(lines: Diff.make(e["old"]?.stringValue ?? "", e["new"]?.stringValue ?? ""))
                        }
                    }
                    Text(String(result.text.prefix(4000))).font(.monoSmall).foregroundStyle(C.dim).textSelection(.enabled)
                }
                .padding(.trailing, 12)
            }
        }
        .padding(.leading, 12)
        .padding(.vertical, 2)
        .background(C.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(C.line, lineWidth: 1))
    }
}

struct LiveView: View {
    @Environment(AppModel.self) private var app
    var run: LiveRun
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if app.prefs.v.thinking, run.text.isEmpty, !run.thinking.isEmpty { Text(run.thinking.suffix(300)).font(.footnote).foregroundStyle(C.faint).lineLimit(3).truncationMode(.head) }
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
