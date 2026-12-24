// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import Patchwork

/// Repeating, co-hosts, going and cancelled. The repeat cases are the web's
/// own (web/src/test/repeat.test.js), so the two forms send one rule.
final class EventMarksTests: XCTestCase {
    private let zone = TimeZone(identifier: "America/New_York")!
    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 19) -> Date {
        EventRepeat.calendar(zone).date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
    private func decode<T: Decodable>(_ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }
    private func event(_ more: String = "") throws -> PatchworkEvent {
        try decode(#"{"id":"e","title":"Mending","starts_at":"2027-01-12T23:00:00Z","ends_at":"2027-01-13T01:00:00Z","timezone":"America/New_York","node_name":"Studio","node_slug":"studio","status":"active""# + more + "}")
    }

    // MARK: Repeating

    func testAStartIsReadOnTheEventsClock() {
        let parts = EventRepeat.Parts(at(2027, 1, 12, 23), zone: zone)
        XCTAssertEqual(parts.day, 12)
        XCTAssertEqual(parts.weekday, "tu")
        XCTAssertEqual(parts.nth, 2)
        XCTAssertFalse(parts.isLast)
    }

    func testLastIsOfferedOnlyOnTheLastOfItsWeekday() {
        let choices = { (day: Int) in EventRepeat.choices(EventRepeat.Parts(self.at(2027, 1, day), zone: self.zone)).map(\.choice) }
        XCTAssertEqual(choices(12), [.none, .weekly, .monthlyDate, .monthlyWeekday])
        XCTAssertEqual(choices(26), [.none, .weekly, .monthlyDate, .monthlyWeekday, .monthlyLast])
        // A fifth Friday is only ever "the last Friday".
        XCTAssertEqual(choices(29), [.none, .weekly, .monthlyDate, .monthlyLast])
    }

    func testTheRuleAFormSends() {
        var draft = RepeatDraft()
        XCTAssertNil(draft.rule(start: at(2027, 1, 12), zone: zone))
        draft.choice = .weekly
        draft.interval = 2
        draft.weekdays = ["th"]
        XCTAssertEqual(draft.rule(start: at(2027, 1, 12), zone: zone), RepeatRule(freq: "weekly", interval: 2, weekdays: ["tu", "th"]))
        draft = RepeatDraft()
        draft.choice = .monthlyLast
        draft.hasUntil = true
        draft.until = at(2027, 6, 30)
        XCTAssertEqual(draft.rule(start: at(2027, 1, 26), zone: zone),
                       RepeatRule(freq: "monthly_weekday", interval: 1, ordinal: -1, until: "2027-06-30"))
    }

    func testAStoredRuleReadsBackIntoTheSameRule() {
        let rule = RepeatRule(freq: "weekly", interval: 2, weekdays: ["mo", "we"], until: "2027-06-30")
        XCTAssertEqual(RepeatDraft(rule: rule, zone: zone).rule(start: at(2027, 3, 1), zone: zone), rule)
        XCTAssertEqual(RepeatDraft(rule: RepeatRule(freq: "monthly_weekday", ordinal: -1), zone: zone).choice, .monthlyLast)
        XCTAssertEqual(RepeatDraft(rule: nil, zone: zone).choice, .none)
    }

    func testALastDateBeforeTheFirstIsRefused() {
        var draft = RepeatDraft()
        draft.choice = .weekly
        draft.hasUntil = true
        draft.until = at(2027, 1, 11)
        XCTAssertNotNil(draft.problem(start: at(2027, 1, 12), zone: zone))
        draft.until = at(2027, 1, 12, 1)
        XCTAssertNil(draft.problem(start: at(2027, 1, 12), zone: zone))
    }

    func testTheRuleInWords() {
        let say = { (rule: RepeatRule, start: Date?) in EventRepeat.sentence(rule, start: start, zone: self.zone) }
        XCTAssertEqual(say(RepeatRule(freq: "weekly", interval: 1, weekdays: ["tu"]), nil), "Repeats every week on Tuesday")
        XCTAssertEqual(say(RepeatRule(freq: "weekly", interval: 2, weekdays: ["mo", "we", "fr"]), nil),
                       "Repeats every 2 weeks on Monday, Wednesday and Friday")
        // Midnight UTC on the 10th is still Tuesday the 9th in New York.
        XCTAssertEqual(say(RepeatRule(freq: "monthly_weekday", interval: 1, ordinal: 2), at(2027, 2, 9)),
                       "Repeats every month on the second Tuesday")
        XCTAssertEqual(say(RepeatRule(freq: "monthly_date", interval: 1, monthDay: 31), at(2027, 2, 28)),
                       "Repeats every month on the 31st, or the last day of a shorter month")
        XCTAssertTrue(say(RepeatRule(freq: "weekly", interval: 1, weekdays: ["tu"], until: "2027-06-30"), nil).contains("2027"))
        XCTAssertEqual(EventRepeat.ordinal(22), "22nd")
        XCTAssertEqual(EventRepeat.ordinal(11), "11th")
    }

    func testTheRowSaysOnlyHowOften() {
        XCTAssertEqual(EventRepeats(freq: "weekly", interval: 1).label, "Repeats weekly")
        XCTAssertEqual(EventRepeats(freq: "monthly", interval: 3).label, "Repeats every 3 months")
        XCTAssertNil(EventRepeats(freq: "yearly", interval: 1).label)
    }

    // MARK: Cancelled

    /// Three answers, not two: on, off, and a quilt too old to say.
    func testAQuiltThatNeverSaidIsNotAQuiltThatSaidItIsOn() throws {
        let silent = try event(), on = try event(#","cancelled_at":null"#), off = try event(#","cancelled_at":"2027-01-10T12:00:00Z""#)
        XCTAssertFalse(silent.cancelled); XCTAssertFalse(silent.$cancelledAt)
        XCTAssertFalse(on.cancelled); XCTAssertTrue(on.$cancelledAt)
        XCTAssertTrue(off.cancelled); XCTAssertTrue(off.$cancelledAt)
    }

    // MARK: Paid

    func testUnsaidNeverReadsAsFree() throws {
        XCTAssertNil(try event().admissionLabel)
        XCTAssertNil(try event(#","admission":"sliding""#).admissionLabel)
        XCTAssertEqual(try event(#","admission":"paid""#).admissionLabel, "Paid")
    }

    // MARK: Going

    func testGoingIsOfferedUntilTheEventEndsAndCanAlwaysBeTakenBack() throws {
        let open = try event(#","viewer_going":false"#), held = try event(#","viewer_going":true"#)
        let during = at(2027, 1, 12, 19), after = at(2027, 1, 13, 9)
        XCTAssertTrue(Going.offered(open, signedIn: true, now: during))
        XCTAssertFalse(Going.offered(open, signedIn: true, now: after))
        XCTAssertTrue(Going.offered(held, signedIn: true, now: after))
        XCTAssertFalse(Going.offered(open, signedIn: false, now: during))
        XCTAssertFalse(Going.offered(try event(), signedIn: true, now: during), "an older quilt keeps no mark")
    }

    // MARK: Hosts

    func testARowNamesTwoCoHostsAndCountsTheRest() throws {
        let many = try event(#","co_hosts":[{"name":"A","slug":"a"},{"name":"B","slug":"b"},{"name":"C","slug":"c"}]"#)
        XCTAssertEqual(many.hostsLine()?.names, "Studio · A · B")
        XCTAssertEqual(many.hostsLine()?.more, 1)
        XCTAssertNil(try event().hostsLine(on: "studio"), "a patch's own calendar does not repeat its name")
        XCTAssertEqual(try event().hostsLine(on: "elsewhere")?.names, "Studio")
    }

    func testHostedByReadsAsASentence() {
        XCTAssertEqual(EventHosts.sentence(["A"]), "Hosted by A")
        XCTAssertEqual(EventHosts.sentence(["A", "B"]), "Hosted by A and B")
        XCTAssertEqual(EventHosts.sentence(["A", "B", "C"]), "Hosted by A, B, and C")
    }

    func testTheSideThatDidNotAskConfirms() throws {
        let page = try event(#","links":[{"id":"l","node_id":"n","node_name":"N","node_slug":"n","status":"pending","initiated_by":"owner"}]"#)
        let link = try XCTUnwrap(page.links?.first)
        XCTAssertTrue(EventHosts.mayConfirm(link, ownerSide: false, linkedSide: true))
        XCTAssertFalse(EventHosts.mayConfirm(link, ownerSide: true, linkedSide: false))
    }

    func testASaveAsksOnlyForWhatChanged() {
        let before = [CoHostRow(nodeId: "1", slug: "a", name: "A"), CoHostRow(nodeId: "2", slug: "b", name: "B")]
        var kept = before[1]
        kept.canEdit = true
        let after = [kept, CoHostRow(nodeId: "3", slug: "c", name: "C")]
        XCTAssertEqual(EventHosts.requests(from: before, to: after), [
            .remove(nodeId: "1", name: "A"), .pen(nodeId: "2", name: "B", canEdit: true), .ask(slug: "c", name: "C", canEdit: false),
        ])
        XCTAssertEqual(EventHosts.requests(from: before, to: before), [])
    }
}
