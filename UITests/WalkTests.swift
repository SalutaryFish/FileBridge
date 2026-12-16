import XCTest
final class WalkTests: XCTestCase {
    func shot(_ n: String) { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/fb/\(n).png")) }
    func testWalk() throws {
        let app = XCUIApplication(); app.launchArguments = ["-setupDone", "YES", "-fbTrial"]; app.launch()
        let t = app.descendants(matching: .any).matching(identifier: "terminal").firstMatch
        XCTAssertTrue(t.waitForExistence(timeout: 120)); sleep(15); shot("before")
        t.tap(); sleep(6); shot("after")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
