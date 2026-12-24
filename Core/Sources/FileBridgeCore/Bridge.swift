import Foundation

/// A computer that may connect. Only a salted hash of its code is kept.
struct Computer: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var mode: Mode = .acceptEdits
    var added = Date()
    var lastSeen: Date?
    /// What the client calls itself, like "claude-code".
    var client: String?
    var salt: String
    var hash: String
}

extension Decision {
    /// What the agent is told, whichever way it is connected.
    var reply: (text: String, isError: Bool, label: String?) {
        switch self {
        case .saved(let t): (t, false, "Approved")
        case .failed(let e): ("\(e.code.rawValue): \(e.message)", true, nil)
        case .declined(let note): ("DECLINED: The person said no to this change." + (note.isEmpty ? "" : " They said: \(note)"), true, "Declined")
        }
    }
}

/// An MCP server over HTTP. Claude Code and Codex connect to it with their own sign-in,
/// so File-Bridge never sees an account. Every tool call goes through the gate.
actor Bridge {
    static let port: UInt16 = 8765
    /// For Linux inside the app, on 127.0.0.1 only.
    static let localPort: UInt16 = 8766
    static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private struct Session { var computer: UUID; var id: UUID; var used: Date }
    private struct Ticket {
        var key: String
        var computer: UUID
        var session: UUID
        var request: String
        var answer: Decision?
        var answered: Date?
        var waiters: [UUID: CheckedContinuation<Decision?, Never>] = [:]
    }

    private(set) var computers: [Computer]
    /// Too many wrong codes. Nobody gets in until the bridge is started again.
    private(set) var shut = false
    private var wrong = 0
    private var sessions: [String: Session] = [:]
    private var tickets: [UUID: Ticket] = [:]
    /// Claude Code running for one of the app's own chats. Its requests count as that chat's.
    private struct ChatLine { var chat: UUID; var mode: Mode; var hash: String }
    private var chats: [UUID: ChatLine] = [:]
    private let file: URL
    private let gate: Gate
    private let presence: Presence
    /// How long a call may stay open. Codex gives up after a minute by default.
    private let patience: Double
    private let changed: @Sendable () async -> Void

    init(file: URL, gate: Gate, presence: Presence, patience: Double = 45, changed: @escaping @Sendable () async -> Void = {}) throws {
        self.file = file
        self.gate = gate
        self.presence = presence
        self.patience = patience
        self.changed = changed
        computers = FileManager.default.fileExists(atPath: file.path)
            ? try JSONDecoder().decode([Computer].self, from: Data(contentsOf: file)) : []
    }
    private func save() throws {
        let d = try JSONEncoder().encode(computers)
        #if os(iOS)
        try d.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try d.write(to: file, options: [.atomic])
        #endif
    }

    // MARK: Owner's controls

    /// No letters or digits that look alike, so it can be read off the phone and typed.
    private static let alphabet = Array("ABCDEFGHJKMNPQRSTVWXYZ23456789")
    private static func plain(_ code: String) -> String { code.uppercased().filter { $0.isLetter || $0.isNumber } }

    func add(_ name: String) async throws -> (computer: Computer, code: String) {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !n.isEmpty else { throw GateError(.badArguments, "Give this computer a name.") }
        guard !computers.contains(where: { $0.name.lowercased() == n.lowercased() }) else { throw GateError(.badArguments, "\(n) is already on the list.") }
        guard await presence.confirm("Let \(n) connect") else { throw GateError(.notConfirmed, "Not confirmed. Nothing was added.") }
        var g = SystemRandomNumberGenerator()
        let code = (0..<3).map { _ in String((0..<4).map { _ in Self.alphabet.randomElement(using: &g)! }) }.joined(separator: "-")
        let salt = Hash.base64url(Hash.randomBytes(16))
        let c = Computer(name: n, salt: salt, hash: Hash.hex(salt + Self.plain(code)))
        computers.append(c)
        do { try save() } catch { computers.removeLast(); throw error }
        await gate.record("You", "add computer", n, "OK")
        return (c, code)
    }
    func remove(_ id: UUID) async throws {
        guard let c = computers.first(where: { $0.id == id }) else { return }
        computers.removeAll { $0.id == id }
        try save()
        for (p, t) in tickets where t.computer == id {
            try? await gate.decline(p)
            settle(p, .failed(GateError(.expired, "This computer was removed.")))
        }
        for (k, s) in sessions where s.computer == id { sessions[k] = nil; try? await gate.forgetSession(s.id) }
        await gate.record("You", "remove computer", c.name, "OK")
    }
    func setMode(_ id: UUID, _ m: Mode) async throws {
        guard let i = computers.firstIndex(where: { $0.id == id }) else { return }
        let looser: [Mode: Int] = [.plan: 0, .manual: 1, .acceptEdits: 2, .auto: 3]
        if looser[m]! > looser[computers[i].mode]! {
            guard await presence.confirm("Let \(computers[i].name) ask less often") else { throw GateError(.notConfirmed, "Not confirmed. Nothing changed.") }
        }
        guard let j = computers.firstIndex(where: { $0.id == id }) else { return }
        computers[j].mode = m
        try save()
    }
    func reopen() { shut = false; wrong = 0 }

    /// Gives Claude Code in Linux a code of its own for one chat. It works only on 127.0.0.1 and only until the chat closes.
    func openChat(_ chat: UUID, mode: Mode) -> String {
        let code = "chat-" + Hash.base64url(Hash.randomBytes(24))
        chats[chat] = ChatLine(chat: chat, mode: mode, hash: Hash.hex(code))
        return code
    }
    func setChat(_ chat: UUID, mode: Mode) { chats[chat]?.mode = mode }
    func closeChat(_ chat: UUID) { chats[chat] = nil }
    private func chatLine(_ r: HTTPRequest) -> ChatLine? {
        guard let a = r.headers["authorization"], a.lowercased().hasPrefix("bearer chat-") else { return nil }
        let h = Hash.hex(String(a.dropFirst(7)))
        return chats.values.first { $0.hash == h }
    }
    func name(session: UUID) -> String? {
        sessions.values.first { $0.id == session }.flatMap { s in computers.first { $0.id == s.computer }?.name }
    }

    /// Called when the person answers, so the waiting computer hears about it.
    func settle(_ proposal: UUID, _ d: Decision) {
        guard var t = tickets[proposal], t.answer == nil else { return }
        t.answer = d
        t.answered = Date()
        let w = t.waiters
        t.waiters = [:]
        tickets[proposal] = t
        for k in w.values { k.resume(returning: d) }
    }
    /// Changes the gate dropped, after a pause or a new rule, are answered too.
    func reconcile(_ waiting: Set<UUID>) {
        for (id, t) in tickets where t.answer == nil && !waiting.contains(id) {
            settle(id, .failed(GateError(.expired, "The rules changed, so this change was dropped.")))
        }
    }

    // MARK: Requests

    /// `local` is Linux inside the app. Only it can take files as they are: over Wi-Fi they would travel in the open.
    func handle(_ r: HTTPRequest, local: Bool = false) async -> HTTPResponse {
        if shut { return .json(429, ["error": "Too many wrong codes. Start the bridge again on the phone."]) }
        switch (r.method, r.path) {
        case ("GET", "/"):
            return HTTPResponse(status: 200, headers: ["Content-Type": "text/html; charset=utf-8",
                "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'",
                "Referrer-Policy": "no-referrer"], body: Data(SetupPage.html.utf8))
        case ("POST", "/mcp"), ("DELETE", "/mcp"): break
        case (_, "/files"), (_, "/files/list"), (_, "/files/wait"):
            guard local else { return HTTPResponse(status: 404) }
        case (_, "/mcp"): return HTTPResponse(status: 405, headers: ["Allow": "POST, DELETE"])
        default: return HTTPResponse(status: 404)
        }
        // A web page must not be able to use a computer's connection.
        if let o = r.headers["origin"], o != "http://" + (r.headers["host"] ?? "") { return HTTPResponse(status: 403) }
        if local, let line = chatLine(r) {
            guard r.path == "/mcp" else { return HTTPResponse(status: 404) }
            return await serve(r, Computer(id: line.chat, name: ProviderID.claudeCode.title, mode: line.mode, salt: "", hash: ""), line.chat.uuidString, line.chat, linux: false)
        }
        guard let who = await allowed(r) else {
            return .json(shut ? 429 : 401, ["error": "Add this computer in File-Bridge and use its code."])
        }
        if local, r.path.hasPrefix("/files") { return await files(r, who) }
        // A client that keeps no session still gets one memory, so it cannot shed a warning by leaving the ID out.
        let fresh = JSONValue.parse(r.body).map { j in (j.arrayValue ?? [j]).contains { $0["method"] == "initialize" } } ?? false
        let (key, session) = await open(r.headers["mcp-session-id"] ?? (fresh ? nil : who.id.uuidString), who)
        return await serve(r, who, key, session, linux: local)
    }
    private func serve(_ r: HTTPRequest, _ who: Computer, _ key: String, _ session: UUID, linux local: Bool) async -> HTTPResponse {
        if r.method == "DELETE" {
            sessions[key] = nil
            return HTTPResponse(status: 200)
        }
        guard let j = JSONValue.parse(r.body) else {
            return .json(400, ["jsonrpc": "2.0", "id": .null, "error": ["code": -32700, "message": "That is not JSON."]])
        }
        var out: [JSONValue] = [], started = false
        for m in j.arrayValue ?? [j] {
            if m["method"] == "initialize" { started = true }
            if let a = await answer(m, who, session, local) { out.append(a) }
        }
        let h = started ? ["Mcp-Session-Id": key] : [:]
        if out.isEmpty { return HTTPResponse(status: 202, headers: h) }
        return .json(200, j.arrayValue == nil ? out[0] : .array(out), h)
    }

    private func allowed(_ r: HTTPRequest) async -> Computer? {
        guard let a = r.headers["authorization"], a.lowercased().hasPrefix("bearer ") else { return nil }
        let code = Self.plain(String(a.dropFirst(7)))
        for c in computers {
            let h = Array(Hash.hex(c.salt + code).utf8), want = Array(c.hash.utf8)
            if h.count == want.count, zip(h, want).reduce(UInt8(0), { $0 | ($1.0 ^ $1.1) }) == 0 { return c }
        }
        wrong += 1
        if wrong >= 20 { shut = true }
        await gate.record("Unknown computer", "connect", "", shut ? "BRIDGE_SHUT" : "WRONG_CODE")
        await changed()
        return nil
    }

    /// Unknown session IDs are taken in, not refused, so a client carries on after the app restarts.
    private func open(_ sent: String?, _ who: Computer) async -> (String, UUID) {
        let now = Date()
        for (k, s) in sessions where now.timeIntervalSince(s.used) > 86_400 { sessions[k] = nil; try? await gate.forgetSession(s.id) }
        var key = UUID().uuidString
        if let s = sent, !s.isEmpty, s.count <= 64, s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) { key = s }
        if let s = sessions[key] {
            guard s.computer == who.id else { key = UUID().uuidString; return await start(key, who, now) }
            // A long gap means a new job, so the count of changed files starts over.
            if now.timeIntervalSince(s.used) > 600 { await gate.beginRun(s.id, agent: who.name) }
            sessions[key]?.used = now
            return (key, s.id)
        }
        return await start(key, who, now)
    }
    private func start(_ key: String, _ who: Computer, _ now: Date) async -> (String, UUID) {
        let s = Session(computer: who.id, id: UUID(), used: now)
        sessions[key] = s
        await gate.beginRun(s.id, agent: who.name)
        return (key, s.id)
    }

    private func answer(_ m: JSONValue, _ who: Computer, _ session: UUID, _ local: Bool) async -> JSONValue? {
        guard let method = m["method"]?.stringValue else { return nil }
        let id = m["id"], p = m["params"] ?? [:]
        guard let id else {
            if method == "notifications/cancelled", let r = p["requestId"] { await cancel(session, r.text) }
            return nil
        }
        func ok(_ r: JSONValue) -> JSONValue { ["jsonrpc": "2.0", "id": id, "result": r] }
        switch method {
        case "initialize":
            let asked = p["protocolVersion"]?.stringValue ?? ""
            if let i = computers.firstIndex(where: { $0.id == who.id }) {
                computers[i].client = p["clientInfo"]?["name"]?.stringValue.map { String($0.prefix(40)) }
                computers[i].lastSeen = Date()
                try? save()
                await gate.record(who.name, "connect", "", "OK")
            }
            await changed()
            return ok(["protocolVersion": .string(Self.versions.contains(asked) ? asked : Self.versions[0]), "capabilities": ["tools": [:]],
                       "serverInfo": ["name": "file-bridge", "title": "File-Bridge", "version": "0.6"],
                       "instructions": .string(Tools.instructions(who.mode, linux: local))])
        case "ping": return ok([:])
        case "tools/list":
            return ok(["tools": .array(Tools.all.map { t in
                ["name": .string(t.name), "description": .string(t.about), "inputSchema": t.schema,
                 "annotations": ["readOnlyHint": .bool(t.reads), "destructiveHint": .bool(t.name == "delete"), "openWorldHint": false]]
            })])
        case "tools/call":
            let r = await call(p["name"]?.stringValue ?? "", p["arguments"] ?? [:], who, session, id.text)
            return ok(["content": [["type": "text", "text": .string(r.0)]], "isError": .bool(r.1)])
        default:
            return ["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": .string("\(method) is not supported.")]]
        }
    }

    // MARK: Files to and from Linux

    /// What the `fb` command in Linux talks to. Answers are plain text, or a file's bytes. 202 means
    /// the person has to say yes first, and its text is a ticket to wait with.
    private func files(_ r: HTTPRequest, _ who: Computer) async -> HTTPResponse {
        func text(_ status: Int, _ s: String) -> HTTPResponse {
            HTTPResponse(status: status, headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data((s + "\n").utf8))
        }
        func refused(_ e: GateError) -> HTTPResponse { text(e.code == .notFound || e.code == .unknownPlace ? 404 : 403, "\(e.code.rawValue): \(e.message)") }
        let q = r.query, (_, session) = await open(who.id.uuidString, who)
        let family = sessions.values.filter { $0.computer == who.id }.map(\.id)
        let place = q["place"] ?? "", path = q["path"] ?? ""
        let ticket = q["ticket"].flatMap { UUID(uuidString: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }

        switch (r.method, r.path) {
        case ("GET", "/files/list"):
            let o = await gate.call("inspect", place.isEmpty ? [:] : ["place": .string(place), "path": .string(path)], session: session, agent: who.name, mode: who.mode)
            await changed()
            switch o {
            case .done(let t): return text(200, t)
            case .refused(let e): return refused(e)
            case .ask: return text(400, "BAD_ARGUMENTS: A list never needs approval.")
            }
        case ("GET", "/files"):
            let o = await gate.fetch(place, path, offset: max(0, Int(q["offset"] ?? "") ?? 0), ticket: ticket, session: session, family: family, agent: who.name)
            await changed()
            switch o {
            case .refused(let e): return refused(e)
            case .ask(let p): return text(202, hold(p, who, session).uuidString)
            case .sent(let f):
                var h = ["Content-Type": "application/octet-stream", "X-FileBridge-Kind": f.isFolder ? "folder" : "file", "X-FileBridge-Size": "\(f.total)"]
                if !f.note.isEmpty { h["X-FileBridge-Note"] = f.note }
                return HTTPResponse(status: 200, headers: h, body: f.data)
            }
        case ("PUT", "/files"):
            var up = Upload(name: q["name"] ?? "", files: [])
            do {
                if q["kind"] == "folder" {
                    let (items, other) = try Tar.unpack(r.body, limit: 4 * Gate.maxFiles)
                    up.isFolder = true
                    up.leftOut = other
                    up.files = items.compactMap { i in i.data.map { Upload.File(path: i.path, data: $0) } }
                    up.folders = items.filter { $0.data == nil }.map(\.path)
                } else { up.files = [.init(path: "", data: r.body)] }
            } catch { return refused(error as? GateError ?? GateError(.badArguments, "That archive is damaged.")) }
            let o = await gate.receive(place, path, up, ["reason": .string(q["reason"] ?? ""), "make_folders": .bool(q["make_folders"] == "1")],
                                       session: session, family: family, agent: who.name, mode: who.mode)
            await changed()
            switch o {
            case .done(let t): return text(200, t)
            case .refused(let e): return refused(e)
            case .ask(let p): return text(202, hold(p, who, session).uuidString)
            }
        case ("GET", "/files/wait"):
            guard let id = ticket, tickets[id]?.computer == who.id else { return text(404, "PROPOSAL_EXPIRED: This is no longer waiting.") }
            let (t, bad) = await wait(id)
            if tickets[id]?.answer == nil, tickets[id] != nil { return text(202, id.uuidString) }
            return text(bad ? 403 : 200, t)
        case ("DELETE", "/files/wait"):
            guard let id = ticket, let t = tickets[id], t.computer == who.id, t.answer == nil else { return HTTPResponse(status: 404) }
            try? await gate.decline(id)
            settle(id, .declined("Cancelled in Linux."))
            tickets[id] = nil
            await changed()
            return HTTPResponse(status: 200)
        default: return HTTPResponse(status: 405, headers: ["Allow": "GET, PUT, DELETE"])
        }
    }
    private func hold(_ p: Proposal, _ who: Computer, _ session: UUID) -> UUID {
        tickets[p.id] = Ticket(key: "files \(p.id)", computer: who.id, session: session, request: "")
        return p.id
    }

    private func call(_ tool: String, _ args: JSONValue, _ who: Computer, _ session: UUID, _ request: String) async -> (String, Bool) {
        let key = "\(session) \(tool) \(args.text)"
        // Answers nobody came back for are kept for a while.
        tickets = tickets.filter { $0.value.answered.map { Date().timeIntervalSince($0) < 900 } ?? true }
        if let (id, t) = tickets.first(where: { $0.value.key == key }) {
            if let a = t.answer { tickets[id] = nil; return (a.reply.text, a.reply.isError) }
            return await wait(id)
        }
        let o = await gate.call(tool, args, session: session, agent: who.name, mode: who.mode)
        switch o {
        case .done(let t): await changed(); return (t, false)
        case .refused(let e): await changed(); return ("\(e.code.rawValue): \(e.message)", true)
        case .ask(let p):
            tickets[p.id] = Ticket(key: key, computer: who.id, session: session, request: request)
            await changed()
            return await wait(p.id)
        }
    }
    private func wait(_ id: UUID) async -> (String, Bool) {
        let me = UUID()
        let timer = Task { [patience] in
            try? await Task.sleep(nanoseconds: UInt64(patience * 1e9))
            self.giveUp(id, me)
        }
        let d: Decision? = await withCheckedContinuation { k in
            if let a = tickets[id]?.answer { k.resume(returning: a) } else if tickets[id] == nil { k.resume(returning: nil) }
            else { tickets[id]?.waiters[me] = k }
        }
        timer.cancel()
        guard let d else {
            return ("WAITING_FOR_APPROVAL: Nothing has changed yet. The person has not answered on their phone. Call this tool again with exactly the same arguments to keep waiting for the answer.", false)
        }
        tickets[id] = nil
        return (d.reply.text, d.reply.isError)
    }
    private func giveUp(_ id: UUID, _ me: UUID) { tickets[id]?.waiters.removeValue(forKey: me)?.resume(returning: nil) }

    /// Esc on the computer takes the question off the phone.
    private func cancel(_ session: UUID, _ request: String) async {
        for (id, t) in tickets where t.session == session && t.request == request && t.answer == nil {
            try? await gate.decline(id)
            settle(id, .declined("Cancelled on the computer."))
            tickets[id] = nil
        }
        await changed()
    }
}

