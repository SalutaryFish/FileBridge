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
        if !e.waitForExistence(timeout: wait) { shot("missing"); XCTFail("Not on screen: \(what)") }
        return e
    }
    private func button(_ t: String) -> XCUIElement { app.buttons[t].firstMatch }
    private func text(_ t: String) -> XCUIElement { app.staticTexts[t].firstMatch }
    private func tab(_ t: String) { see(app.buttons["tab-\(t)"], "tab \(t)").tap() }
    private func pull(_ x1: CGFloat, _ x2: CGFloat, y: CGFloat = 0.45) {
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: .init(dx: x1, dy: y))
            .press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: .init(dx: x2, dy: y)), withVelocity: 600, thenHoldForDuration: 0.1)
        sleep(1)
    }

    func testWalk() throws {
        continueAfterFailure = false
        app.launch()
        see(text("Connect an agent"), "first screen", 40); sleep(1); shot("1-first-screen")

        button("Connect a computer").tap()
        see(text("Use the agent you already pay for"), "bridge welcome"); shot("2-bridge")
        button("Add a computer").tap()
        let name = see(app.textFields["Name, like Work laptop"], "name field"); name.tap(); name.typeText("Test Mac")
        button("Get a code").tap()
        let code = see(app.staticTexts["code"], "code", 20)
        sleep(1); shot("3-code"); tell("code", code.label)
        button("Done").tap()
        see(text("Bridge is on"), "bridge on"); sleep(1); shot("4-bridge-on")

        tab("Access")
        button("Check what this device allows").tap(); sleep(1); shot("5-any-file")
        let field = app.textFields["/full/path/to/a/folder"]
        field.tap(); field.typeText("\(dir)/files"); button("Add").tap()
        for _ in 0..<4 where !button("Read and write").isHittable { app.swipeDown() }
        see(button("Read and write"), "place rules", 20)
        // The simulated face sometimes looks away. Ask again, as a person would.
        let writing = app.switches["Ask me before every change"]
        for _ in 0..<3 where !writing.exists { button("Read and write").tap(); _ = writing.waitForExistence(timeout: 15) }
        see(writing, "read and write"); shot("6-place")

        tell("ready", "1") // The script now asks to change a file.
        tab("Review")
        see(button("Approve"), "a change to approve", 40); sleep(1); shot("7-approve")
        for _ in 0..<3 where !button("Undo").exists { button("Approve").tap(); _ = button("Undo").waitForExistence(timeout: 15) }
        see(button("Undo"), "the finished change"); sleep(1); shot("8-done")

        // The changed file opens from Review, as it is now, and a back swipe returns.
        text("Edit plan.txt").tap()
        let shown = see(app.textViews.firstMatch, "the file viewer", 20)
        XCTAssertTrue((shown.value as? String ?? "").contains("Launch on Friday"), "the viewer shows the edited file"); shot("8b-file")
        pull(0.01, 0.8)
        // The Simulator sometimes misses a quick edge swipe over text. A person would swipe again.
        if !button("Undo").waitForExistence(timeout: 5) { shot("8c-swipe-missed"); pull(0.01, 0.8) }
        see(button("Undo"), "Review after leaving the file")

        // Back from the edge, back from the middle, then the list, then the tab bar.
        pull(0.01, 0.8)
        see(text("What agents may open, and how"), "Access after an edge swipe"); shot("9-back-edge")
        // Browsing a place, and back.
        button("Browse files").tap()
        see(text("plan.txt"), "the folder viewer", 20); sleep(1); shot("9b-folder")
        pull(0.01, 0.8)
        if !text("What agents may open, and how").waitForExistence(timeout: 5) { shot("9c-swipe-missed"); pull(0.01, 0.8) }
        see(text("What agents may open, and how"), "Access after leaving the folder")
        pull(0.4, 0.95)
        see(text("Bridge is on"), "Bridge after a swipe from the middle")
        tab("Chat"); pull(0.3, 0.95)
        see(app.textFields["Search chats"], "chat list"); shot("10-drawer")
        pull(0.7, 0.05)
        XCTAssertFalse(app.textFields["Search chats"].exists, "the list should have closed")
        XCTAssertFalse(app.debugDescription.contains("value: Find"), "the swipe pressed a button on its way")
        pull(0.8, 0.3, y: 0.935)
        see(text("Run your agent on this phone"), "Terminal after swiping the tab bar")
        pull(0.01, 0.12)
        see(text("Run your agent on this phone"), "still Terminal after a short swipe")

        // Half-typed text stays when you look at another tab.
        tab("Chat")
        let box = see(app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields["Ask about your files"], "message box")
        box.tap(); box.typeText("half a thought"); tab("Safety"); sleep(1); shot("11-safety"); tab("Chat")
        XCTAssertTrue(app.debugDescription.contains("half a thought")); shot("12-chat")

        // Linux on the phone: reach File-Bridge from inside it, then install and run the real Claude Code.
        tab("Terminal")
        see(button("Start Linux"), "Start Linux").tap()
        // Setting up downloads Alpine and makes the disk; how long that takes depends on the network.
        let settingUp = text("Setting up happens once and needs the internet.")
        for _ in 0..<120 where settingUp.exists { sleep(5); shot("13a-setting-up") }
        let term = see(app.descendants(matching: .any).matching(identifier: "terminal").firstMatch, "the terminal", 120)
        for _ in 0..<24 where !term.isHittable { sleep(5) }
        sleep(15); shot("13-terminal")
        term.tap(); sleep(2)
        app.typeText("curl -s -H \"Authorization: Bearer $FB_MCP_CODE\" -H 'Content-Type: application/json' -d '{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"inspect\",\"arguments\":{}}}' \"$FB_MCP_URL\" | curl -s --data-binary @- http://100.115.92.1:9999/places\n")
        // A file out of a place and into Linux, with the fb command.
        app.typeText("fb get files/plan.txt && curl -s --data-binary @plan.txt http://100.115.92.1:9999/fb\n")
        app.typeText("install-claude && claude --version | curl -s --data-binary @- http://100.115.92.1:9999/claude\n")
        for _ in 0..<60 where !FileManager.default.fileExists(atPath: "\(dir)/linux-claude") { sleep(5); shot("14-installing") }
        sleep(2); shot("15-claude-installed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: "\(dir)/linux-claude"), "Claude Code did not run in Linux")
        tell("finished", "1")
    }
}
