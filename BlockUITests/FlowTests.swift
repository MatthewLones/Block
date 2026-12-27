import XCTest

#if targetEnvironment(simulator)
@MainActor final class FlowTests: XCTestCase {
    let app = XCUIApplication()
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func tap(_ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), "Missing \(name)")
        button.tap()
    }

    func present(_ name: String) {
        XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 8), "Missing \(name)")
    }

    func setupBlock() {
        app.launchArguments = ["-uiTest", "-fresh"]
        app.launch()
        tap("Get started")
        tap("Allow Screen Time")
        tap("Choose apps")
        present("Save")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        tap("Social")
        tap("Save")
        tap("Scan to pair")
        tap("Sticker A")
        tap("OK")
        present("Scan to block")
    }

    func testReplayLeavesSessionUnchanged() {
        setupBlock()
        tap("Scan to block")
        tap("Sticker A")
        present("Scan to unblock")
        tap("Replay lock animation")
        present("Scan to unblock")
        XCTAssertTrue(app.staticTexts["clock"].exists)
        tap("tab.settings")
        XCTAssertTrue(app.switches["10-second rings"].waitForExistence(timeout: 6))
        tap("tab.home")
        tap("Scan to unblock")
        tap("Sticker A")
        present("Scan to block")
        tap("Replay unlock animation")
        present("Scan to block")
        XCTAssertFalse(app.staticTexts["clock"].exists)
    }

    func testActivity() {
        app.launchArguments = ["-uiTest", "-fresh", "-historyFixture"]
        app.launch()
        present("Earlier weeks")
        let grid = XCTAttachment(screenshot: app.screenshot())
        grid.name = "Activity grid"
        grid.lifetime = .keepAlways
        add(grid)
        tap("Earlier weeks")
        present("Today")
        tap("Today")
        tap("share.session")
        present("Share badge")
        let card = XCTAttachment(screenshot: app.screenshot())
        card.name = "Share card"
        card.lifetime = .keepAlways
        add(card)
        tap("Done")
        app.swipeUp()
        tap("Show more (6)")
        XCTAssertFalse(app.buttons["Show more (6)"].exists)
    }

    func testRoundTrip() {
        setupBlock()
        tap("Scan to block")
        tap("Cancel")
        tap("Scan to block")
        tap("Sticker A")
        present("Scan to unblock")
        app.terminate()
        app.launchArguments = ["-uiTest"]
        app.launch()
        tap("Scan to unblock")
        tap("Sticker B")
        tap("OK")
        present("Scan to unblock")
        tap("tab.apps")
        present("Back to session")
        XCTAssertFalse(app.buttons["Edit selection"].exists)
        tap("Back to session")
        tap("Scan to unblock")
        tap("Sticker A")
        present("Scan to block")
        tap("tab.activity")
        present("share.session")
        XCTAssertFalse(app.staticTexts["Ended by scan"].exists)
        tap("share.session")
        present("Share badge")
        tap("Done")
        tap("Share streak")
        present("Share badge")
        tap("Done")
        tap("Friends")
        present("Done")
    }

    func testBackupAndGroups() {
        setupBlock()
        XCTAssertFalse(app.buttons["How to use Block"].exists)
        tap("tab.apps")
        XCTAssertTrue(app.staticTexts["Community"].waitForExistence(timeout: 6))
        tap("Social")
        XCTAssertTrue(app.staticTexts["Community"].waitForNonExistence(timeout: 6))
        tap("Social")
        tap("tab.settings")
        tap("Pair a spare")
        tap("Sticker A")
        tap("OK")
        tap("Pair a spare")
        tap("Sticker B")
        tap("OK")
        present("Remove spare sticker")
        tap("tab.home")
        tap("Scan to block")
        tap("Sticker B")
        tap("OK")
        tap("Scan to block")
        tap("Sticker A")
        tap("Scan to unblock")
        tap("Sticker B")
        present("Scan to block")
        tap("tab.settings")
        tap("Remove spare sticker")
        tap("Remove spare")
        present("Pair a spare")
    }

    func testRecoveryAndReplacement() {
        setupBlock()
        tap("Scan to block")
        tap("Sticker A")
        tap("Lost your Block?")
        tap("Unblock now")
        tap("tab.settings")
        tap("Replace sticker")
        tap("Scan new sticker")
        tap("Sticker B")
        tap("OK")
        tap("Scan to block")
        tap("Sticker B")
        tap("tab.settings")
        tap("Simulate revoked access")
        tap("Allow Screen Time")
        present("Choose apps")
    }
}
#endif
