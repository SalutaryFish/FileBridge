import XCTest
@testable import FileBridgeCore

final class ReviewTests: XCTestCase {
    var base: URL!, files: URL!, gate: Gate!, me: FakePresence!, place: Place!
    let s = UUID()

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("fbr-\(UUID().uuidString)")
        files = base.appendingPathComponent("data")
        try FileManager.default.createDirectory(at: files.appendingPathComponent("notes"), withIntermediateDirectories: true)
        me = FakePresence()
        gate = try open()
        place = Place(name: "Notes", source: .path(files.path), permission: .readWrite, requireApproval: true, allowDelete: true)
        for n in 1...4 { try put("notes/\(n).txt", "one\ntwo\nthree\nfour\nfive\n") }
        try await gate.savePlace(place)
        me.asked = []
    }
    override func tearDown() { try? FileManager.default.removeItem(at: base) }
    func open() throws -> Gate { try Gate(store: base.appendingPathComponent("store"), opener: BasicOpener(), presence: me) }
    func put(_ p: String, _ t: String) throws { try Data(t.utf8).write(to: files.appendingPathComponent(p)) }
    func get(_ p: String) -> String? { try? String(contentsOf: files.appendingPathComponent(p), encoding: .utf8) }
    @discardableResult func ask(_ n: Int, _ old: String, _ new: String, why: String = "Numbers instead of words") async throws -> Proposal {
        let o = await gate.call("patch", ["place": "Notes", "path": .string("notes/\(n).txt"), "reason": .string(why), "edits": [["old": .string(old), "new": .string(new)]]],
                                session: s, agent: "Claude Code", mode: .auto)
        guard case .ask(let p) = o else { XCTFail("\(o)"); throw GateError(.badArguments, "") }
        return p
    }
    func list() async -> [ReviewEntry] { let st = await gate.state, p = await gate.proposals; return Review.entries(st, p) }
    func titles() async -> [UUID: String] { Dictionary((await gate.state.tasks ?? []).map { ($0.id, $0.title) }, uniquingKeysWith: { $1 }) }

    func testTasksAndGroups() async throws {
        await gate.beginRun(s, title: "Tidy the notes", agent: "Claude Code")
        _ = await gate.call("inspect", ["place": "Notes"], session: s, agent: "Claude Code", mode: .auto)
        for n in 1...3 { try await ask(n, "two", "2") }
        _ = await gate.call("inspect", ["place": "Notes", "path": ".env"], session: s, agent: "Claude Code", mode: .auto)
        let results = try await gate.approve(await gate.proposals.prefix(2).map(\.id))
        eq(results.count, 2); eq(me.asked, ["Approve 2 changes"])
        try await gate.decline(await gate.proposals[0].id)
        await gate.beginRun(s, agent: "Claude Code")
        try await ask(4, "two", "2", why: "The last one")

        let all = await list(), t = await titles()
        eq(all[0].state, .waiting)
        let g = Review.groups(all.filter { $0.isChange }, by: .task, titles: t)
        eq(g.map(\.title), ["The last one", "Tidy the notes"])
        eq(g[1].entries.map(\.state).filter { $0 == .saved }.count, 2)
        eq(g[1].entries.filter { $0.state == .declined }.first?.agent, "Claude Code")
        eq(g[1].added, 2); eq(g[1].removed, 2)
        eq(all.filter { $0.state == .stopped }.map(\.code), ["PATH_EXCLUDED"])
        eq(all.filter { $0.state == .looked }.count, 1)
        eq(Review.days(all).last?.waiting, 1)

        func found(_ q: String, _ show: Review.Show = .all) -> Int { all.filter { Review.matches($0, .init(show: show, query: q), titles: t) }.count }
        eq(found("in:notes/1"), 1); eq(found("is:stopped"), 1); eq(found("task:\"tidy the\" kind:edited", .changes), 3)
        eq(found("last"), 1); eq(found("ext:md"), 0); eq(found("nothing like it"), 0)
        // The text of a change is searched too.
        let hits = await gate.changes(containing: ["2", "three"])
        eq(hits.count, 2)
        eq(all.filter { Review.matches($0, .init(show: .changes, query: "2 three", textHits: hits), titles: t) }.count, 2)

        // All of it survives a restart, and so does the chain.
        let again = try open(), st = await again.state
        eq(st.tasks?.map(\.title), ["Tidy the notes", "The last one"]); none(st.broken())
    }
    func testOldLogMoves() async throws {
        // What 0.5 saved: everything in one file, without tasks.
        var old = GateState()
        old.places = [place]
        old.log.add(session: s, agent: "Test", action: "inspect", place: "Notes", path: "a", result: "OK")
        let store = base.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
        try JSONEncoder().encode(old).write(to: store.appendingPathComponent("gate.json"))
        var g = try Gate(store: store, opener: BasicOpener(), presence: me)
        _ = await g.call("inspect", ["place": "Notes"], session: s, agent: "Test", mode: .auto)
        g = try Gate(store: store, opener: BasicOpener(), presence: me)
        let st = await g.state
        eq(st.log.entries.count, 2); none(st.broken()); eq(st.log.path(1), "a")
        no(try String(contentsOf: store.appendingPathComponent("gate.json"), encoding: .utf8).contains("inspect"))
    }
    func testPartsOfAnEdit() async throws {
        let o = await gate.call("patch", ["place": "Notes", "path": "notes/1.txt", "edits": [["old": "one", "new": "1"], ["old": "five", "new": "5"]]], session: s, agent: "T", mode: .auto)
        guard case .ask(let p) = o else { return XCTFail() }
        eq(p.total, 2)
        let text = try await gate.approve(p.id, without: [0])
        eq(get("notes/1.txt"), "one\ntwo\nthree\nfour\n5\n"); yes(text.contains("left out 1 of the 2 parts"))
        // The undo of a partial edit takes back exactly what was saved.
        let id = try need(await gate.state.snapshots.last).id
        let d = await gate.difference(id)
        eq(d.map(Diff.counts)?.added, 1)
        _ = try await gate.undo(id)
        eq(get("notes/1.txt"), "one\ntwo\nthree\nfour\nfive\n")
        let q = try await ask(2, "one", "1")
        do { _ = try await gate.approve(q.id, without: [0]); XCTFail("left out everything") } catch let e as GateError { eq(e.code, .badArguments) }
        eq(get("notes/2.txt"), "one\ntwo\nthree\nfour\nfive\n")
        yes(await gate.proposals.contains(q), "it still waits")
    }
    func testPartsKeepSecretsHidden() async throws {
        try put("notes/s.txt", "name: x\npassword: hunter2hunter2\nend\n")
        let o = await gate.call("patch", ["place": "Notes", "path": "notes/s.txt", "edits": [["old": "name: x", "new": "name: y"], ["old": "end", "new": "fin"]]], session: s, agent: "T", mode: .auto)
        guard case .ask(let p) = o else { return XCTFail() }
        eq(p.total, 2)
        _ = try await gate.approve(p.id, without: [1])
        eq(get("notes/s.txt"), "name: y\npassword: hunter2hunter2\nend\n")
        let d = await gate.difference(try need(await gate.state.snapshots.last).id)
        no(d?.contains { $0.text.contains("hunter2") } ?? true)
    }
    func testUndoMany() async throws {
        for n in 1...3 { try await ask(n, "two", "2") }
        _ = try await gate.approve(await gate.proposals.map(\.id))
        let start = try need(await gate.state.snapshots.first).time
        try put("notes/3.txt", "someone else was here\n")
        let r = await gate.undo(await gate.changes(since: start))
        eq(r.done, 2); eq(r.problems.count, 1)
        eq(get("notes/1.txt"), "one\ntwo\nthree\nfour\nfive\n"); eq(get("notes/3.txt"), "someone else was here\n")
    }

    // MARK: Your own changes

    func testOwnerChanges() async throws {
        let id = place.id
        let sha = try await gate.look(id, "notes/1.txt").stamp.sha
        let new = try await gate.ownerSave(id, "notes/1.txt", "mine\n", was: sha)
        _ = try await gate.ownerSave(id, "notes/1.txt", "mine again\n", was: new.sha)
        eq(await gate.state.snapshots.count, 1, "typing is one change")
        do { _ = try await gate.ownerSave(id, "notes/1.txt", "late\n", was: sha); XCTFail() } catch let e as GateError { eq(e.code, .conflict) }
        _ = try await gate.undo(try need(await gate.state.snapshots.last).id)
        eq(get("notes/1.txt"), "one\ntwo\nthree\nfour\nfive\n")

        try await gate.ownerNewFolder(id, "old")
        try await gate.ownerMove(id, ["notes/2.txt", "notes/3.txt"], into: "old")
        eq(get("old/2.txt")?.isEmpty, false); none(get("notes/2.txt"))
        try await gate.ownerMove(id, ["old/2.txt"], as: "second.txt")
        eq(try await gate.ownerDuplicate(id, "old/second.txt"), "old/second copy.txt")
        do { try await gate.ownerMove(id, ["old"], into: "old"); XCTFail() } catch {}
        eq(try await gate.ownerDelete(id, ["old"]), 3)
        none(get("old/3.txt"))
        let gone = try await gate.looking(.deleted, id, "")
        eq(gone.count, 3)
        // Deleting a whole folder comes back whole.
        let r = await gate.undo(Set(gone.compactMap(\.change)))
        eq(r.done, 3); eq(get("old/3.txt"), "one\ntwo\nthree\nfour\nfive\n")
        // None of it asked anything, and all of it is listed as yours.
        eq(me.asked, []); yes(await list().allSatisfy { $0.agent == "You" })
    }
    func testLooks() async throws {
        try put("notes/big.txt", String(repeating: "x", count: 5000)); try put("notes/key.txt", "api_key = abcdef1234567890\n")
        let big = try await gate.looking(.largest, nil, ""), twins = try await gate.looking(.duplicates, place.id, "notes"), secret = try await gate.looking(.hidden, nil, "")
        eq(big.first?.entry.path, "notes/big.txt"); eq(twins.count, 4); eq(Set(twins.map(\.twin)).count, 1)
        eq(secret.map(\.entry.path), ["notes/key.txt"])
        eq(try await gate.looking(.recent, place.id, "").count, 6)
        try await ask(1, "two", "2"); _ = try await gate.approve(await gate.proposals.map(\.id))
        eq(try await gate.looking(.agents, nil, "").map(\.entry.path), ["notes/1.txt"])
        let w = try await gate.weigh(place.id, "")
        eq(w.files, 6)
    }

    /// Several places change with one question, and a blocked file can be named by itself.
    func testPlacesTogether() async throws {
        var a = place!, b = Place(name: "More", source: .path(files.path + "/notes"), permission: .off)
        try await gate.savePlace(b)
        eq(me.asked.count, 0, "a closed place needs no question")
        a.requireApproval = false; b.permission = .read
        try await gate.savePlaces([a, b])
        eq(me.asked.count, 1); yes(me.asked[0].contains("2 places"))
        var both = await gate.state.places; eq(both.map(\.permission), [.readWrite, .read])
        me.answer = false
        b.permission = .readWrite
        do { try await gate.savePlaces([a, b]); XCTFail("saved without a yes") } catch let e as GateError { eq(e.code, .notConfirmed) }
        both = await gate.state.places; eq(both[1].permission, .read, "a no changes neither")

        a.denied = [Place.exactly("notes/1.txt")]
        eq(a.blocker("notes/1.txt"), "notes/1.txt"); none(a.blocker("notes/2.txt"))
        yes(Place.blocks("notes", "notes/deep/1.txt")); no(Place.blocks("notes", "other/1.txt"))
        yes(Place.blocks(Place.exactly("odd*name"), "odd*name"))
    }
    func testNames() async throws {
        let found = try await gate.named("3.T", place.id, ""), all = try await gate.paths(place.id)
        eq(found.map(\.path), ["notes/3.txt"]); eq(all.count, 4)
    }
    func testPrice() {
        var m = ChatMessage(role: .assistant, text: "x", model: ModelInfo(provider: .claude, name: "claude-opus-5-5", title: "Opus", contextSize: nil), usage: Usage(input: 1_000_000, output: 100_000, cached: 500_000))
        XCTAssertEqual(Price.of(m) ?? 0, 2 + 0.1 + 2, accuracy: 0.001)
        m.model?.provider = .claudeCode
        none(Price.of(m), "a plan has no price for each reply")
    }
}
