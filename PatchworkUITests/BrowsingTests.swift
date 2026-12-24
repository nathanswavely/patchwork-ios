// SPDX-License-Identifier: MPL-2.0

import XCTest

final class BrowsingTests: XCTestCase {
    func testExplicitSelectionAndInvalidAddress() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        // The first launch is a window onto the featured quilt; another
        // quilt is a door off it, into the full picker.
        XCTAssertTrue(app.otherElements["firstLook"].waitForExistence(timeout: 10))
        app.buttons["findAnotherQuilt"].tap()
        XCTAssertTrue(app.navigationBars["Choose a quilt"].waitForExistence(timeout: 10))
        // The picker's search bar sits at the sheet's foot, over the address
        // field until the list is scrolled up.
        app.collectionViews.firstMatch.swipeUp()
        let address = app.textFields["Quilt address"]
        address.tap()
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) { address.tap() }
        address.typeText("http://example.org")
        app.buttons["Find quilt"].tap()
        XCTAssertTrue(app.staticTexts["connectionError"].waitForExistence(timeout: 5))
    }

    func testBrowsePatchEventAndSwitchQuilt() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        capture(app, "01 First look")
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
        capture(app, "02 Quilt")
        XCTAssertTrue(app.buttons["quiltTile-common-thread"].waitForExistence(timeout: 10))
        app.buttons["quiltTile-common-thread"].pinch(withScale: 1.3, velocity: 1)
        XCTAssertFalse(app.buttons["closePatch"].exists, "Pinching must not open a patch")
        capture(app, "02a After pinch")
        let tile = app.buttons["quiltTile-common-thread"]
        let originalFrame = tile.frame
        tile.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 5))
        capture(app, "03 Docked profile at rest")
        app.buttons["closePatch"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.frame.minX, originalFrame.minX, accuracy: 1)
        XCTAssertEqual(tile.frame.width, originalFrame.width, accuracy: 1)

        // The filter sheet narrows the quilt live; Clear lives in the sheet.
        app.buttons["Filter"].tap()
        XCTAssertTrue(app.buttons["music"].waitForExistence(timeout: 5))
        app.buttons["music"].tap()
        XCTAssertFalse(app.buttons["quiltTile-common-thread"].waitForExistence(timeout: 2))
        capture(app, "02b Filtered quilt")
        app.buttons["Clear"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 5))

        // Typing in the top bar's field finds; only the one row narrows.
        app.buttons["Search"].firstMatch.tap()
        let field = app.textFields["searchField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("Listening")
        XCTAssertTrue(app.buttons["searchPatch"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["showMatches"].tap()
        XCTAssertTrue(app.buttons["quiltTile-listening-room"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["quiltTile-common-thread"].exists)
        capture(app, "02c Search chip")
        app.buttons["Filter"].tap()
        XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 5))
        app.buttons["Clear"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(tile.waitForExistence(timeout: 5))

        chooseView(app, "Map")
        capture(app, "02d Map")
        chooseView(app, "List")
        capture(app, "02e List")
        app.buttons["patchRow"].firstMatch.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        pullUp(app)
        capture(app, "03a Docked profile pulled up")
        // Each glimpse heading is the door into that room (web ADR 042).
        app.buttons["glimpseDoor-Events"].tap()
        XCTAssertTrue(app.buttons["calendarRow"].firstMatch.waitForExistence(timeout: 10))
        capture(app, "04 Patch calendar")
        app.buttons["calendarRow"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Saturday open studio"].exists)
        capture(app, "04a Event detail")
        app.buttons["Done"].tap()

        // The profile's depth: state worn in the head, and the two rooms the
        // glimpses open onto. Taken on the quilt's own tile, because this is
        // the fixture patch that publishes both a roster and a record.
        chooseView(app, "Quilt")
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        pullUp(app)
        XCTAssertTrue(app.staticTexts["Amended lining"].waitForExistence(timeout: 10), "A patch that amended the lining wears the fact")
        XCTAssertTrue(app.staticTexts["About"].exists, "About leads the glimpses")
        capture(app, "03b Glimpses")

        // A public patch's calendar offers the feeds; nothing here signs in.
        app.buttons["glimpseDoor-Events"].tap()
        XCTAssertTrue(app.buttons["subscribeToCalendar"].waitForExistence(timeout: 10))
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let members = app.buttons["glimpseDoor-Members"]
        XCTAssertTrue(members.waitForExistence(timeout: 10))
        members.tap()
        XCTAssertTrue(app.staticTexts["Rowan Hale"].waitForExistence(timeout: 10), "A member row names the person")
        XCTAssertTrue(app.staticTexts["Role: admin"].exists, "and the role they hold")
        capture(app, "03c Members")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let governance = app.buttons["glimpseDoor-Governance"]
        XCTAssertTrue(governance.waitForExistence(timeout: 10))
        governance.tap()
        XCTAssertTrue(app.buttons["governanceDocuments"].waitForExistence(timeout: 10))
        capture(app, "03d Governance")
        app.buttons["governanceDocuments"].tap()
        XCTAssertTrue(app.buttons["documentRow"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Done"].tap()

        // Discover asks, then answers with patches; a row docks the profile.
        app.buttons["Discover"].firstMatch.tap()
        XCTAssertTrue(app.buttons["music"].waitForExistence(timeout: 10))
        capture(app, "05 Discover asks")
        app.buttons["music"].tap()
        app.buttons["Show me patches"].tap()
        XCTAssertTrue(app.buttons["discoverRow"].firstMatch.waitForExistence(timeout: 5))
        let rows = app.buttons.matching(identifier: "discoverRow")
        let answered = rows.count
        capture(app, "05a Discover answers")

        // The answer is a shortlist, not a verdict: the rest of the quilt is
        // behind one disclosure, counted, and folded again on a second tap.
        let rest = app.buttons["showRest"]
        XCTAssertTrue(scroll(app, to: rest), "what was not picked is still reachable")
        rest.tap()
        XCTAssertTrue(rows.count > answered, "the rest of the quilt joins the list")
        // The row is one accessibility element, so the chip reads as part of
        // the patch rather than as a loose word beside it. It sits deep in
        // the rest of the quilt, and a List builds its rows as they come
        // into view.
        let moved = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "discoverRow", "Moved")).firstMatch
        XCTAssertTrue(scroll(app, to: moved), "a patch that has left wears it in the list")
        capture(app, "05b The rest of the quilt")
        var back = 0
        while !rest.isHittable && back < 10 { app.swipeDown(); back += 1 }
        rest.tap()
        XCTAssertEqual(rows.count, answered, "and folds away again")

        app.buttons["discoverRow"].firstMatch.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 5))
        app.buttons["closePatch"].tap()

        app.buttons["Events"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Events"].waitForExistence(timeout: 10))
        // The account menu's Switch quilt opens the same card the tab's hold
        // does; the full picker is one button further in.
        app.buttons["Account"].tap()
        app.buttons["Switch quilt"].tap()
        let find = app.buttons["findQuilt"]
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        find.tap()
        XCTAssertTrue(app.navigationBars["Choose a quilt"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Neighbor quilt"].exists, "Connected quilts are doorways in the switcher")
    }

    /// My Quilt, end to end: the card offers it only to a reader the quilt
    /// knows; choosing it narrows the quilt and the calendar to the patches
    /// the reader holds (the fixtures' reader follows the Listening Room and
    /// nothing else), the tab says which lens is on, and the card takes the
    /// reader back to the whole quilt and on to the full picker.
    func testMyQuiltNarrowsTheQuiltAndEventsFromTheSwitcher() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)
        let held = app.buttons["quiltTile-listening-room"]
        let unheld = app.buttons["quiltTile-common-thread"]
        XCTAssertTrue(unheld.waitForExistence(timeout: 10))

        // Signed out there is no My Quilt to offer, only a line saying what
        // an account would bring.
        openSwitcher(app, tab: "Quilt")
        XCTAssertTrue(app.buttons["scopeWhole"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["scopeSignedOut"].exists)
        XCTAssertFalse(app.buttons["scopeMy"].exists, "no stub for an act that needs an account")
        capture(app, "30 Switcher, signed out")
        app.buttons["Done"].tap()

        signIn(app)
        openSwitcher(app, tab: "Quilt")
        let my = app.buttons["scopeMy"]
        XCTAssertTrue(my.waitForExistence(timeout: 5), "an account brings its own quilt")
        capture(app, "31 Switcher, signed in")
        my.tap()
        XCTAssertTrue(held.waitForExistence(timeout: 10), "a followed patch is in My Quilt")
        XCTAssertTrue(gone(unheld), "a patch the reader holds nothing on is not")
        XCTAssertTrue(app.tabBars.buttons["My Quilt"].exists, "the tab says which lens is on")
        capture(app, "32 My Quilt")

        // The calendar reads through the same lens: the held patch's own
        // night, and the studio's evening the Listening Room is a confirmed
        // link on — a link travels with the relationship (web ADR 032) — but
        // not the studio's own circle, which nothing the reader holds is on.
        app.buttons["Events"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Events"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Records and coffee"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Saturday open studio"].exists, "a followed patch's confirmed link comes along")
        XCTAssertFalse(app.staticTexts["Fall mending circle"].exists, "a studio the reader does not follow")
        capture(app, "33 My Quilt events")

        // And back: the whole quilt, the whole calendar.
        openSwitcher(app, tab: "My Quilt")
        let whole = app.buttons["scopeWhole"]
        XCTAssertTrue(whole.waitForExistence(timeout: 5))
        whole.tap()
        // Holding the tab may also have selected it, so go to Events by name.
        app.buttons["Events"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Fall mending circle"].waitForExistence(timeout: 10), "the Events tab reloads under the whole quilt")
        XCTAssertTrue(app.tabBars.buttons["Quilt"].exists)
        app.tabBars.buttons["Quilt"].tap()
        XCTAssertTrue(unheld.waitForExistence(timeout: 10), "the whole quilt is back")

        // Find a quilt is the full picker, and its own flow still works.
        openSwitcher(app, tab: "Quilt")
        let find = app.buttons["findQuilt"]
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        find.tap()
        XCTAssertTrue(app.navigationBars["Choose a quilt"].waitForExistence(timeout: 10))
        app.buttons["quiltChoice"].firstMatch.tap()
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
    }

    /// Hold the Quilt tab, the way a profile tab is held to switch accounts.
    private func openSwitcher(_ app: XCUIApplication, tab: String) {
        let item = app.tabBars.buttons[tab]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.press(forDuration: 0.8)
        XCTAssertTrue(app.navigationBars["Switch quilt"].waitForExistence(timeout: 5), "holding the tab opens the switcher card")
    }

    /// Waits for an element to leave: a lens change redraws after the
    /// server answers, which is a round trip after the tap.
    private func gone(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
    /// The quilt's information stack, and the Display settings a reader with
    /// no account can still make. Both hang off the account menu.
    func testQuiltInfoStackAndDisplaySettings() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))

        // About this quilt is a stack, not one sheet: the Label is a push away.
        app.buttons["Account"].tap()
        app.buttons["About this quilt"].tap()
        XCTAssertTrue(app.buttons["infoLabel"].waitForExistence(timeout: 10))
        capture(app, "10 Quilt info stack")
        app.buttons["infoLabel"].tap()
        XCTAssertTrue(app.staticTexts["How Sample quilt is run"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Sample Steward"].exists, "a solo steward leads with the person")
        capture(app, "11 The Label")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["infoPrivacy"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        // The footer strip at the end of List mode reaches the same pages.
        chooseView(app, "List")
        let footer = app.buttons["footer-infoLabel"]
        var swipes = 0
        while !footer.isHittable && swipes < 10 { app.swipeUp(); swipes += 1 }
        XCTAssertTrue(footer.isHittable, "the list ends in one quiet row of links")
        capture(app, "11a Footer row")
        footer.tap()
        XCTAssertTrue(app.staticTexts["How Sample quilt is run"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()
        chooseView(app, "Quilt")

        // Display needs no account. Muted recuts the quilt in place.
        XCTAssertTrue(app.buttons["quiltTile-common-thread"].waitForExistence(timeout: 10))
        app.buttons["Account"].tap()
        app.buttons["Display"].tap()
        let colors = app.segmentedControls["colorsPicker"]
        XCTAssertTrue(colors.waitForExistence(timeout: 10))
        capture(app, "12 Display settings")
        colors.buttons["Muted"].tap()
        XCTAssertTrue(colors.buttons["Muted"].isSelected)
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["quiltTile-common-thread"].waitForExistence(timeout: 10))
        capture(app, "13 Muted quilt")

        // Put it back, so the choice does not leak into the next launch.
        app.buttons["Account"].tap()
        app.buttons["Display"].tap()
        XCTAssertTrue(colors.waitForExistence(timeout: 10))
        colors.buttons["Default"].tap()
        app.buttons["Done"].tap()
    }

    /// The events calendar: the date filter narrows it to one day and says
    /// so when nothing is left, and an event's detail offers the calendar
    /// without asking for it until it is chosen.
    func testEventsDateFilterAndCalendarAffordance() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))

        app.buttons["Events"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Events"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["eventRow"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Fall mending circle"].exists, "the whole calendar reads soonest first")
        capture(app, "10 Events list")

        // The quilt's Filter is on this bar too, and it narrows the calendar
        // through the host patch: only the venue's own gathering wears "venue".
        app.buttons["Filter"].tap()
        XCTAssertTrue(app.buttons["venue"].waitForExistence(timeout: 5))
        app.buttons["venue"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Records and coffee"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Fall mending circle"].exists, "a studio's evening is not a venue's")
        capture(app, "10c Events filtered by tag")
        app.buttons["Filter"].tap()
        XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 5))
        app.buttons["Clear"].tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Fall mending circle"].waitForExistence(timeout: 10))

        // One preset, applied: only tonight's event survives it.
        app.buttons["dateFilter"].tap()
        XCTAssertTrue(app.buttons["Today"].waitForExistence(timeout: 5))
        app.buttons["Today"].tap()
        XCTAssertTrue(app.staticTexts["Saturday open studio"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Fall mending circle"].exists, "a later day is outside today")
        capture(app, "10a Events filtered to today")

        // Tomorrow has nothing on it, and the range says that rather than
        // claiming the calendar is empty.
        app.buttons["dateFilter"].tap()
        XCTAssertTrue(app.buttons["Tomorrow"].waitForExistence(timeout: 5))
        app.buttons["Tomorrow"].tap()
        XCTAssertTrue(app.staticTexts["No events in this range"].waitForExistence(timeout: 10))
        capture(app, "10b Empty date range")

        app.buttons["dateFilter"].tap()
        XCTAssertTrue(app.buttons["Any date"].waitForExistence(timeout: 5))
        app.buttons["Any date"].tap()
        XCTAssertTrue(app.buttons["eventRow"].firstMatch.waitForExistence(timeout: 10))

        app.buttons["eventRow"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["eventHost"].exists, "the host patch is a door")
        capture(app, "11 Event detail")
        // The flyer, the map and the actions sit below the fold, and a List
        // builds its rows as they come into view.
        XCTAssertTrue(scroll(app, to: app.buttons["Open in Maps"]), "coordinates earn a map")

        // The calendar affordance is offered and commits to nothing: opening
        // it asks for no permission, and the test stops at the offer rather
        // than at the system prompt behind it.
        let calendar = app.buttons["addToCalendarMenu"]
        XCTAssertTrue(scroll(app, to: calendar), "an active event offers its calendar")
        calendar.tap()
        capture(app, "11a Add to calendar")
    }

    /// The first launch opens on the featured quilt itself, its bars folded
    /// away under a welcome. The quilt is live under it, the About page is a
    /// tap away, and choosing the quilt unfolds the app around the same
    /// canvas — without the smaller orientation card following the welcome.
    func testFirstLookIsTheQuiltAndHandsOverWithoutASecondCard() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--forget-intro"]
        app.launch()
        // The first launch is the quilt itself under a welcome, with no bars.
        let card = app.otherElements["firstLook"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "a first launch is greeted")
        XCTAssertFalse(app.tabBars.firstMatch.exists, "the app's chrome waits for a choice")
        capture(app, "14 First look")
        // Non-blocking: the quilt underneath is a window, not a picture.
        let tile = app.buttons["quiltTile-common-thread"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 5), "nothing under the card is inert")
        app.buttons["closePatch"].tap()

        // What is Patchwork? is the card's destination — the About page in
        // the quilt's own information stack.
        XCTAssertTrue(app.buttons["introAbout"].waitForExistence(timeout: 5))
        app.buttons["introAbout"].tap()
        XCTAssertTrue(app.navigationBars["About"].waitForExistence(timeout: 10))
        capture(app, "14a What is Patchwork?")
        app.buttons["Done"].tap()

        // Reading About is not a choice: the welcome is still there to answer.
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.buttons["exploreQuilt"].tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5), "choosing unfolds the app around the same quilt")
        XCTAssertTrue(tile.exists)
        XCTAssertFalse(card.exists)
        // The welcome was this quilt's orientation; the smaller card does not follow it.
        XCTAssertFalse(app.otherElements["introCard"].waitForExistence(timeout: 3), "greeted once, not twice")
    }

    /// The one authenticated act this client has: a code in the email, six
    /// digits in the sheet, and the account menu saying who that made you.
    /// Nothing leaves the app — the whole flow is native, on the quilt the
    /// reader chose.
    func testSignInByCodeAndSignOut() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)

        // Signed out, the menu offers the way in rather than a web link.
        app.buttons["Account"].tap()
        let signIn = app.buttons["Sign in"]
        XCTAssertTrue(signIn.waitForExistence(timeout: 5))
        signIn.tap()

        let email = app.textFields["signInEmail"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        capture(app, "15 Sign in — the address")
        email.tap()
        email.typeText("reader@example.org")
        app.buttons["signInSendCode"].tap()

        let code = app.textFields["signInCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "reader@example.org")).firstMatch.exists,
                      "the step names the address the code went to")
        XCTAssertFalse(app.buttons["signInContinue"].isEnabled, "six digits or nothing")
        capture(app, "16 Sign in — the code")
        code.tap()
        code.typeText("123456")
        app.buttons["signInContinue"].tap()

        // The sheet's ending is the menu, not a page of its own.
        XCTAssertFalse(app.textFields["signInCode"].waitForExistence(timeout: 5), "a signed-in reader is not still in the sheet")
        app.buttons["Account"].tap()
        XCTAssertTrue(app.buttons["Sign out"].waitForExistence(timeout: 5))
        XCTAssertTrue(named(app, "samplereader").waitForExistence(timeout: 5), "the menu says who you are")
        capture(app, "18 Signed-in account menu")
        app.buttons["Sign out"].tap()

        app.buttons["Account"].tap()
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 5), "letting go offers the way back in")
        XCTAssertFalse(app.buttons["Sign out"].exists)
    }

    /// The other half of the same flow: an address the quilt has never seen
    /// answers its code and is asked for a username, with the rule enforced in
    /// the sheet before the quilt is asked.
    func testNewAccountChoosesAUsername() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)

        app.buttons["Account"].tap()
        XCTAssertTrue(app.buttons["Sign in"].waitForExistence(timeout: 5))
        app.buttons["Sign in"].tap()
        let email = app.textFields["signInEmail"]
        XCTAssertTrue(email.waitForExistence(timeout: 5))
        email.tap()
        email.typeText("stranger@example.org")
        app.buttons["signInSendCode"].tap()

        let code = app.textFields["signInCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.tap()
        code.typeText("654321")
        app.buttons["signInContinue"].tap()

        // No account yet, so the quilt asks for a name before it makes one.
        let username = app.textFields["signInUsername"]
        XCTAssertTrue(username.waitForExistence(timeout: 5))
        capture(app, "17 Sign in — choosing a username")
        username.tap()
        username.typeText("-nope-")
        app.buttons["signInCreate"].tap()
        XCTAssertTrue(named(app, "That username won’t work").waitForExistence(timeout: 5),
                      "a hyphen at the end is said out loud, not silently refused")
        XCTAssertTrue(app.textFields["signInUsername"].exists, "and the step does not move")
        capture(app, "17a Sign in — the username rule")

        username.tap()
        let typed = (username.value as? String) ?? ""
        username.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count))
        username.typeText("new-reader")
        app.buttons["signInCreate"].tap()

        XCTAssertFalse(app.textFields["signInUsername"].waitForExistence(timeout: 5), "the account is made and the sheet is done")
        // A new account is welcomed once (GettingInFlowTests reads it).
        let skip = app.buttons["welcomeSkip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        skip.tap()
        XCTAssertFalse(app.staticTexts["welcomeHeading"].waitForExistence(timeout: 2), "and lets go when answered")
        app.buttons["Account"].tap()
        XCTAssertTrue(app.buttons["Sign out"].waitForExistence(timeout: 5))
        XCTAssertTrue(named(app, "new-reader").waitForExistence(timeout: 5), "the menu wears the name they chose")
    }

    /// Signed out, the heart on a card is neither a stub nor a link out of the
    /// app any more: it is the door into the native sheet.
    func testSignedOutHeartOpensSignIn() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)
        chooseView(app, "List")

        let heart = app.buttons["followChip-common-thread"]
        XCTAssertTrue(heart.waitForExistence(timeout: 10), "a card offers the heart whether or not anyone is signed in")
        capture(app, "19 A card’s heart, signed out")
        heart.tap()
        XCTAssertTrue(app.textFields["signInEmail"].waitForExistence(timeout: 5),
                      "following is native now, so the heart opens the sheet rather than the website")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.tabBars.buttons["Dashboard"].exists, "no account, no Dashboard")
    }

    /// The first authenticated act, end to end: follow from a card, find the
    /// patch on the Dashboard the account brought with it, and let go of it
    /// again from the profile's own standing.
    func testFollowFromACardAndUnfollowFromTheDashboard() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)
        signIn(app)

        chooseView(app, "List")
        let heart = app.buttons["followChip-common-thread"]
        XCTAssertTrue(heart.waitForExistence(timeout: 10))
        heart.tap()
        // The chip does not fill before the quilt has answered; once it has,
        // the card says what the reader now is to this patch.
        let following = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "followChip-common-thread", "Following")).firstMatch
        XCTAssertTrue(following.waitForExistence(timeout: 10), "the heart wears the state the server gave it")
        capture(app, "20 A followed card")

        let dashboard = app.tabBars.buttons["Dashboard"]
        XCTAssertTrue(dashboard.waitForExistence(timeout: 10), "an account brings its own tab")
        dashboard.tap()
        let row = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "dashboardRow", "Common Thread")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "what was followed is listed under Following")
        XCTAssertTrue(app.staticTexts["Following"].exists)
        capture(app, "21 Dashboard")

        row.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        let standing = app.buttons["relationshipControl"]
        XCTAssertTrue(standing.waitForExistence(timeout: 10), "the head wears the standing")
        standing.tap()
        app.buttons["Unfollow"].tap()
        XCTAssertTrue(app.buttons["relationshipFollow"].waitForExistence(timeout: 10), "letting go offers the way back in")
        app.buttons["closePatch"].tap()

        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "dashboardRow", "Common Thread")).firstMatch.waitForExistence(timeout: 5),
                       "and the Dashboard stops listing it")
    }

    /// The other act: asking a patch that approves its members, and taking the
    /// question back again. Withdrawing is not leaving (web ADR 088).
    func testRequestToJoinAndWithdraw() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)
        signIn(app)

        let tile = app.buttons["quiltTile-common-thread"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        let join = app.buttons["relationshipJoin"]
        XCTAssertTrue(join.waitForExistence(timeout: 10), "a claimed patch that takes members offers Join")
        XCTAssertTrue(app.buttons["relationshipFollow"].exists, "and a public one offers Follow beside it")
        capture(app, "22 Profile head — Follow and Join")
        join.tap()

        let message = app.textViews["joinMessage"].exists ? app.textViews["joinMessage"] : app.textFields["joinMessage"]
        XCTAssertTrue(message.waitForExistence(timeout: 5), "the sheet asks for the message this patch’s admins read")
        message.tap()
        message.typeText("I come every Saturday anyway.")
        capture(app, "23 The join sheet")
        // The patch approves its members, so the button asks rather than acts.
        let submit = app.buttons["joinSubmit"]
        XCTAssertTrue(submit.label.contains("Request to join"), "the button says what the policy will actually do")
        submit.tap()

        let requested = app.buttons["relationshipControl"]
        XCTAssertTrue(requested.waitForExistence(timeout: 10))
        XCTAssertEqual(requested.label, "Membership requested")
        capture(app, "24 Membership requested")
        requested.tap()
        app.buttons["Withdraw request"].tap()
        XCTAssertTrue(app.buttons["relationshipJoin"].waitForExistence(timeout: 10),
                      "a withdrawn request leaves the patch offering to be joined again")
    }

    /// The bell, end to end: an account brings it, the badge says how many,
    /// opening a row takes the reader to the thing the row is about, and the
    /// badge moves the moment it is read rather than on the next poll.
    func testBellShowsUnreadAndOpeningARowMarksItRead() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)
        signIn(app)

        let account = app.buttons["Account"]
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        XCTAssertTrue(wait(account, labelContains: "2 unread"), "the badge on the account is the quilt's own count")
        capture(app, "25 The account with a badge")

        account.tap()
        let bell = app.buttons["notificationBell"]
        XCTAssertTrue(bell.waitForExistence(timeout: 5), "an account brings the bell with it, under its own menu")
        bell.tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 10))
        capture(app, "26 Notifications")

        let reminder = app.buttons["notificationRow-notif-5"]
        XCTAssertTrue(reminder.waitForExistence(timeout: 10))
        reminder.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 10),
                      "a row about an event opens the event, inside the sheet it was tapped in")
        capture(app, "27 An event opened from a notification")

        app.navigationBars["Event"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 10))
        app.buttons["Done"].tap()

        XCTAssertTrue(wait(account, labelContains: "1 unread"),
                      "reading one takes the badge down straight away, not on the next poll")
    }

    /// The other act on the badge: everything read at once, and the empty
    /// state a filter earns once there is nothing unread left under it.
    func testMarkAllReadClearsTheBadge() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro"]
        app.launch()
        openSampleQuilt(app)
        signIn(app)

        let account = app.buttons["Account"]
        XCTAssertTrue(account.waitForExistence(timeout: 10))
        XCTAssertTrue(wait(account, labelContains: "2 unread"))
        account.tap()
        let bell = app.buttons["notificationBell"]
        XCTAssertTrue(bell.waitForExistence(timeout: 5))
        bell.tap()
        XCTAssertTrue(app.navigationBars["Notifications"].waitForExistence(timeout: 10))

        app.buttons["notificationsMenu"].tap()
        let markAll = app.buttons["Mark all read"]
        XCTAssertTrue(markAll.waitForExistence(timeout: 5))
        markAll.tap()

        // Nothing unread left, so the one filter that asks for unread rows
        // has nothing to draw — and says which absence it is reporting.
        app.buttons["notificationUnreadOnly"].tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet."].waitForExistence(timeout: 10))
        capture(app, "28 A filtered empty state")

        app.buttons["Done"].tap()
        XCTAssertTrue(wait(account, labelContains: "0 unread"),
                      "mark all read empties the whole table, so the badge goes to zero")
    }

    /// Polls an element's label rather than its existence: a badge arrives
    /// after the count does, which is a round trip later than the bell.
    private func wait(_ element: XCUIElement, labelContains text: String, timeout: TimeInterval = 10) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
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

    /// Anything on screen whose label carries this word — a menu's own rows
    /// are drawn by UIKit, and which element holds the handle is its business.
    private func named(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch
    }

    /// The view switcher is one button that unfolds into Quilt · Map · List.
    private func chooseView(_ app: XCUIApplication, _ view: String) {
        app.buttons["viewSwitcher"].tap()
        let option = app.buttons["view\(view)"]
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        option.tap()
    }

    private func openSampleQuilt(_ app: XCUIApplication) {
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
    }

    func testLargeTextAndDarkAppearance() {
        let app = XCUIApplication()
        app.launchArguments = ["--preview", "--skip-intro", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "--dark-preview"]
        app.launch()
        XCTAssertTrue(app.otherElements["firstLook"].waitForExistence(timeout: 10))
        capture(app, "06 Large text first look")
        let explore = app.buttons["exploreQuilt"]
        XCTAssertTrue(explore.waitForExistence(timeout: 10))
        capture(app, "07 Large text confirmation")
        explore.tap()
        XCTAssertTrue(app.navigationBars["Sample quilt"].waitForExistence(timeout: 10))
        capture(app, "08 Large text quilt")
        chooseView(app, "List")
        app.buttons["patchRow"].firstMatch.tap()
        XCTAssertTrue(app.buttons["closePatch"].waitForExistence(timeout: 10))
        capture(app, "09 Large text patch")
    }

    /// Pulls the docked profile up to its full height by dragging the sheet
    /// itself, as a finger does. `app.swipeUp()` starts at the middle of the
    /// screen, and on a tall phone the sheet at rest sits wholly below that,
    /// so the swipe pans the quilt behind it and the sheet never moves. A
    /// flick on the sheet is not enough either: the sheet sometimes lets a
    /// synthesized one go by. So the drag holds, carries the sheet's top up
    /// near the top of the screen, and is repeated until it stays there.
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

    private func scroll(_ app: XCUIApplication, to element: XCUIElement, swipes: Int = 8) -> Bool {
        for _ in 0..<swipes {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
