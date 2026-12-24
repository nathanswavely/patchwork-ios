// SPDX-License-Identifier: MPL-2.0

import XCTest

/// Web v0.43.0's client-breaking changes, end to end over the fixtures: a
/// sense check answered and taken back, a reject that must say why, a
/// removal whose voters' names are kept back, and a suspended account's one
/// page.
///
/// `--preview-member` holds a member row on Common Thread, where the sense
/// checks, the consensus vote and the removal are. `--preview-suspended`
/// suspends the fixture account once it signs in; `--preview-appeal-answered`
/// starts it with an answered appeal; `--preview-suspended-late` leaves the
/// date off the first `auth/me`, so a refusal is what turns the page over.
final class ClientV043FlowTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    // MARK: - A sense check

    /// The overview counts open questions apart from proposals, the row says
    /// what it is, and the page draws three answers rather than a vote.
    /// Answering moves a count; taking it back moves it home.
    func testAMemberAnswersASenseCheckAndTakesItBack() {
        let app = launch(["--preview-member"])
        openGovernance(app)
        let checks = app.buttons["governanceSenseChecks"]
        XCTAssertTrue(scroll(app, to: checks))
        XCTAssertTrue(wait(checks, label: "2 sense checks"), "the overview says how many questions are open")
        openProposals(app)

        let row = proposalRow(app, "Should the studio open on Sundays?")
        XCTAssertTrue(scroll(app, to: row))
        XCTAssertTrue(row.label.contains("Sense check"), "the row says it is a question")
        XCTAssertTrue(row.label.contains("asked by Imani Osei"))
        capture(app, "S1 A sense check in the list")
        row.tap()

        XCTAssertTrue(wait(app.staticTexts["proposalBanner"], label: "Sense check. 3 days left. Nothing is decided by it."))
        XCTAssertTrue(app.descendants(matching: .any)["proposalSenseTag"].firstMatch.exists)
        let better = app.buttons["senseBetter"]
        XCTAssertTrue(scroll(app, to: better))
        XCTAssertFalse(app.buttons["voteApprove"].exists, "nothing here reads as a vote")
        XCTAssertFalse(app.staticTexts["voteCounts"].exists)
        let count = app.descendants(matching: .any)["senseCount-better"]
        XCTAssertEqual(count.label, "Could be better, 1")
        XCTAssertFalse(app.buttons["senseTakeBack"].exists, "nothing to take back yet")

        better.tap()
        let takeBack = app.buttons["senseTakeBack"]
        XCTAssertTrue(takeBack.waitForExistence(timeout: 10), "an answer can be taken back")
        XCTAssertEqual(app.buttons["senseBetter"].value as? String, "Your answer")
        // The take-back row pushes the counts down, out of the drawn rows.
        XCTAssertTrue(scroll(app, to: count))
        XCTAssertTrue(wait(count, label: "Could be better, 2"), "the count moves with the answer")
        XCTAssertTrue(wait(app.staticTexts["senseAnswered"], label: "4 of 12 members answered"))
        capture(app, "S2 A sense check answered")

        XCTAssertTrue(scroll(app, to: takeBack, up: true))
        takeBack.tap()
        XCTAssertTrue(gone(app.buttons["senseTakeBack"]))
        XCTAssertTrue(scroll(app, to: count))
        XCTAssertTrue(wait(count, label: "Could be better, 1"), "and back again")
    }

    /// The notification about a new question opens the question itself.
    func testTheSenseCheckNotificationOpensTheQuestion() {
        let app = launch(["--preview-member"])
        app.buttons["Account"].tap()
        let bell = app.buttons["notificationBell"]
        XCTAssertTrue(bell.waitForExistence(timeout: 5))
        bell.tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 10))
        let row = app.buttons["notificationRow-notif-11"]
        XCTAssertTrue(scroll(app, to: row))
        row.tap()
        XCTAssertTrue(wait(app.staticTexts["proposalBanner"], label: "Sense check."), "a type the app has no word for still opens")
    }

    // MARK: - A reject that says why

    /// Reject opens the sheet, which will not send an empty reason; sent,
    /// the vote is in and the reason is in the discussion, wearing its tag.
    func testARejectOnAConsensusVoteSaysWhy() {
        let app = launch(["--preview-member"])
        openGovernance(app)
        openProposals(app)
        let row = proposalRow(app, "Lend the big loom to the school")
        XCTAssertTrue(scroll(app, to: row))
        row.tap()

        let reject = app.buttons["voteReject"]
        XCTAssertTrue(scroll(app, to: reject))
        reject.tap()
        let field = app.textFields["rejectReasonField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "a reject here asks why first")
        XCTAssertTrue(app.staticTexts["rejectReasonNote"].exists)
        let send = app.buttons["rejectReasonSend"]
        XCTAssertFalse(send.isEnabled, "nothing to send yet")
        field.tap()
        field.typeText("Not over the winter show.")
        XCTAssertTrue(send.isEnabled)
        capture(app, "R1 The reason")
        send.tap()

        XCTAssertTrue(gone(field), "sent, the sheet goes")
        XCTAssertTrue(wait(app.buttons["voteReject"], label: "Rejected"), "and the vote is in")
        let tags = app.staticTexts.matching(identifier: "commentReasonTag")
        let posted = app.staticTexts["Not over the winter show."]
        XCTAssertTrue(scroll(app, to: posted), "the reason is in the discussion")
        XCTAssertGreaterThanOrEqual(tags.count, 1, "wearing its tag")
        capture(app, "R2 The reason in the discussion")

        let voters = app.buttons["showVoters"]
        XCTAssertTrue(scroll(app, to: voters, up: true))
        voters.tap()
        let reason = app.buttons.matching(identifier: "voterReason").firstMatch
        XCTAssertTrue(reason.waitForExistence(timeout: 5), "a rejecting voter's reason is one tap away")
        XCTAssertTrue(scroll(app, to: reason))
        reason.tap()
        XCTAssertTrue(app.staticTexts["The school can borrow it, but not over the winter show."].waitForExistence(timeout: 5))
    }

    // MARK: - Names kept back

    func testARemovalKeepsItsVotersNamesBack() {
        let app = launch(["--preview-member"])
        openGovernance(app)
        openProposals(app)
        let row = proposalRow(app, "Remove theo from the studio")
        XCTAssertTrue(scroll(app, to: row))
        row.tap()
        let note = app.staticTexts["voterNamesNote"]
        XCTAssertTrue(scroll(app, to: note))
        XCTAssertEqual(note.label, "Names are shown when voting closes.")
        XCTAssertFalse(app.buttons["showVoters"].exists, "no list to open, and no rows standing for nobody")
        capture(app, "N1 Names kept back")
    }

    // MARK: - A suspended account

    /// Signed in, the quilt gives way to the one page: no tabs, an appeal
    /// that is then waiting, and a way out that leaves the quilt signed out.
    func testASuspendedAccountMeetsItsOnePageAndAppeals() {
        let app = launch(["--preview-suspended"])
        let title = app.staticTexts["suspendedTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 10), "the page stands in for the quilt")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "with no tabs behind it")
        XCTAssertTrue(app.staticTexts["suspendedSubtitle"].label.hasPrefix("Since "))
        XCTAssertTrue(app.buttons["suspendedSwitchQuilt"].exists)
        capture(app, "X1 The suspended page")

        let field = app.textFields["appealField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["appealSend"].isEnabled)
        field.tap()
        field.typeText("I think this was a mistake.")
        app.buttons["appealSend"].tap()
        XCTAssertTrue(app.staticTexts["appealWaiting"].waitForExistence(timeout: 10), "the appeal is with the stewards")
        XCTAssertFalse(app.textFields["appealField"].exists, "and there is nothing more to send")
        capture(app, "X2 An appeal waiting")

        let signOut = app.buttons["suspendedSignOut"]
        XCTAssertTrue(scroll(app, to: signOut))
        signOut.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 10), "the quilt comes back")
        XCTAssertFalse(app.tabBars.buttons["Dashboard"].exists, "signed out")
    }

    func testAnAnsweredAppealShowsTheStewardsReply() {
        let app = launch(["--preview-suspended", "--preview-appeal-answered"])
        let reply = app.descendants(matching: .any)["appealReply"]
        XCTAssertTrue(reply.waitForExistence(timeout: 10))
        XCTAssertTrue(reply.label.contains("We looked again."), "the stewards' own words")
        XCTAssertEqual(app.textFields["appealField"].label, "Write again", "and the way to write again")
        capture(app, "X3 An answered appeal")
    }

    /// A sign-in whose first `auth/me` said nothing still lands on the page:
    /// the first refusal sends the session back to ask.
    func testARefusalTurnsThePageOverWhenTheAccountDidNotSay() {
        let app = launch(["--preview-suspended", "--preview-suspended-late"])
        XCTAssertTrue(app.staticTexts["suspendedTitle"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    // MARK: - Helpers

    private func launch(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"] + extra
        app.launch()
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
        signIn(app)
        return app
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
        XCTAssertFalse(app.textFields["signInCode"].waitForExistence(timeout: 5))
    }

    private func openGovernance(_ app: XCUIApplication) {
        let patch = app.buttons["quiltTile-common-thread"]
        XCTAssertTrue(patch.waitForExistence(timeout: 10))
        patch.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        pullUp(app)
        let governance = app.buttons["glimpseDoor-Governance"]
        XCTAssertTrue(scroll(app, to: governance))
        governance.tap()
        XCTAssertTrue(app.navigationBars["Governance"].waitForExistence(timeout: 10))
    }

    private func openProposals(_ app: XCUIApplication) {
        let rooms = app.buttons["governanceProposals"]
        XCTAssertTrue(scroll(app, to: rooms))
        rooms.tap()
        XCTAssertTrue(app.navigationBars["Proposals"].waitForExistence(timeout: 10))
    }

    private func proposalRow(_ app: XCUIApplication, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "proposalRow", title)).firstMatch
    }

    /// Drags the sheet itself up: `app.swipeUp()` misses a docked profile on
    /// a tall phone.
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
        // hittable while it is half under the home indicator or the bar.
        // And clear of the bar at the head, which takes the tap instead of a
        // button that a swipe has carried up under it.
        let head: CGFloat = 130
        let clear = { element.exists && element.isHittable && element.frame.minY >= head && element.frame.maxY < app.frame.maxY - 90 }
        for _ in 0..<swipes {
            if clear() { return true }
            if !up, element.exists, element.frame.minY < head {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                    .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)))
                continue
            }
            if up { app.swipeDown() } else { app.swipeUp() }
        }
        return clear()
    }

    private func wait(_ element: XCUIElement, label: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", label), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func gone(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
