// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import Patchwork

/// The noticeboard's and the proposals' later parts: mentions, pins,
/// reactions, the moderation log, revisions, outcome notes, sense checks.
final class RoomTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }
    private func object<T: Encodable>(_ value: T) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    // MARK: Mentions

    private let rowan = Mention(username: "rowan", displayName: "Rowan Hale")

    func testOnlyAListedPersonIsAMention() {
        let found = { Mentions.places(in: $0, [self.rowan]).map(\.range) }
        XCTAssertEqual(found("Ask @rowan."), [4..<10])
        XCTAssertEqual(found("Ask @imani."), [])
        XCTAssertEqual(found("mail me at x@rowan"), [], "inside a word")
        XCTAssertEqual(found("@rowanhale"), [], "a longer handle")
        XCTAssertEqual(found("é @rowan @rowan"), [2..<8, 9..<15])
    }

    func testAMentionReadsAsTheirNameAndLeadsToThem() throws {
        let base = try XCTUnwrap(URL(string: "https://quilt.example.org"))
        let text = Markdown.inline("Ask @rowan or `@rowan`.", base: base, mentions: [rowan])
        XCTAssertEqual(String(text.characters), "Ask @Rowan Hale or @rowan.", "code is left alone")
        let link = try XCTUnwrap(text.runs.compactMap(\.link).first)
        XCTAssertEqual(Mentions.person(link, on: base), "rowan")
        XCTAssertNil(Mentions.person(link, on: URL(string: "https://elsewhere.example.org")!))
    }

    func testAHandleIsOfferedWhileItIsTyped() {
        let old = "Thanks @ro, see you", new = "Thanks @row, see you"
        let caret = Mentions.caret(old: old, new: new)
        XCTAssertEqual(caret, 11)
        let typing = Mentions.typing(in: new, caret: caret)
        XCTAssertEqual(typing?.query, "row")
        XCTAssertEqual(Mentions.completing(new, start: typing!.start, query: typing!.query, with: "rowan"), "Thanks @rowan , see you")
        XCTAssertNil(Mentions.typing(in: "a@b", caret: 3))
        XCTAssertNil(Mentions.typing(in: "@", caret: 1))
        XCTAssertNil(Mentions.typing(in: "@rowan ", caret: 7))
    }

    // MARK: The board

    func testAnOlderBoardHasNoPinsReactionsOrLog() throws {
        let page: NoticePage = try decode(#"{"items":[{"id":"n","title":"T"}],"next_cursor":"","may_post":true}"#)
        XCTAssertNil(page.mayPin)
        XCTAssertNil(page.items[0].reactions)
        XCTAssertFalse(page.items[0].pinned)
        let newer: NoticePage = try decode(#"{"items":[{"id":"n","title":"T","pinned_at":"2026-12-09T10:00:00Z","reactions":[],"mentions":[]}],"may_pin":false}"#)
        XCTAssertEqual(newer.mayPin, false)
        XCTAssertTrue(newer.items[0].pinned)
        XCTAssertEqual(newer.items[0].reactions, [])
    }

    func testTheLogNeverGuessesAName() throws {
        let line = { (json: String) in (try self.decode(json) as ModerationEntry).line }
        XCTAssertEqual(try line(#"{"id":"1","kind":"removed","actor":{"name":"Dee"},"subject":{"username":"max"}}"#), "Dee removed max.")
        XCTAssertEqual(try line(#"{"id":"1","kind":"removed","proposal":{"id":"p"},"subject":{"name":"Max"}}"#), "The members voted to remove Max.")
        XCTAssertEqual(try line(#"{"id":"1","kind":"reply_removed","actor":null,"by_instance_admin":true}"#), "An instance admin took down a reply to a notice.")
        XCTAssertNil(try line(#"{"id":"1","kind":"something_new"}"#))
    }

    // MARK: Proposals

    private func proposal(_ more: String) throws -> Proposal {
        try decode(#"{"id":"p","title":"Hours","body":"Ten.","author_id":"me","# + more + "}")
    }

    func testARevisionSendsOnlyWhatMoved() throws {
        let open = try proposal(#""status":"open","state":"voting""#)
        let made = try RevisionBody.make(title: "Hours", body: "Nine.", note: " Earlier ", was: open).get()
        XCTAssertEqual(made, RevisionBody(changeNote: "Earlier", title: nil, body: "Nine."))
        for (title, body, note, problem) in [("", "Ten.", "x", RevisionBody.Problem.untitled), ("Hours", "Ten.", "x", .unchanged), ("Hours", "Nine.", " ", .unexplained)] {
            guard case .failure(let found) = RevisionBody.make(title: title, body: body, note: note, was: open) else { return XCTFail("\(problem)") }
            XCTAssertEqual(found, problem)
        }
        XCTAssertTrue(ProposalRevising.mayRevise(open, me: "me"))
        XCTAssertFalse(ProposalRevising.mayRevise(open, me: "somebody"))
        XCTAssertFalse(ProposalRevising.mayRevise(try proposal(#""status":"approved""#), me: "me"))
        XCTAssertFalse(ProposalRevising.mayRevise(try proposal(#""status":"open","seats_contested":1"#), me: "me"))
    }

    func testARevisionIsReadAgainstTheOneAfterIt() throws {
        let now = try proposal(#""status":"open""#)
        let rows = [ProposalRevision(id: "1", title: "A", body: "a"), ProposalRevision(id: "2", title: "B", body: "b")]
        XCTAssertEqual(RevisionHistorySection.after(0, in: rows, now: now).title, "B")
        XCTAssertEqual(RevisionHistorySection.after(1, in: rows, now: now).body, "Ten.")
    }

    func testOutcomeNotesBelongToASettledQuestion() throws {
        let note = #""outcomes":[{"id":"o","body":"Next week."}]"#
        XCTAssertTrue(OutcomeNote.shows(on: try proposal(#""status":"approved","# + note)))
        XCTAssertTrue(OutcomeNote.shows(on: try proposal(#""status":"rejected","can_add_outcome":true"#)))
        XCTAssertFalse(OutcomeNote.shows(on: try proposal(#""status":"approved","outcomes":[]"#)))
        XCTAssertFalse(OutcomeNote.shows(on: try proposal(#""status":"open","# + note)))
        XCTAssertTrue(OutcomeNote.shows(on: try proposal(#""status":"withdrawn","state":"sounded","sense_check":true,"can_add_outcome":true"#)))
        let struck = OutcomeNote(id: "o", authorName: "Imani", struck: true, struckByAuthor: false, struckByName: "Rowan")
        XCTAssertEqual(struck.withdrawnLine, "Rowan withdrew a note by Imani.")
    }

    func testASenseCheckSendsItsWordsAndItsWindowAlone() throws {
        var draft = ProposalDraft()
        draft.title = "Sundays?"
        draft.kind = .removal
        draft.durationHours = 48
        draft.senseCheck = true
        XCTAssertNil(ProposalPosting.problem(draft), "a type chosen before it no longer matters")
        let rules: GovernanceRules = try decode(#"{"decision_method":"admin"}"#)
        let body = try object(ProposalBody(draft, rules: rules, isPatchAdmin: true, ai: .off))
        XCTAssertEqual(Set(body.keys), ["title", "body", "sense_check", "duration_hours"])
        XCTAssertEqual(body["sense_check"] as? Bool, true)
    }
}
