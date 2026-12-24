// SPDX-License-Identifier: MPL-2.0

import XCTest

/// Help requests end to end over the fixtures (`--preview-help`): a
/// volunteer takes a request on, a member asks for a hand, and a
/// coordinator opens a request and answers a volunteer.
final class HelpFlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    /// The address is a volunteer's only once they accept.
    func testAVolunteerAcceptsAndSaysItWasGiven() {
        let app = launch([])
        openPatch(app, "Repair Cafe")
        let chip = app.buttons["helpChip"].firstMatch
        XCTAssertTrue(scroll(app, to: chip))
        capture(app, "H1 The help glimpse")
        chip.tap()
        let accept = app.buttons["help-Accept"]
        XCTAssertTrue(accept.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "12 Sample Street")).firstMatch.exists)
        XCTAssertTrue(scroll(app, to: accept))
        accept.tap()
        let given = app.buttons["help-Mark as given"]
        XCTAssertTrue(given.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "12 Sample Street")).firstMatch.exists)
        capture(app, "H2 A request accepted")
        XCTAssertTrue(scroll(app, to: given))
        given.tap()
        XCTAssertTrue(wait(app.staticTexts["helpRequestState"], label: "Given"))
    }

    func testAMemberAsksForAHand() {
        let app = launch([])
        openPatch(app, "Repair Cafe")
        let door = app.buttons["askForAHandDoor"]
        XCTAssertTrue(scroll(app, to: door))
        door.tap()
        let ask = app.buttons["helpAsk"]
        XCTAssertTrue(ask.waitForExistence(timeout: 10))
        ask.tap()
        XCTAssertTrue(app.staticTexts["Say what you need."].waitForExistence(timeout: 5))
        let words = app.descendants(matching: .any)["helpDescription"].firstMatch
        XCTAssertTrue(scroll(app, to: words, up: true))
        words.tap()
        words.typeText("A lift on Friday")
        capture(app, "H3 Asking for a hand")
        ask.tap()
        XCTAssertTrue(wait(app.staticTexts["helpRequestState"], label: "New"))
        XCTAssertTrue(app.buttons["help-Withdraw"].exists)
    }

    func testACoordinatorOpensARequestAndApprovesAVolunteer() {
        let app = launch(["--preview-admin"])
        openPatch(app, "Film Club")
        let door = app.buttons["glimpseDoor-Lend a hand"]
        XCTAssertTrue(scroll(app, to: door))
        door.tap()
        let row = app.buttons["helpRequestRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("Rowan Hale"))
        capture(app, "H4 The coordinator's requests")
        row.tap()
        let open = app.buttons["help-Open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        XCTAssertTrue(scroll(app, to: open))
        open.tap()
        XCTAssertTrue(app.switches["helper-kofi"].waitForExistence(timeout: 10))
        capture(app, "H5 Choosing who helps")
        app.navigationBars.buttons.firstMatch.tap()

        let volunteers = app.segmentedControls.buttons["Volunteers"].firstMatch
        XCTAssertTrue(volunteers.waitForExistence(timeout: 10))
        volunteers.tap()
        let approve = app.buttons["volunteerApprove"].firstMatch
        XCTAssertTrue(approve.waitForExistence(timeout: 10))
        capture(app, "H6 A volunteer waiting")
        approve.tap()
        let yes = app.buttons["Make them a member"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "a yes that admits somebody asks first")
        yes.tap()
        XCTAssertTrue(app.segmentedControls.buttons["Approved (1)"].waitForExistence(timeout: 10))
    }

    // MARK: - Getting there

    private func launch(_ arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro", "--preview-help"] + arguments
        app.launch()
        openSampleQuilt(app)
        signIn(app)
        return app
    }

    private func openPatch(_ app: XCUIApplication, _ name: String) {
        let dashboard = app.tabBars.buttons["Dashboard"]
        XCTAssertTrue(dashboard.waitForExistence(timeout: 10))
        dashboard.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "dashboardRow", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        pullUp(app)
    }

    private func openSampleQuilt(_ app: XCUIApplication) {
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
    }

    private func signIn(_ app: XCUIApplication) {
        app.buttons["Account"].tap()
        let start = app.buttons["Sign in"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        let email = app.textFields["signInEmail"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("reader@example.org")
        app.buttons["signInSendCode"].tap()
        let code = app.textFields["signInCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.tap()
        code.typeText("123456")
        app.buttons["signInContinue"].tap()
        XCTAssertFalse(app.textFields["signInCode"].waitForExistence(timeout: 5))
    }

    private func pullUp(_ app: XCUIApplication) {
        let profile = app.scrollViews["patchProfile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        let pulled = { profile.frame.minY < app.frame.height / 4 }
        for _ in 0..<3 where !pulled() {
            profile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)))
        }
        XCTAssertTrue(pulled(), "the profile pulls up to its full height")
    }

    private func scroll(_ app: XCUIApplication, to element: XCUIElement, up: Bool = false, swipes: Int = 8) -> Bool {
        // Clear of the foot of the screen, too: a List reports a row as
        // hittable while it is half under the home indicator.
        let clear = { element.exists && element.isHittable && element.frame.maxY < app.frame.maxY - 40 }
        for _ in 0..<swipes {
            if clear() { return true }
            if up { app.swipeDown() } else { app.swipeUp() }
        }
        return clear()
    }

    private func wait(_ element: XCUIElement, label: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", label), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
