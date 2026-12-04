// SPDX-License-Identifier: MPL-2.0
import XCTest

/// Blocking, end to end over the fixtures: a member of Common Thread blocks
/// Imani Osei from her reply on the kiln notice, sees her reply and her own
/// notice fold away to one line each, finds her in Settings → Blocked
/// people, unblocks her there, and sees her words come back.
final class BlockingTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testBlockFromAReplyAndUnblockInSettings() {
        let app = launch()
        openBoard(app)

        // The kiln notice: Imani's reply, with Block beside Report.
        let kiln = row(app, "noticeRow", "The kiln is out of action")
        XCTAssertTrue(kiln.waitForExistence(timeout: 10))
        kiln.tap()
        XCTAssertTrue(app.staticTexts["noticeTitleText"].waitForExistence(timeout: 10))
        let words = app.staticTexts["Thanks for chasing it. Is the small kiln still fine for glaze tests?"]
        XCTAssertTrue(scroll(app, to: words), "her reply is there to begin with")
        let block = app.buttons["replyBlock"]
        XCTAssertTrue(scroll(app, to: block))
        XCTAssertEqual(block.label, "Block Imani Osei", "the trigger names who it blocks")

        // The sheet says what a block does, offers the report off, and blocks.
        block.tap()
        let heading = app.staticTexts["blockHeading"]
        XCTAssertTrue(heading.waitForExistence(timeout: 10))
        XCTAssertEqual(heading.label, "Block Imani Osei?")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Imani Osei isn’t told.")).firstMatch.exists)
        XCTAssertEqual(app.switches["blockAlsoReport"].value as? String, "0", "the report is off by default")
        capture(app, "B1 Blocking from a reply")
        app.buttons["blockConfirm"].tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: heading)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "the sheet goes once the block is made")

        // Her reply is one line now, with her name the way to her profile.
        let hidden = app.descendants(matching: .any).matching(identifier: "replyHidden").firstMatch
        XCTAssertTrue(hidden.waitForExistence(timeout: 10), "her reply folds to the hidden line")
        XCTAssertTrue(scroll(app, to: hidden))
        XCTAssertFalse(words.exists, "and her words are gone")
        let author = app.buttons["hiddenAuthor"]
        XCTAssertTrue(author.exists)
        XCTAssertEqual(author.label, "Imani Osei")
        XCTAssertFalse(app.buttons["replyBlock"].exists, "nobody left to block on this notice")
        capture(app, "B2 Her reply hidden")

        // Her own notice on the board is the line and its reply count.
        app.navigationBars["Notice"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Noticeboard"].waitForExistence(timeout: 10))
        let hiddenRow = app.buttons["noticeRowHidden"]
        XCTAssertTrue(hiddenRow.waitForExistence(timeout: 10), "her notice folds on the board")
        XCTAssertTrue(hiddenRow.label.contains("Hidden. You blocked Imani Osei"), hiddenRow.label)
        XCTAssertTrue(hiddenRow.label.contains("1 kept"), "its replies are still counted: \(hiddenRow.label)")
        XCTAssertFalse(row(app, "noticeRow", "Keys for Tuesday evenings").exists)
        capture(app, "B3 Her notice hidden on the board")

        // Settings → Blocked people: her row, and Unblock.
        app.navigationBars["Noticeboard"].buttons.element(boundBy: 0).tap()
        closeProfile(app)
        app.buttons["Account"].tap()
        let settings = app.buttons["accountSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        let blockedDoor = app.buttons["settingsBlocked"]
        XCTAssertTrue(blockedDoor.waitForExistence(timeout: 5))
        blockedDoor.tap()
        XCTAssertTrue(app.navigationBars["Blocked people"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["blockedIntro"].exists)
        let imani = app.buttons["blockedRow-imani"]
        XCTAssertTrue(imani.waitForExistence(timeout: 10), "she is on the list")
        XCTAssertTrue(imani.label.contains("Imani Osei"))
        XCTAssertTrue(imani.label.contains("@imani · blocked "))
        capture(app, "B4 Blocked people")
        app.buttons["blockedUnblock-imani"].tap()
        XCTAssertTrue(app.staticTexts["blockedEmpty"].waitForExistence(timeout: 10), "and off it again")
        XCTAssertFalse(imani.exists)
        capture(app, "B5 Nobody blocked")
        app.navigationBars["Blocked people"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        // Her words are back: her notice on the board, her reply on the kiln's.
        openBoard(app)
        XCTAssertTrue(row(app, "noticeRow", "Keys for Tuesday evenings").waitForExistence(timeout: 10), "her notice is back")
        XCTAssertFalse(app.buttons["noticeRowHidden"].exists)
        kiln.tap()
        XCTAssertTrue(app.staticTexts["noticeTitleText"].waitForExistence(timeout: 10))
        XCTAssertTrue(scroll(app, to: words), "her reply is back")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "replyHidden").firstMatch.exists)
        capture(app, "B6 Her words back")
    }

    // MARK: Getting there

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro", "--preview-member"]
        app.launch()
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
        signIn(app)
        return app
    }

    /// Common Thread's profile, pulled up, and its noticeboard.
    private func openBoard(_ app: XCUIApplication) {
        let patch = app.buttons["quiltTile-common-thread"]
        XCTAssertTrue(patch.waitForExistence(timeout: 10))
        patch.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        pullUp(app)
        let door = app.buttons["glimpseDoor-Noticeboard"]
        XCTAssertTrue(scroll(app, to: door), "a member is shown the door")
        door.tap()
        XCTAssertTrue(app.navigationBars["Noticeboard"].waitForExistence(timeout: 10))
    }

    private func row(_ app: XCUIApplication, _ id: String, _ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", id, text)).firstMatch
    }

    /// See NoticeboardFlowTests: the docked profile is pulled up by dragging
    /// the sheet itself, as a finger does.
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

    /// The profile's close, scrolled back into view if the room scrolled it away.
    private func closeProfile(_ app: XCUIApplication) {
        let close = app.buttons["closePatch"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        let inView = { close.exists && close.frame.minY >= 0 && close.frame.maxY <= app.frame.maxY }
        for _ in 0..<8 where !inView() { app.swipeDown() }
        close.tap()
        XCTAssertTrue(app.buttons["quiltTile-common-thread"].waitForExistence(timeout: 10))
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

    /// The sample reader, signed in by the code the fixtures answer to.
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
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: code)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 20), .completed, "signed in")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
