import XCTest
final class WalkTests: XCTestCase {
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/fb/\(n).png")) }
    func testWalk() throws {
        let app = XCUIApplication(); app.launchArguments = ["-setupDone", "YES", "-fbTrial"]; app.launch()
        let t = app.descendants(matching: .any).matching(identifier: "terminal").firstMatch
        XCTAssertTrue(t.waitForExistence(timeout: 120)); sleep(15); shot("before")
        t.tap(); sleep(6); shot("after")
        app.typeText("echo tapped-$((40+2)) && uname -m\n"); sleep(4); shot("typed")
        t.tap(); sleep(2); t.doubleTap(); sleep(2); t.swipeUp(); sleep(1); t.press(forDuration: 1.2); sleep(2); shot("touched")
        for b in ["tab-Chat", "tab-Terminal"] { app.buttons[b].tap(); sleep(2) }
        t.tap(); sleep(2); shot("back")
        XCTAssertFalse(FileManager.default.fileExists(atPath: "/tmp/fb/caught.txt"), "the app threw")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