enum Setup {
    static func claude(_ host: String, _ code: String) -> String {
        "claude mcp remove --scope user filebridge; claude mcp add --transport http --scope user filebridge http://\(host)/mcp --header \"Authorization: Bearer \(code)\""
    }
    static func codex(_ host: String, _ code: String) -> String {
        "[mcp_servers.filebridge]\nurl = \"http://\(host)/mcp\"\nhttp_headers = { Authorization = \"Bearer \(code)\" }"
    }
}

/// Opened in the computer's browser, so nobody has to type the long command. It holds nothing private:
/// the code is typed in by hand and checked with the phone before any command is shown.
enum SetupPage {
    static let html = """
    <!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1"><title>Connect to File-Bridge</title>
    <style>:root{color-scheme:light dark;--g:#F2F2F5;--c:#fff;--i:#16161B;--d:#4C4C57;--l:#D6D6DF;--a:#4A41D4;--o:#fff}
    @media(prefers-color-scheme:dark){:root{--g:#0C0C0F;--c:#1D1D23;--i:#F5F5F7;--d:#B9B9C4;--l:#363640;--a:#ADA8FF;--o:#141418}}
    body{margin:0;background:var(--g);color:var(--i);font:16px/1.5 system-ui,sans-serif}main{max-width:680px;margin:0 auto;padding:56px 24px}
    h1{font-size:30px;line-height:1.15;margin:0 0 8px}h2{font-size:17px;margin:32px 0 6px}p{color:var(--d);margin:0 0 12px}
    input{font:600 24px ui-monospace,monospace;letter-spacing:.08em;text-transform:uppercase;width:100%;box-sizing:border-box;padding:14px 16px;border:1px solid var(--l);border-radius:12px;background:var(--c);color:var(--i)}
    input:focus-visible,button:focus-visible{outline:2px solid var(--a);outline-offset:2px}
    pre{background:var(--c);border:1px solid var(--l);border-radius:12px;padding:14px 16px;white-space:pre-wrap;overflow-wrap:anywhere;font:14px/1.5 ui-monospace,monospace;margin:0 0 10px}
    button{font:600 15px system-ui;background:var(--i);color:var(--o);border:0;border-radius:10px;padding:10px 16px;cursor:pointer}</style>
    <main><h1>Connect this computer</h1><p>Type the code shown on your phone.</p>
    <input id=c autocomplete=off spellcheck=false maxlength=14 placeholder="XXXX-XXXX-XXXX" aria-label="Code from your phone">
    <p id=m role=status></p><div id=r hidden><h2>Claude Code</h2><p>Run this in a terminal, then restart Claude Code. If it says there was nothing to remove, that is fine.</p><pre id=a></pre><button data-c=a>Copy</button>
    <h2>Codex</h2><p>Add this to the end of <code>~/.codex/config.toml</code>, replacing any older filebridge lines, then restart Codex.</p><pre id=b></pre><button data-c=b>Copy</button></div></main>
    <script>const $=i=>document.getElementById(i),q='"';let n=0;async function check(k){const me=++n;$('m').textContent='Checking with your phone';let t='';
    try{const a=await fetch('/mcp',{method:'POST',headers:{'Content-Type':'application/json','Authorization':'Bearer '+k},body:'{"jsonrpc":"2.0","id":1,"method":"ping"}'});
    t=a.ok?'':a.status==429?'Too many wrong codes. Stop and start the bridge on the phone, then try again.':'That code does not match. Check it on the phone, or add the computer again for a new one.'}
    catch(e){t='The phone did not answer. Keep File-Bridge open on screen with the bridge on, then type the code again.'}
    if(me!=n)return;$('m').textContent=t||'The code works.';$('r').hidden=!!t}
    $('c').oninput=e=>{const v=e.target.value.toUpperCase().replace(/[^A-Z0-9]/g,'').slice(0,12),
    k=(v.match(/.{1,4}/g)||[]).join('-');n++;e.target.value=k;$('r').hidden=true;$('m').textContent=/[01OILU]/.test(v)?'Codes never use 0, O, 1, I, L or U. Look at the phone again.':'';if(v.length==12&&!$('m').textContent)check(k);const u='http://'+location.host+'/mcp';
    $('a').textContent='claude mcp remove --scope user filebridge; claude mcp add --transport http --scope user filebridge '+u+' --header '+q+'Authorization: Bearer '+k+q;
    $('b').textContent='[mcp_servers.filebridge]\\nurl = '+q+u+q+'\\nhttp_headers = { Authorization = '+q+'Bearer '+k+q+' }'};
    document.onclick=e=>{const i=e.target.dataset&&e.target.dataset.c;if(!i)return;const s=getSelection(),g=document.createRange();g.selectNodeContents($(i));
    s.removeAllRanges();s.addRange(g);document.execCommand('copy');e.target.textContent='Copied';setTimeout(()=>e.target.textContent='Copy',1500)}</script></html>
    """
}
