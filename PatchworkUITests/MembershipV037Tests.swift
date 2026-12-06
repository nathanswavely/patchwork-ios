// SPDX-License-Identifier: MPL-2.0

import XCTest

/// Web v0.37.0's two client-breaking changes, end to end over the fixtures:
/// a request or an invitation sitting beside a follow, and removing somebody
/// the way the patch decides — Remove and Ban where an admin decides, a
/// removal proposal where the members vote.
///
/// `--preview-requested` has the reader follow Common Thread and ask to join
/// it; `--preview-invited-follower` has the Food Share's admins invite the
/// reader, who follows it; `--preview-admin` runs the Film Club, whose admins
/// decide; `--preview-nominator` runs Market Friends, which votes.
final class MembershipV037Tests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    // MARK: - Beside a follow

    /// The request is under Requested and the follow under Following, My
    /// Patches offers no second request, and the head wears both. Withdrawing
    /// takes the request and leaves the follow.
    func testARequestSitsBesideAFollowAndWithdrawingLeavesTheFollow() {
        let app = launch(["--preview-requested"])

        let dashboard = app.tabBars.buttons["Dashboard"]
        XCTAssertTrue(dashboard.waitForExistence(timeout: 10))
        dashboard.tap()
        let requested = app.staticTexts["dashboardSection-Requested"]
        XCTAssertTrue(scroll(app, to: requested), "the request has its own group")
        XCTAssertTrue(app.buttons["dashboardWithdraw-common-thread"].exists, "with its way back beside it")
        XCTAssertTrue(app.staticTexts["dashboardSection-Following"].exists, "and the follow is still a follow")

        openSettings(app)
        app.buttons["settingsPatches"].tap()
        XCTAssertTrue(app.navigationBars["My Patches"].waitForExistence(timeout: 5))
        // The page is long and its rows are drawn as they come into view.
        XCTAssertTrue(scroll(app, to: app.buttons["myPatchesWithdraw-common-thread"]), "under Requested")
        XCTAssertTrue(scroll(app, to: app.buttons["myPatchesUnfollow-common-thread"]), "and under Following")
        XCTAssertFalse(app.buttons["myPatchesJoin-common-thread"].exists, "no Send request while one is out: the server refuses it")
        capture(app, "V1 A request beside a follow, in My Patches")

        // The row's name is its door (the Dashboard behind the sheet has
        // its own rows by that name, with their own identifier).
        let doors = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND identifier == ''", "Common Thread"))
        let door = doors.allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(door, "the patch's name opens it")
        door?.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10), "the name docks the patch")

        let standing = app.buttons["relationshipControl"]
        let request = app.buttons["requestedControl"]
        XCTAssertTrue(standing.waitForExistence(timeout: 10))
        XCTAssertTrue(wait(standing, label: "Following"))
        XCTAssertTrue(request.waitForExistence(timeout: 10), "the request is worn beside the follow")
        XCTAssertEqual(request.label, "Membership requested")
        capture(app, "V2 Following and Membership requested")

        request.tap()
        // The menu's own row: the Dashboard behind the sheet has a button
        // by the same name.
        let withdraw = app.buttons.matching(NSPredicate(format: "label == %@", "Withdraw request")).allElementsBoundByIndex
        let item = withdraw.last { $0.isHittable && $0.identifier != "dashboardWithdraw-common-thread" }
        XCTAssertNotNil(item, "the request's menu offers Withdraw request")
        item?.tap()
        XCTAssertTrue(gone(request), "the request is withdrawn")
        XCTAssertTrue(wait(standing, label: "Following"), "and the follow stays")
        XCTAssertFalse(app.buttons["relationshipFollow"].exists)
    }

    /// A follower who is invited keeps the follow and has Accept beside it;
    /// accepting makes them a member.
    func testAFollowerAcceptsAnInvitation() {
        let app = launch(["--preview-invited-follower"])
        openPatch(app, named: "Food Share")

        let standing = app.buttons["relationshipControl"]
        XCTAssertTrue(standing.waitForExistence(timeout: 10))
        XCTAssertTrue(wait(standing, label: "Following"), "still following while they decide")
        let label = app.staticTexts["invitedLabel"]
        XCTAssertTrue(label.waitForExistence(timeout: 10))
        XCTAssertEqual(label.label, "Mara Quinn invited you to join", "the invitation names who sent it")
        XCTAssertTrue(app.buttons["declineInvitation"].exists)
        capture(app, "V3 An invitation beside a follow")

        app.buttons["acceptInvitation"].tap()
        XCTAssertTrue(wait(app.descendants(matching: .any)["relationshipNote"], label: "You are now a member"))
        XCTAssertTrue(wait(standing, label: "Member"), "the follow became a membership")
        XCTAssertFalse(app.buttons["acceptInvitation"].exists)
    }

    // MARK: - Removing somebody the patch's way

    /// On a patch whose admin decides, Ban with an end date lists the person
    /// under Banned until that day, and Lift ban lets them go.
    func testAnAdminBansUntilADayAndLiftsIt() {
        let app = launch(["--preview-admin"])
        openMembers(app, "Film Club")
        XCTAssertTrue(app.staticTexts["membersRemovalNote"].waitForExistence(timeout: 10), "an open patch says removing alone keeps nobody out")
        let bannedDoor = app.buttons["membersBanned"]
        XCTAssertTrue(wait(bannedDoor, label: "2"))

        let ollie = memberRow(app, "Ollie Grant")
        XCTAssertTrue(ollie.waitForExistence(timeout: 10))
        ollie.swipeLeft()
        let ban = app.buttons["Ban"]
        XCTAssertTrue(ban.waitForExistence(timeout: 5))
        ban.tap()

        XCTAssertTrue(app.navigationBars["Ban Ollie Grant"].waitForExistence(timeout: 5))
        let until = app.switches["banUntilToggle"]
        XCTAssertTrue(until.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["No end"].exists, "off is a ban with no end")
        flip(until)
        XCTAssertTrue(app.descendants(matching: .any)["banUntilDate"].waitForExistence(timeout: 5), "on, a day to choose")
        capture(app, "V4 Ban until a day")
        app.buttons["banSubmit"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "while the ban lasts")).firstMatch
            .waitForExistence(timeout: 5), "the confirmation says what banning does")
        confirm(app, "Ban")

        // "Banned" is also the door's word, so the act is read off what it
        // did: the row has gone and the door counts one more.
        XCTAssertTrue(wait(bannedDoor, label: "3"))
        XCTAssertFalse(memberRow(app, "Ollie Grant").exists)
        bannedDoor.tap()
        XCTAssertTrue(app.navigationBars["Banned"].waitForExistence(timeout: 10))
        let note = app.descendants(matching: .any)["banNote-ollie"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertTrue(note.label.hasPrefix("until "), note.label)
        XCTAssertTrue(app.descendants(matching: .any)["banNote-kit"].label.hasPrefix("until "), "the fixture's own dated ban")
        XCTAssertEqual(app.descendants(matching: .any)["banNote-max"].label, "Banned", "a ban with no end says only that")
        capture(app, "V5 Banned until a day")

        app.buttons["liftBan-ollie"].tap()
        confirm(app, "Lift ban")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Ban lifted")).firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["liftBan-ollie"].exists)
    }

    /// On a patch that votes, a member's row offers Propose removal; the
    /// form opens on that person as a removal, and an admin's ban while the
    /// members vote lists them under Banned, saying so.
    func testAnAdminProposesARemovalAndBansWhileTheMembersVote() {
        let app = launch(["--preview-nominator"])
        openMembers(app, "Market Friends")
        XCTAssertTrue(app.staticTexts["membersRemovalNote"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["membersRemovalNote"].label.contains("decides removals by vote"))
        XCTAssertFalse(app.buttons["membersBanned"].exists, "nobody banned yet")

        let hana = memberRow(app, "Hana Sato")
        XCTAssertTrue(hana.waitForExistence(timeout: 10))
        hana.swipeLeft()
        let propose = app.buttons["Propose removal"]
        XCTAssertTrue(propose.waitForExistence(timeout: 5), "a voting patch offers a vote, not Remove")
        XCTAssertFalse(app.buttons["Ban"].exists)
        propose.tap()

        let type = app.segmentedControls["proposalType"]
        XCTAssertTrue(type.waitForExistence(timeout: 5))
        XCTAssertTrue(type.buttons["Removal"].isSelected, "the form opens as a removal")
        let who = app.buttons["removalTarget"]
        XCTAssertTrue(who.waitForExistence(timeout: 10))
        XCTAssertTrue(wait(who, label: "Hana Sato"), "on the person it was opened from")
        XCTAssertTrue(app.segmentedControls["removalKind"].buttons["Remove"].isSelected)
        XCTAssertEqual(app.textFields["proposalTitle"].value as? String, "Remove Hana Sato", "the title is suggested")
        XCTAssertTrue(app.buttons["proposalDuration"].exists, "a vote has a window until a ban is placed meanwhile")

        let interim = app.switches["removalInterim"]
        XCTAssertTrue(scroll(app, to: interim))
        flip(interim)
        XCTAssertTrue(app.staticTexts["removalInterimNote"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["proposalDuration"].exists, "the server fixes that vote's window")
        capture(app, "V6 A removal with a ban while the members vote")
        app.buttons["proposalFormSubmit"].tap()

        let bannedDoor = app.buttons["membersBanned"]
        XCTAssertTrue(bannedDoor.waitForExistence(timeout: 10), "the ban placed meanwhile is listed")
        XCTAssertFalse(memberRow(app, "Hana Sato").exists)
        bannedDoor.tap()
        XCTAssertTrue(app.navigationBars["Banned"].waitForExistence(timeout: 10))
        let note = app.descendants(matching: .any)["banNote-hana"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertEqual(note.label, "while the members vote")
        capture(app, "V7 Banned while the members vote")
    }

    // MARK: Helpers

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

    private func openSettings(_ app: XCUIApplication) {
        app.buttons["Account"].tap()
        let settings = app.buttons["accountSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    private func openPatch(_ app: XCUIApplication, named name: String) {
        app.buttons["Search"].firstMatch.tap()
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText(name)
        let found = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "searchPatch", name)).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 5))
        found.tap()
        XCTAssertTrue(app.scrollViews["patchProfile"].waitForExistence(timeout: 10))
    }

    /// A patch the reader runs, from the Dashboard, into its Members room.
    private func openMembers(_ app: XCUIApplication, _ name: String) {
        let dashboard = app.tabBars.buttons["Dashboard"]
        XCTAssertTrue(dashboard.waitForExistence(timeout: 10))
        dashboard.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "dashboardRow", name)).firstMatch
        XCTAssertTrue(scroll(app, to: row), "\(name) is on the Dashboard")
        row.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        pullUp(app)
        let members = app.buttons["glimpseDoor-Members"]
        XCTAssertTrue(scroll(app, to: members))
        members.tap()
        XCTAssertTrue(app.navigationBars["Members"].waitForExistence(timeout: 10))
    }

    /// Answers "Are you sure?" with the act's own word — the dialog's
    /// button, never a row's button wearing the same word.
    private func confirm(_ app: XCUIApplication, _ word: String) {
        XCTAssertTrue(app.staticTexts["Are you sure?"].waitForExistence(timeout: 5))
        let rows = ["join", "liftBan", "invite", "member", "follower", "banSubmit"]
        let button = app.buttons.matching(NSPredicate(format: "label == %@", word)).allElementsBoundByIndex.last { element in
            element.isHittable && !rows.contains { element.identifier.hasPrefix($0) }
        }
        XCTAssertNotNil(button, "the confirmation offers \(word)")
        button?.tap()
    }

    private func memberRow(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "memberRow", name)).firstMatch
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
        let clear = { element.exists && element.isHittable && element.frame.maxY < app.frame.maxY - 40 }
        for _ in 0..<swipes {
            if clear() { return true }
            if up { app.swipeDown() } else { app.swipeUp() }
        }
        return clear()
    }

    /// A switch is the whole row; the thumb is at its trailing end.
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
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
