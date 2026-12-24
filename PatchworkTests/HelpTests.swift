// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import Patchwork

/// Help requests, volunteering and feedback: what the app says about what
/// the server sent, and what it sends back.
final class HelpTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private func decode<T: Decodable>(_ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }
    private func object<T: Encodable>(_ value: T) throws -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(value)) as? [String: Any])
    }

    // MARK: A request

    func testAnOfferCarriesNoNameOrAddress() throws {
        let offer: HelpRequest = try decode(#"{"id":"r","view":"offered","kind_name":"Lifts","area_name":null,"state":"open","for_patch":false,"can":{"accept":true,"decline_offer":true},"my_help":{"accepted":false,"given":false}}"#)
        XCTAssertNil(offer.whoFor(patch: "Repair Cafe"))
        XCTAssertNil(offer.address)
        XCTAssertEqual(offer.can?.accept, true)
        XCTAssertEqual(offer.can?.declineOffer, true)
        XCTAssertEqual(HelpRequests.helpingWord(offer), "Waiting for your answer")
        let own: HelpRequest = try decode(#"{"id":"r","view":"coordinating","for_patch":true,"recipient":null}"#)
        XCTAssertEqual(own.whoFor(patch: "Repair Cafe"), "Repair Cafe")
    }

    func testADayStaysADay() {
        let day = HelpRequest(id: "r", wantedAt: "2027-01-12")
        XCTAssertEqual(day.when(zone: utc), day.when(zone: TimeZone(identifier: "Pacific/Auckland")!))
        XCTAssertNil(HelpRequest(id: "r").when(zone: utc))
    }

    func testThoseOnARequestComeFirstAndOnce() {
        let request = HelpRequest(id: "r", helpers: [HelpPerson(userId: "b", accepted: true)], candidates: [HelpPerson(userId: "a"), HelpPerson(userId: "b")])
        XCTAssertEqual(request.choices.map(\.userId), ["b", "a"])
        XCTAssertEqual(request.placesTaken, 1)
    }

    func testTheProfileLeadsWithWhatWaitsOnTheReader() {
        let mine = MyHelpRequests(
            asked: [HelpRequest(id: "asked", state: "received"), HelpRequest(id: "done", state: "confirmed"), HelpRequest(id: "given", state: "given")],
            helping: [HelpRequest(id: "helping", state: "open", myHelp: .init(accepted: true)), HelpRequest(id: "offer", state: "open", myHelp: .init(accepted: false))])
        XCTAssertEqual(HelpRequests.glimpse(mine, zone: utc).map(\.id), ["offer", "given", "helping"])
    }

    // MARK: Writing one down

    func testWhatADraftOwes() {
        var draft = HelpRequestDraft(who: .person)
        XCTAssertEqual(draft.problem, "Choose a help type.")
        draft.kindID = "k"
        XCTAssertEqual(draft.problem, "Say who it is for.")
        draft.name = "Ana"
        XCTAssertEqual(draft.problem, "Say how to reach them.")
        draft.contact = "555 0100"
        XCTAssertEqual(draft.problem, "Say what is needed.")
        draft.description = "A lift"
        XCTAssertNil(draft.problem)
        draft.dates = [Date(), Date()]
        XCTAssertEqual(draft.problem, "A date is listed twice.")
    }

    func testEachDoorSendsItsOwnShape() throws {
        var draft = HelpRequestDraft(who: .me, kindID: "k", description: " A lift ")
        XCTAssertEqual(Set(try object(draft.body).keys), ["kind_id", "description", "address", "hands_wanted"], "no contact leaves the last one standing")
        XCTAssertEqual(draft.body.description, "A lift")
        draft.who = .patch
        XCTAssertEqual(try object(draft.body)["for_patch"] as? Bool, true)
        draft.who = .person
        draft.name = "Ana"
        draft.contact = "555"
        XCTAssertEqual(try object(draft.body)["for"] as? [String: String], ["name": "Ana", "contact": "555"])
        let day = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 5))!
        draft.dates = [day]
        XCTAssertEqual(try object(draft.body)["wanted_at"] as? String, "2027-01-05")
        draft.dates.append(Calendar.current.date(byAdding: .day, value: 7, to: day)!)
        let several = try object(draft.body)
        XCTAssertEqual(several["dates"] as? [String], ["2027-01-05", "2027-01-12"])
        XCTAssertNil(several["wanted_at"])
    }

    func testOneAnswerOrOneForEachDate() throws {
        XCTAssertEqual((try decode(#"{"id":"a"}"#) as HelpRequestMade).ids, ["a"])
        XCTAssertEqual((try decode(#"{"group_id":"g","requests":[{"id":"a"},{"id":"b"}]}"#) as HelpRequestMade).ids, ["a", "b"])
    }

    // MARK: Volunteering

    private let areas = [HelpArea(id: "n", name: "North"), HelpArea(id: "s", name: "South")]
    private let kind = VolunteerKind(id: "k", name: "Lifts", questions: [HelpQuestion(id: "q", prompt: "When?", required: true)])

    func testAnAskIsSentWhole() throws {
        var draft = VolunteerDraft(kind: kind, mine: nil)
        XCTAssertEqual(draft.problem(kind, areas: areas, mine: nil), "Choose at least one area.")
        draft.areaIDs = ["s", "n", "gone"]
        XCTAssertEqual(draft.problem(kind, areas: areas, mine: nil), "Answer the required questions.")
        draft.answers["q"] = " Mornings "
        XCTAssertNil(draft.problem(kind, areas: areas, mine: nil))
        let body = try object(draft.body(kind, areas: areas))
        XCTAssertEqual(body["area_ids"] as? [String], ["n", "s"], "the patch's order, and only areas it still keeps")
        XCTAssertEqual(body["answers"] as? [[String: String]], [["question_id": "q", "answer": "Mornings"]])
        XCTAssertNil(body["visible"], "left out, the listing choice stands")
    }

    func testADeclinedAreaIsNotTickedAndSaysWhen() {
        let mine = VolunteerAsk(kindId: "k", areas: [.init(areaId: "n", status: "declined", askAgainAfter: "2027-02-01T00:00:00Z"), .init(areaId: "s", status: "active")])
        XCTAssertEqual(VolunteerDraft(kind: kind, mine: mine).areaIDs, ["s"])
        let rows = VolunteerStanding.rows(mine, areas: areas)
        XCTAssertEqual(rows.map(\.word), ["Declined", "Approved"])
        XCTAssertNotNil(rows[0].again)
        XCTAssertNil(rows[1].again)
    }

    func testAnApprovalFromBeforeTheAreas() {
        let mine = VolunteerAsk(kindId: "k", areas: [.init(status: "active")])
        XCTAssertEqual(VolunteerStanding.rows(mine, areas: areas).map(\.word), ["Approved before areas, not for any one area"])
        XCTAssertEqual(VolunteerStanding.rows(mine, areas: []).map(\.word), ["Approved"])
        let declined = VolunteerAsk(kindId: "k", areas: [.init(status: "declined")])
        XCTAssertTrue(VolunteerStanding.offersAskAgain(declined, areas: []))
        XCTAssertFalse(VolunteerStanding.offersAskAgain(declined, areas: areas))
    }

    func testTheSectionsFollowWhoIsReading() {
        XCTAssertEqual(HelpSection.shown(Volunteering()), [.volunteer])
        XCTAssertEqual(HelpSection.shown(Volunteering(viewer: .init(coordinates: true))), [.requests, .volunteers, .volunteer])
        let approved = [VolunteerAsk(kindId: "k", areas: [.init(status: "active")])]
        XCTAssertEqual(HelpSection.shown(Volunteering(mine: approved, viewer: .init(member: true))), [.yours, .volunteer])
        XCTAssertEqual(HelpSection.shown(Volunteering(mine: approved)), [.volunteer], "only a member is put on a request")
    }

    func testTheQueueIsOneCardAPersonAndKind() {
        let row = { (id: String, area: String, user: String) in VolunteerQueueRow(id: id, kindId: "k", areaId: area, userId: user) }
        let cards = VolunteerCard.cards([row("1", "s", "a"), row("2", "n", "b"), row("3", "n", "a")], areas: areas)
        XCTAssertEqual(cards.map { $0.rows.map(\.id) }, [["3", "1"], ["2"]])
    }

    func testAYesThatAdmitsAsksFirst() {
        let stranger = VolunteerQueueRow(id: "1", status: "pending", isMember: false)
        XCTAssertEqual(VolunteerAnswer.approve.confirmation(stranger)?.label, "Make them a member")
        XCTAssertNil(VolunteerAnswer.decline.confirmation(stranger))
        let member = VolunteerQueueRow(id: "1", status: "active", isMember: true)
        XCTAssertEqual(VolunteerAnswer.decline.confirmation(member)?.prompt, "They stay a member.")
    }

    func testAPatchWithNothingToSayHasNoSection() throws {
        let make = { (data: Volunteering) in HelpGlimpse.make(data, mine: nil, review: nil, waiting: nil, patch: "P", zone: self.utc) }
        XCTAssertNil(make(Volunteering()))
        let open = try XCTUnwrap(make(Volunteering(kinds: [kind])))
        XCTAssertEqual(open.act, "Sign up")
        XCTAssertEqual(open.kinds, "Lifts")
    }

    // MARK: Links

    func testHelpLinksOpenHere() {
        XCTAssertEqual(NotificationLink.route("/patches/p/lend-a-hand"), .lendAHand(slug: "p", section: nil))
        XCTAssertEqual(NotificationLink.route("/patches/p/lend-a-hand/volunteers"), .lendAHand(slug: "p", section: .volunteers))
        XCTAssertEqual(NotificationLink.route("/patches/p/ask-for-a-hand"), .askForAHand(slug: "p"))
        XCTAssertEqual(NotificationLink.route("/patches/p/help/019f"), .helpRequest(slug: "p", id: "019f"))
        XCTAssertEqual(NotificationLink.route("/patches/p/help/new"), .lendAHand(slug: "p", section: .requests))
        XCTAssertEqual(NotificationLink.route("/feedback"), .feedback)
    }

    // MARK: Feedback

    func testOnlyABrokenThingSaysWhatItWasSentFrom() throws {
        let plain = FeedbackBody.make(topic: .personOrPost, text: " Hello ", replyTo: " a@example.org ", signedIn: false, client: "app")
        XCTAssertEqual(plain, FeedbackBody(topic: "person_or_post", body: "Hello", replyTo: "a@example.org"))
        XCTAssertEqual(Set(try object(plain).keys), ["topic", "body", "reply_to"])
        let broken = FeedbackBody.make(topic: .broken, text: "x", replyTo: "a@example.org", signedIn: true, client: "app")
        XCTAssertNil(broken.replyTo, "an account is answered in its notifications")
        XCTAssertEqual(broken.client, "app")
        XCTAssertNotNil(broken.page)
    }
}
