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

    func addEmergencyContact() {
        present("Add contact")
        XCTAssertFalse(app.buttons["Continue"].firstMatch.isEnabled)
        XCTAssertTrue(app.staticTexts["Adding contacts won’t notify them."].exists)
        tap("Add contact")
        tap("Continue")
    }

    func setupPuck() {
        app.launchArguments = ["-uiTest", "-fresh"]
        app.launch()
        tap("Get started")
        tap("Allow Screen Time")
        tap("Choose apps")
        present("Save")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        tap("Social")
        tap("Save")
        addEmergencyContact()
        tap("Scan to pair")
        tap("Sticker A")
        present("Scan Mac QR code")
        tap("Not now")
        present("Scan to block")
    }

    func testReplayOnOpen() {
        setupPuck()
        app.terminate()
        app.launchArguments = ["-uiTest", "-replaySetup"]
        app.launch()
        present("Skip walkthrough")
        tap("Get started")
        tap("Continue")
        tap("Choose apps")
        tap("Videos")
        tap("Done")
        tap("Continue")
        tap("Finish")
        tap("Not now")
        present("Scan to block")
        let tabs = ["tab.home", "tab.apps", "tab.metrics", "tab.friends"].map { app.buttons[$0].firstMatch.frame.midX }
        XCTAssertEqual(tabs, tabs.sorted())
        tap("tab.apps")
        XCTAssertTrue(app.staticTexts["Community"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["Videos"].exists)
        tap("tab.metrics")
        XCTAssertTrue(app.staticTexts["Metrics"].waitForExistence(timeout: 6))
        tap("tab.home")
        XCUIDevice.shared.press(.home)
        app.activate()
        tap("Skip walkthrough")
        tap("Scan to block")
        tap("Sticker A")
        present("Scan to unblock")
        XCUIDevice.shared.press(.home)
        app.activate()
        present("Scan to unblock")
        XCTAssertFalse(app.buttons["Skip walkthrough"].exists)
        tap("Scan to unblock")
        tap("Sticker A")
        present("Scan to block")
    }

    func testReplayLeavesSessionUnchanged() {
        setupPuck()
        tap("Scan to block")
        tap("Sticker A")
        present("Scan to unblock")
        tap("Replay lock animation")
        present("Scan to unblock")
        XCTAssertTrue(app.staticTexts["clock"].exists)
        tap("tab.home")
        tap("Profile")
        XCTAssertTrue(app.switches["Haptics"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.switches["10-second rings"].exists)
        tap("Close")
        tap("Scan to unblock")
        tap("Sticker A")
        present("Scan to block")
        tap("Replay unlock animation")
        present("Scan to block")
        XCTAssertFalse(app.staticTexts["clock"].exists)
    }

    func testActivityPreview() {
        setupPuck()
        tap("Scan to block")
        tap("Sticker A")
        tap("Scan to unblock")
        tap("Sticker A")
        tap("tab.metrics")
        present("share.session")
        XCTAssertEqual(app.buttons.matching(identifier: "share.session").count, 1)
        func switchPreview() {
            tap("tab.home")
            tap("Profile")
            let toggle = app.switches["Activity preview"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            if !toggle.isHittable { app.swipeUp() }
            toggle.tap()
            tap("Close")
            tap("tab.metrics")
        }
        switchPreview()
        XCTAssertFalse(app.buttons["Sample"].exists)
        present("Earlier weeks")
        tap("Highlights")
        tap("Share highlights")
        tap("Weekly recap")
        XCTAssertTrue(app.staticTexts["Sample preview"].waitForExistence(timeout: 6))
        present("Share badge")
        present("Messages")
        tap("Done")
        tap("Close")
        tap("Close")
        switchPreview()
        present("share.session")
        XCTAssertEqual(app.buttons.matching(identifier: "share.session").count, 1)
        XCTAssertFalse(app.buttons["Earlier weeks"].exists)
    }

    func testHighlights() {
        app.launchArguments = ["-uiTest", "-fresh", "-historyFixture"]
        app.launch()
        present("Highlights")
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }
        capture("Activity")
        tap("Highlights")
        present("Share highlights")
        present("Next record")
        tap("Next record")
        tap("Previous record")
        XCTAssertFalse(app.buttons["Next week"].isEnabled)
        tap("Previous week")
        XCTAssertTrue(app.buttons["Next week"].isEnabled)
        capture("Highlights")
        tap("Share highlights")
        present("Weekly recap")
        capture("Gallery")
        XCTAssertFalse(app.staticTexts["Earned medals"].exists)
        app.buttons["Weekly recap"].firstMatch.swipeLeft()
        present("Longest session")
        capture("Record")
        tap("Longest session")
        present("Messages")
        tap("Share badge")
        let share = app.otherElements["ActivityListView"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 6) || app.buttons["Copy"].exists || app.buttons["Save Image"].exists)
        app.swipeDown()
        tap("Done")
        tap("Close")
        tap("Next week")
        present("Focus time milestones")
        if !app.buttons["Focus time milestones"].isHittable { app.swipeUp() }
        tap("Focus time milestones")
        XCTAssertTrue(app.staticTexts["1 hour"].waitForExistence(timeout: 5))
        capture("Milestones")
        tap("Close")
        tap("Close")
        present("Highlights")
    }

    func testActivity() {
        app.launchArguments = ["-uiTest", "-fresh", "-historyFixture"]
        app.launch()
        present("Earlier weeks")
        let grid = XCTAttachment(screenshot: app.screenshot())
        grid.name = "Activity grid"
        grid.lifetime = .keepAlways
        add(grid)
        for weekday in ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"] {
            XCTAssertTrue(app.staticTexts[weekday].firstMatch.waitForExistence(timeout: 5))
        }
        app.staticTexts["Wednesday"].firstMatch.swipeRight()
        present("Today")
        tap("Today")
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

    func testRequests() {
        setupPuck()
        tap("tab.friends")
        present("Accept")
        XCTAssertTrue(app.staticTexts["@alex_runs"].exists)
        XCTAssertTrue(app.staticTexts["@alex_reads"].exists)
        tap("Accept")
        present("Friend options")
        XCTAssertTrue(app.staticTexts["On Puck"].firstMatch.waitForExistence(timeout: 6))
        present("Add a new friend")
        let addFriend = app.buttons["Add a new friend"].firstMatch
        let firstFriend = app.buttons["@alex_runs"].firstMatch
        XCTAssertTrue(firstFriend.waitForExistence(timeout: 6))
        XCTAssertLessThan(addFriend.frame.midX, firstFriend.frame.midX)
        XCTAssertEqual(addFriend.frame.midY, firstFriend.frame.midY, accuracy: 4)
        tap("Add a new friend")
        present("Claim username")
        tap("Close")
        XCTAssertFalse(app.buttons["Remove friend"].exists)
        tap("Decline")
        XCTAssertTrue(app.staticTexts["@alex_reads"].waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["Both active"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Active days"].firstMatch.exists)
        app.swipeUp()
        present("Next record")
        present("Focus time medals")
        tap("tab.home")
        tap("Profile")
        present("Edit profile")
        XCTAssertFalse(app.buttons["Accept"].exists)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.035, dy: 0.46))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.84, dy: 0.46)))
        present("Profile")
        tap("tab.apps")
        present("mode.menu")
    }

    func testModesAndProfile() {
        setupPuck()
        tap("tab.apps")
        XCTAssertFalse(app.buttons["New mode"].exists)
        tap("mode.menu")
        tap("New mode")
        present("Work")
        let editor = XCTAttachment(screenshot: app.screenshot())
        editor.name = "New mode"
        editor.lifetime = .keepAlways
        add(editor)
        tap("Work")
        XCTAssertTrue(app.buttons["Work"].firstMatch.isSelected)
        tap("Choose apps")
        present("Save")
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        tap("Videos")
        tap("Save")
        present("mode.menu")
        XCTAssertTrue(app.staticTexts["Videos"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Community"].exists)
        app.terminate()
        app.launchArguments = ["-uiTest"]
        app.launch()
        present("Scan to block")
        let screen = XCTAttachment(screenshot: app.screenshot())
        screen.name = "Home with Work selected"
        screen.lifetime = .keepAlways
        add(screen)
        tap("tab.apps")
        XCTAssertTrue(app.staticTexts["Videos"].waitForExistence(timeout: 5))
        tap("mode.menu")
        present("mode.choice.Home")
        let modes = XCTAttachment(screenshot: app.screenshot())
        modes.name = "Switch modes"
        modes.lifetime = .keepAlways
        add(modes)
        tap("Options for Work")
        present("Name and emoji")
        tap("Options for Work")
        tap("mode.choice.Home")
        tap("Select")
        XCTAssertTrue(app.staticTexts["Community"].waitForExistence(timeout: 6))
        tap("tab.home")
        tap("Scan to block")
        tap("Sticker A")
        present("Scan to unblock")
        present("Profile")
        tap("mode.menu")
        present("Edit selection")
        XCTAssertFalse(app.buttons["Edit selection"].firstMatch.isEnabled)
        XCTAssertFalse(app.buttons["Back to session"].exists)
        XCTAssertFalse(app.buttons["mode.menu"].firstMatch.isEnabled)
        tap("tab.home")
        tap("Profile")
        tap("Edit profile")
        present("Choose photo")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Sam")
        tap("Save changes")
        tap("Close")
        tap("tab.friends")
        present("Add a new friend")
        XCTAssertFalse(app.buttons["Share friend link"].exists)
        tap("Add a new friend")
        present("Claim username")
        tap("Close")
        let profile = XCTAttachment(screenshot: app.screenshot())
        profile.name = "Friends"
        profile.lifetime = .keepAlways
        add(profile)
        tap("tab.home")
        tap("Scan to unblock")
        tap("Sticker A")
        present("Scan to block")
    }

    func testRoundTrip() {
        setupPuck()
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
        present("Edit selection")
        XCTAssertFalse(app.buttons["Edit selection"].firstMatch.isEnabled)
        XCTAssertFalse(app.buttons["Back to session"].exists)
        tap("tab.home")
        tap("Scan to unblock")
        tap("Sticker A")
        present("Scan to block")
        tap("tab.metrics")
        present("share.session")
        XCTAssertFalse(app.staticTexts["Ended by scan"].exists)
        tap("share.session")
        present("Share badge")
        tap("Done")
        tap("Share streak")
        present("Share badge")
        tap("Done")
        tap("tab.home")
        tap("Profile")
        present("Edit profile")
        present("Close")
    }

    func testBackupAndGroups() {
        setupPuck()
        XCTAssertFalse(app.buttons["How to use Puck"].exists)
        tap("tab.apps")
        XCTAssertTrue(app.staticTexts["Community"].waitForExistence(timeout: 6))
        tap("Social")
        XCTAssertTrue(app.staticTexts["Community"].waitForNonExistence(timeout: 6))
        tap("Social")
        tap("tab.home")
        tap("Profile")
        tap("Add Puck")
        tap("Scan to pair")
        tap("Sticker A")
        tap("OK")
        tap("Add Puck")
        tap("Scan to pair")
        tap("Sticker B")
        tap("OK")
        present("Options for Puck 2")
        tap("Close")
        for (start, stop) in [("Sticker B", "Sticker A"), ("Sticker A", "Sticker B")] {
            tap("Scan to block")
            tap(start)
            tap("Scan to unblock")
            tap(stop)
        }
        tap("Profile")
        tap("Options for Puck 2")
        tap("Remove")
        tap("Remove Puck")
        present("Add Puck")
        tap("Close")
        tap("Scan to block")
        tap("Sticker B")
        tap("OK")
        present("Scan to block")
    }

    func testMacConnectedPage() {
        app.launchArguments = ["-uiTest", "-historyFixture", "-previewMacPanel", "-macLinked"]
        app.launch()
        let heading = app.staticTexts["Mac connected"]
        XCTAssertTrue(heading.waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts.firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Puck paired"].exists)
        XCTAssertFalse(app.buttons["Scan Mac QR code"].exists)
        tap("Continue")
        XCTAssertTrue(heading.waitForNonExistence(timeout: 6))
        present("tab.home")
    }

    func testPaperAndMac() {
        app.launchArguments = ["-uiTest","-fresh"]
        app.launch()
        tap("Get started")
        tap("Allow Screen Time")
        tap("Choose apps")
        tap("Social")
        tap("Save")
        addEmergencyContact()
        tap("Print a paper Puck")
        present("Print my Puck")
        tap("Close")
        tap("Scan to pair")
        tap("Sticker A")
        tap("Not now")
        tap("tab.home")
        tap("Profile")
        tap("Connect Mac")
        present("Scan Mac QR code")
        present("Use a pairing code")
        // The underlying profile drawer has its own Close button.
        tap("xmark")
        XCTAssertTrue(app.buttons["Scan Mac QR code"].waitForNonExistence(timeout: 6))
        tap("Accountability")
        present("Add contact")
        present("Save contacts")
        tap("Remove Test contact 1")
        XCTAssertFalse(app.buttons["Save contacts"].isEnabled)
        tap("Close")
    }

    func testRecoveryAndReplacement() {
        setupPuck()
        tap("Scan to block")
        tap("Sticker A")
        tap("tab.home")
        tap("Profile")
        app.swipeUp()
        tap("Lost your Puck?")
        present("Take a photo")
        XCTAssertFalse(app.buttons["I need a private unlock"].exists)
        tap("Close")
        tap("Close")
        tap("Scan to unblock")
        tap("Sticker A")
        XCTAssertTrue(app.descendants(matching:.any)["session.duration"].waitForExistence(timeout:4))
        tap("tab.home")
        tap("Profile")
        tap("Add Puck")
        tap("Scan to pair")
        tap("Sticker B")
        tap("OK")
        tap("Close")
        tap("Scan to block")
        tap("Sticker B")
        tap("tab.home")
        tap("Profile")
        app.swipeUp()
        tap("Simulate revoked access")
        tap("Allow Screen Time")
        present("Choose apps")
    }
}
#endif
