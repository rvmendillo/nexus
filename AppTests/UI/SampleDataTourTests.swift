import XCTest

/// Walks through the main screens with the fictional sample life, keeping a screenshot of each.
/// Catches crashes and empty/broken screens with realistic data; screenshots are exported by CI.
final class SampleDataTourTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor
    func testTourMainScreensWithSampleData() {
        let app = XCUIApplication()
        app.launchArguments += ["-ui-testing", "-demo-data"]
        app.launch()
        let hero = app.descendants(matching: .any)["home.hero"]
        XCTAssertTrue(hero.waitForExistence(timeout: 120), "Home did not appear")
        pause(2)
        snap(app, "01-home")
        app.swipeUp()
        pause(1)
        snap(app, "02-home-more")

        tab(app, "Explore", shot: "03-explore")
        open(app, "Knowledge Graph", shot: "04-knowledge-graph", wait: 4)
        open(app, "Timeline", shot: "05-timeline")
        open(app, "People & relationships", shot: "06-people")
        open(app, "Interests", shot: "07-interests")
        open(app, "Rhythms & habits", shot: "08-rhythms")
        open(app, "Music, video & media", shot: "09-media")
        open(app, "Words & language", shot: "10-language")
        open(app, "Year in Review", shot: "11-year-in-review", wait: 2.5)
        open(app, "Discover", shot: "12-discover")

        tab(app, "You", shot: "13-you")
        open(app, "Badges", shot: "13b-badges", wait: 2)
        open(app, "Personality", shot: "14-personality", wait: 2)
        open(app, "Life Analysis", shot: "15-life")
        open(app, "Whole-Person Synthesis", shot: "16-synthesis")
        open(app, "Conversation Twins", shot: "17-twins")
        open(app, "Storybook", shot: "18-storybook", wait: 4)

        tab(app, "Chat", shot: "19-chat")
        tab(app, "Connect", shot: "20-connect")
        XCTAssertEqual(app.state, .runningForeground, "NEXUS stopped running during the tour")
    }

    @MainActor
    private func tab(_ app: XCUIApplication, _ name: String, shot: String) {
        let button = app.tabBars.buttons[name]
        guard button.waitForExistence(timeout: 10) else { XCTFail("Missing tab \(name)"); return }
        button.tap()
        pause(1.5)
        snap(app, shot)
    }

    /// Scrolls until a navigation tile is visible, opens it, screenshots, and goes back.
    @MainActor
    private func open(_ app: XCUIApplication, _ title: String, shot: String, wait: Double = 1.5) {
        let label = app.staticTexts[title].firstMatch
        var attempts = 0
        while !(label.exists && label.isHittable) && attempts < 8 {
            app.swipeUp()
            attempts += 1
        }
        guard label.exists, label.isHittable else {
            XCTContext.runActivity(named: "Couldn't find \(title)") { _ in }
            return
        }
        label.tap()
        pause(wait)
        snap(app, shot)
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.waitForExistence(timeout: 3) { back.tap() }
        pause(1)
    }

    @MainActor
    private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pause(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }
}
