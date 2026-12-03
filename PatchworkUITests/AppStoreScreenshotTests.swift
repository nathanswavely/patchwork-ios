// SPDX-License-Identifier: MPL-2.0

import XCTest

/// The App Store screenshots, taken from the fictional sample quilt as a
/// signed-in member of Common Thread Studio. It runs only when asked:
///
///     TEST_RUNNER_SCREENSHOT_DIR=/path/to/folder xcodebuild test \
///       -only-testing:PatchworkUITests/AppStoreScreenshotTests …
///
/// Each screen is written into that folder as a PNG at the device's full
/// resolution. Without the variable the test skips, so the Smoke and Full
/// plans pass straight over it. Set the simulator's status bar first
/// (`xcrun simctl status_bar … override`): the screenshot includes it.
final class AppStoreScreenshotTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let path = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_SCREENSHOT_DIR to take the App Store screenshots.")
        }
        folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func testAppStoreScreenshots() throws {
        XCUIDevice.shared.appearance = .light
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro", "--preview-member"]
        app.launch()

        // 1. The quilt.
        let explore = app.buttons["exploreQuilt"]
        try need(explore)
        explore.tap()
        try need(app.navigationBars["Sample quilt"])
        try need(app.buttons["quiltTile-common-thread"])
        // The quilt opens a little larger than the screen; drawn back so
        // every patch shows.
        app.buttons["quiltTile-common-thread"].pinch(withScale: 0.8, velocity: -0.5)
        settle()
        shoot("01-quilt")

        try signIn(app)

        // 2. Events by date.
        app.buttons["Events"].firstMatch.tap()
        try need(app.navigationBars["Events"])
        let rows = app.descendants(matching: .any).matching(identifier: "eventRow")
        try need(rows.firstMatch)
        settle()
        shoot("02-events")

        // 3. An event: the second, a Saturday, whose title says so.
        rows.element(boundBy: 1).tap()
        try need(app.descendants(matching: .any)["eventHost"])
        settle()
        shoot("03-event")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // No map: only one sample patch has a location, so it shows one pin.

        // 4. A patch's profile, docked.
        app.buttons["Quilt"].firstMatch.tap()
        let tile = app.buttons["quiltTile-common-thread"]
        try need(tile)
        tile.tap()
        try need(app.buttons["closePatch"])
        settle()
        shoot("04-patch")

        // 5. Its noticeboard.
        try pullUp(app)
        let board = app.buttons["glimpseDoor-Noticeboard"]
        try reach(app, board)
        board.tap()
        try need(app.navigationBars["Noticeboard"])
        try need(app.buttons["noticeRow"].firstMatch)
        settle()
        shoot("05-noticeboard")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 6. A proposal open for a vote.
        let governance = app.buttons["glimpseDoor-Governance"]
        try reach(app, governance, up: true)
        governance.tap()
        try need(app.navigationBars["Governance"])
        let owed = app.buttons["needsYourVote"]
        try need(owed)
        owed.tap()
        try need(app.navigationBars["Proposals"])
        let proposal = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "proposalRow", "Add a Tuesday evening session")).firstMatch
        try reach(app, proposal)
        proposal.tap()
        try need(app.navigationBars["Proposal"])
        settle()
        shoot("06-proposal")
    }

    // MARK: - Helpers

    /// The whole screen, status bar included, at the device's resolution.
    private func shoot(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let url = folder.appendingPathComponent("\(name).png")
        XCTAssertNoThrow(try png.write(to: url))
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Lets images, maps and transitions finish drawing.
    private func settle(_ seconds: TimeInterval = 2) { Thread.sleep(forTimeInterval: seconds) }

    /// The sample reader, signed in by the code the fixtures answer to.
    private func signIn(_ app: XCUIApplication) throws {
        app.buttons["Account"].tap()
        try need(app.buttons["Sign in"])
        app.buttons["Sign in"].tap()
        let email = app.textFields["signInEmail"]
        try need(email)
        email.tap()
        // Return sends the code: on an iPad a tap on Send code can be spent
        // closing the keyboard.
        email.typeText("reader@example.org\n")
        let code = app.textFields["signInCode"]
        if !code.waitForExistence(timeout: 5) { app.buttons["signInSendCode"].tap() }
        try need(code)
        code.tap()
        code.typeText("123456")
        // On an iPad the number pad floats in a popover, and the first tap
        // outside it only closes the popover. So Continue is tapped again
        // while the code is still on screen.
        for _ in 0..<3 where code.exists {
            app.buttons["signInContinue"].tap()
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: code)
            _ = XCTWaiter().wait(for: [gone], timeout: 8)
        }
        XCTAssertFalse(code.exists, "Never signed in")
    }

    /// Pulls the docked profile up by dragging the sheet itself; see
    /// `GovernanceFlowTests` for why a swipe or a flick is not enough.
    private func pullUp(_ app: XCUIApplication) throws {
        let profile = app.scrollViews["patchProfile"]
        try need(profile)
        let pulled = { profile.frame.minY < app.frame.height / 4 }
        for _ in 0..<3 where !pulled() {
            profile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        }
        XCTAssertTrue(pulled(), "Never pulled the profile up")
    }

    private func need(_ element: XCUIElement, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "Never reached \(element)", file: file, line: line)
    }

    /// Scrolls until the element is clear of the tab bar.
    private func reach(_ app: XCUIApplication, _ element: XCUIElement, up: Bool = false, file: StaticString = #filePath, line: UInt = #line) throws {
        _ = element.waitForExistence(timeout: 5)
        let tabs = app.tabBars.firstMatch
        let foot = { tabs.exists && tabs.isHittable ? tabs.frame.minY - 4 : app.frame.maxY - 40 }
        let clear = { element.exists && element.isHittable && element.frame.maxY < foot() }
        for _ in 0..<12 where !clear() {
            if up { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(clear(), "Never scrolled to \(element)", file: file, line: line)
    }
}
