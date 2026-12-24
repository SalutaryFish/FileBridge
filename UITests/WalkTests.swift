import XCTest

/// Walks through the app in the Simulator the way a person would, while a script on the Mac plays
/// the computer on the other end of the bridge. Runs from .github/workflows/screens.yml.
final class WalkTests: XCTestCase {
    let app = XCUIApplication()
    let dir = "/tmp/fb"

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/shots/\(name).png"))
    }
    private func tell(_ name: String, _ text: String) { try? text.write(toFile: "\(dir)/\(name)", atomically: true, encoding: .utf8) }
    @discardableResult private func see(_ e: XCUIElement, _ what: String, _ wait: Double = 12) -> XCUIElement {
        if !e.waitForExistence(timeout: wait) { shot("missing"); tell("missing.txt", app.debugDescription); XCTFail("Not on screen: \(what)") }
        return e
    }
    /// The screen in front. The ones under it stay alive, and would be found too.
    private var page: XCUIElement { let f = app.otherElements["front"].firstMatch; return f.exists ? f : app }
    private func button(_ t: String) -> XCUIElement { page.buttons[t].firstMatch }
    private func text(_ t: String) -> XCUIElement { page.staticTexts[t].firstMatch }
    /// A row of a list: a button with these words somewhere in it.
    private func row(_ t: String) -> XCUIElement { page.buttons.matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
    private func anything(_ t: String) -> XCUIElement { page.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", t)).firstMatch }
    /// Menus, the sides and the notices are not part of a screen.
    private func over(_ t: String) -> XCUIElement { app.buttons[t].firstMatch }
    private func side(_ t: String) -> XCUIElement { app.staticTexts[t].firstMatch }
    /// Some tabs are under More.
    private func tab(_ t: String) {
        let e = app.buttons["tab-\(t)"]
        if !e.waitForExistence(timeout: 3) { see(app.buttons["tab-More"], "More").tap() }
        see(e, "tab \(t)").tap()
    }
    private func pull(_ x1: CGFloat, _ x2: CGFloat, y: CGFloat = 0.45) {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: .init(dx: x1, dy: y))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: .init(dx: x2, dy: y)), withVelocity: 600, thenHoldForDuration: 0.1)
        sleep(1)
    }
    /// The Simulator sometimes misses a quick edge swipe over text. A person would swipe again.
    private func goBack(to e: XCUIElement, _ what: String) {
        pull(0.01, 0.8)
        if !e.waitForExistence(timeout: 5) { shot("swipe-missed"); pull(0.01, 0.8) }
        see(e, what)
    }
    /// The simulated face sometimes looks away. Ask again, as a person would.
    private func press(_ e: @autoclosure () -> XCUIElement, until done: XCUIElement, _ what: String) {
        for _ in 0..<3 where !done.exists { if e().exists { e().tap() }; _ = done.waitForExistence(timeout: 15) }
        see(done, what)
    }

    func testWalk() throws {
        continueAfterFailure = false
        app.launch()
        see(text("Connect an agent"), "first screen", 40); sleep(1); shot("01-first-screen")

        // A computer.
        button("Connect a computer").tap()
        see(text("Use the agent you already pay for"), "bridge welcome"); shot("02-bridge")
        button("Add a computer").tap()
        let name = see(app.textFields["Name, like Work laptop"], "name field"); name.tap(); name.typeText("Test Mac")
        button("Get a code").tap()
        let code = see(app.staticTexts["code"], "code", 20)
        sleep(1); shot("03-code"); tell("code", code.label)
        button("Done").tap()
        see(anything("On while File-Bridge stays open"), "bridge on"); sleep(1); shot("04-bridge-on")

        // A place, and what agents may do in it.
        tab("Access")
        see(text("Choose what agents may open"), "access welcome"); shot("05-access")
        button("Add a place").tap()
        see(button("Check what this device allows"), "adding a place").tap(); sleep(1); shot("06-new-place")
        let field = page.textFields["/full/path/to/a/folder"]
        field.tap(); field.typeText("\(dir)/files")
        press(button("Add"), until: button("Ask"), "the place's levels")
        press(button("Ask"), until: anything("Every change waits for your yes"), "the place asks"); sleep(1); shot("07-place")
        goBack(to: anything("1 of 1 places open to agents"), "Access after a back swipe"); shot("08-access-list")

        // Files: into the folder, make a file, take it back.
        tab("Files")
        see(row("files"), "the place in Files").tap()
        see(row("plan.txt"), "the folder", 20); sleep(1); shot("09-folder")
        button("Details").tap(); see(side("Agents"), "details"); sleep(1); shot("10-details")
        over("Close").tap(); sleep(1)
        button("More").tap(); see(over("New folder"), "the folder menu"); sleep(1); shot("11-folder-menu"); over("New folder").tap()
        let named = see(app.textFields["Name of the folder"], "the name of the folder"); named.tap(); named.typeText("drafts"); button("Save").tap()
        see(row("drafts"), "the new folder"); XCTAssertTrue(FileManager.default.fileExists(atPath: "\(dir)/files/drafts"), "the folder is on disk")
        row("Recent").tap(); see(anything("Changed in the last two weeks"), "a quick view"); see(row("plan.txt"), "the recent file", 20); shot("12-recent")
        goBack(to: row("drafts"), "the folder after the quick view")

        tell("ready", "1") // The script now asks to change a file.
        tab("Review")
        see(text("Waiting for you"), "a change to approve", 40); sleep(1); shot("13-review")
        see(row("plan.txt"), "the change").tap()
        see(button("Approve"), "the change opened"); sleep(1); shot("14-change")
        press(button("Approve"), until: text("Today"), "the finished change in the list"); sleep(1); shot("15-review-done")
        row("plan.txt").tap()
        see(button("Undo"), "the saved change"); sleep(1); shot("16-saved")

        // The changed file opens from here, and can be edited. Going back returns to the change.
        button("More").tap(); see(over("Open the file"), "the change's menu").tap()
        let shown = see(page.textViews.firstMatch, "the file viewer", 20)
        XCTAssertTrue((shown.value as? String ?? "").contains("Launch on Friday"), "the viewer shows the edited file"); shot("17-file")
        button("Edit").tap(); sleep(1); app.typeText("Mine. "); sleep(1); shot("18-editing"); button("Done").tap(); sleep(2)
        let now = (try? String(contentsOfFile: "\(dir)/files/plan.txt", encoding: .utf8)) ?? ""
        XCTAssertTrue(now.contains("Mine. ") && now.contains("Launch on Friday"), "the edit was saved: \(now)")
        goBack(to: button("Undo"), "the change after leaving the file")
        goBack(to: text("Today"), "Review after leaving the change")
        pull(0.3, 0.95); see(side("Filters"), "the filters"); shot("19-filters"); pull(0.7, 0.05)
        XCTAssertFalse(side("Filters").exists, "the filters should have closed")

        // Folders say who was busy in them.
        tab("Files"); sleep(1); shot("20-marks")
        if button("Back").exists { button("Back").tap(); sleep(1) }
        shot("21-places")

        // Chat: the list from the left, usage from the right, then along the tab bar.
        tab("Chat"); sleep(1); shot("22-chat")
        pull(0.3, 0.95); see(app.textFields["Search chats"], "chat list"); shot("23-chats"); pull(0.7, 0.05)
        XCTAssertFalse(app.textFields["Search chats"].exists, "the list should have closed")
        pull(0.7, 0.05); see(side("Memory of this chat").exists ? side("Memory of this chat") : side("This chat"), "usage"); shot("24-usage"); pull(0.3, 0.95)
        XCTAssertFalse(side("This chat").exists, "usage should have closed")
        pull(0.8, 0.3, y: 0.935)
        see(text("Run your agent on this phone"), "Terminal after swiping the tab bar")
        pull(0.01, 0.12)
        see(text("Run your agent on this phone"), "still Terminal after a short swipe")

        // Settings, and the Claude plan, which is off until asked for.
        tab("Settings"); see(app.textFields["Find a setting"], "settings"); shot("25-settings")
        for page in ["look", "tabs", "files", "marks", "usage", "agents"] {
            see(app.buttons["settings-\(page)"], page).tap(); sleep(1); shot("26-\(page)")
            goBack(to: app.textFields["Find a setting"], "settings after \(page)")
        }
        app.buttons["settings-chat"].tap()
        let plan = see(app.switches["use-claude-code"], "the Claude plan")
        plan.coordinate(withNormalizedOffset: .init(dx: 0.93, dy: 0.5)).tap(); sleep(1)
        if plan.value as? String != "1" { plan.tap(); sleep(1) }
        XCTAssertEqual(plan.value as? String, "1", "the option is on"); shot("27-claude-plan")

        // Half-typed text stays when you look at another tab.
        tab("Chat")
        see(row("Opus"), "a model of Claude Code")
        let box = see(page.textViews.firstMatch.exists ? page.textViews.firstMatch : page.textFields.firstMatch, "message box")
        box.tap(); box.typeText("/"); sleep(1); shot("28-commands"); box.typeText(XCUIKeyboardKey.delete.rawValue)
        box.typeText("half a thought"); tab("Review"); sleep(1); tab("Chat")
        XCTAssertTrue(app.debugDescription.contains("half a thought")); shot("29-chat")

        // Linux on the phone: reach File-Bridge from inside it, then install and run the real Claude Code.
        tab("Terminal")
        see(button("Start Linux"), "Start Linux").tap()
        // Setting up downloads Alpine and makes the disk; how long that takes depends on the network.
        let settingUp = text("Setting up happens once and needs the internet.")
        for _ in 0..<120 where settingUp.exists { sleep(5); shot("30-setting-up") }
        let term = see(app.descendants(matching: .any).matching(identifier: "terminal").firstMatch, "the terminal", 120)
        for _ in 0..<24 where !term.isHittable { sleep(5) }
        sleep(15); shot("31-terminal")
        term.tap(); sleep(2)
        app.typeText("curl -s -H \"Authorization: Bearer $FB_MCP_CODE\" -H 'Content-Type: application/json' -d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"inspect\",\"arguments\":{}}}' \"$FB_MCP_URL\" | curl -s --data-binary @- http://100.115.92.1:9999/places\n")
        // A file out of a place and into Linux, with the fb command.
        app.typeText("fb get files/plan.txt && curl -s --data-binary @plan.txt http://100.115.92.1:9999/fb\n")
        app.typeText("install-claude && claude --version | curl -s --data-binary @- http://100.115.92.1:9999/claude\n")
        for _ in 0..<60 where !FileManager.default.fileExists(atPath: "\(dir)/linux-claude") { sleep(5); shot("32-installing") }
        sleep(2); shot("33-claude-installed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: "\(dir)/linux-claude"), "Claude Code did not run in Linux")

        // A chat on Claude Code. Nobody is signed in here, and hearing exactly that proves the way there and back.
        tab("Chat"); button("Send").tap(); sleep(2); shot("34-asking")
        see(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Claude Code is not signed in")).firstMatch, "Claude Code's answer in the chat", 180); shot("35-not-signed-in")
        // The chat still works after it.
        see(button("Send"), "the message box is free again", 20)
        see(button("Ask again"), "a way to ask again")
        XCTAssertFalse(anything("Please run /login").exists, "Claude Code's own notice is not shown as a reply")
        tell("finished", "1")
    }
}
