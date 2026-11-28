import XCTest

final class LaunchSmokeTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor
    func testLaunchShowsHomeAndAllTabsOpen() {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        // Splash → Home
        let hero = app.descendants(matching: .any)["home.hero"]
        XCTAssertTrue(hero.waitForExistence(timeout: 40), "Home screen did not appear after the splash screen")
        for tab in ["Explore", "Chat", "You", "Connect", "Home"] {
            let button = app.tabBars.buttons[tab]
            XCTAssertTrue(button.waitForExistence(timeout: 10), "Missing tab \(tab)")
            button.tap()
        }
        app.tabBars.buttons["Chat"].tap()
        let input = app.descendants(matching: .any)["chat.input"]
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        app.tabBars.buttons["Connect"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["connect.importFiles"].waitForExistence(timeout: 10))
    }
}
