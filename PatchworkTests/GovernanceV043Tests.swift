// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import Patchwork

/// What web v0.43.0 changed under a proposal, checked as values: a sense
/// check in both of its shapes and every gate that keeps it from reading as
/// a vote, a reject that must say why, and a removal vote whose names are
/// kept back.
final class GovernanceV043Tests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private func proposal(_ json: String) throws -> Proposal {
        try decoder().decode(Proposal.self, from: Data(json.utf8))
    }

    private let now = ISO8601DateFormatter().date(from: "2026-12-14T12:00:00Z")!

    /// A sense check's page as `GetProposal` sends it: the ballot made inert,
    /// the counts on their own object. `extra` goes first, so it wins.
    private func sense(status: String = "open", state: String? = "sounding", endsAt: String = "2026-12-17T12:00:00Z",
                       mark: String? = nil, extra: String = "") throws -> Proposal {
        let stateField = state.map { ",\"state\":\"\($0)\"" } ?? ""
        let object = mark ?? """
        {"open":true,"closes_at":"\(endsAt)","counts":{"good":2,"better":1,"rethink":0},"answered":3,"members":12,
         "my_answer":"better","can_answer":true}
        """
        return try proposal("""
        {"id":"s"\(extra),"title":"Sundays?","author_id":"u2","author_name":"Imani Osei","status":"\(status)"\(stateField),
         "proposal_type":"other","created_at":"2026-12-01T12:00:00Z","voting_ends_at":"\(endsAt)",
         "approve_count":0,"reject_count":0,"abstain_count":0,"voters":[],"my_vote":"","can_vote":false,"can_decide":false,
         "eligible_voters":0,"reject_needs_reason":false,"my_reason_comment_id":null,"voter_names":"shown",
         "applied_at":"","sense_check":\(object)}
        """)
    }

    private func vote(extra: String = "") throws -> Proposal {
        try proposal("""
        {"id":"p"\(extra),"title":"Lend the loom","status":"open","state":"voting","proposal_type":"action",
         "created_at":"2026-12-04T12:00:00Z","voting_ends_at":"2026-12-18T12:00:00Z","approve_count":2,"reject_count":1,
         "abstain_count":0,"my_vote":"approve","can_vote":true,"eligible_voters":12,
         "voting_terms":{"decision_method":"consensus","quorum_percent":20},
         "voters":[{"user_id":"u5","display_name":"Mara Quinn","username":"mara","value":"reject","counted":true,
                    "reason_comment_id":"c1"}]}
        """)
    }

    // MARK: - A sense check's two shapes

    func testTheMarkReadsEveryShapeAndNeverFailsTheProposal() throws {
        let row = try proposal(#"{"id":"a","title":"T","status":"open","state":"sounding","sense_check":true}"#)
        XCTAssertEqual(row.senseCheck, .row)
        XCTAssertTrue(row.isSenseCheck)
        XCTAssertNil(row.sense, "a list row carries no counts")

        let ordinary = try proposal(#"{"id":"b","title":"T","status":"open","state":"voting","sense_check":false}"#)
        XCTAssertEqual(ordinary.senseCheck, SenseMark.no)
        XCTAssertFalse(ordinary.isSenseCheck)

        let null = try proposal(#"{"id":"c","title":"T","status":"open","sense_check":null}"#)
        XCTAssertFalse(null.isSenseCheck)
        let missing = try proposal(#"{"id":"d","title":"T","status":"open"}"#)
        XCTAssertNil(missing.senseCheck, "an older server says nothing at all")
        XCTAssertFalse(missing.isSenseCheck)

        let odd = try proposal(#"{"id":"e","title":"T","status":"open","sense_check":"perhaps"}"#)
        XCTAssertFalse(odd.isSenseCheck, "a value it cannot read is not one, and the proposal still decodes")

        let detail = try sense()
        XCTAssertTrue(detail.isSenseCheck)
        let counts = try XCTUnwrap(detail.sense)
        XCTAssertEqual([counts.good, counts.better, counts.rethink], [2, 1, 0])
        XCTAssertEqual(counts.answered, 3)
        XCTAssertEqual(counts.members, 12)
        XCTAssertEqual(counts.myAnswer, "better")
        XCTAssertTrue(counts.open)
        XCTAssertTrue(counts.canAnswer)
        XCTAssertEqual(counts.closesAt, "2026-12-17T12:00:00Z")
    }

    func testAnObjectWithOddFieldsKeepsWhatItCanRead() throws {
        let p = try sense(mark: #"{"open":"yes","counts":{"good":4},"answered":4,"my_answer":null}"#)
        let counts = try XCTUnwrap(p.sense)
        XCTAssertFalse(counts.open)
        XCTAssertEqual(counts.good, 4)
        XCTAssertEqual(counts.better, 0)
        XCTAssertNil(counts.myAnswer)
        XCTAssertFalse(counts.canAnswer)
    }

    // MARK: - What it is called

    func testTheWordsForEachStateReadStateBeforeStatus() throws {
        let open = try sense()
        XCTAssertEqual(SenseRules.rowWord(open), "open")
        XCTAssertEqual(open.outcome, "open")
        XCTAssertTrue(open.outcomeIsOpen)
        XCTAssertFalse(open.outcomeIsDecision)
        XCTAssertEqual(SenseRules.rowLine(open, now: now), "3d left")
        XCTAssertEqual(SenseRules.banner(open, now: now), "Sense check. 3 days left. Nothing is decided by it.")
        XCTAssertEqual(VoteRules.banner(open, now: now), "Sense check. 3 days left. Nothing is decided by it.")

        let pastItsClock = try sense(endsAt: "2026-12-14T11:00:00Z")
        XCTAssertEqual(SenseRules.rowLine(pastItsClock, now: now), "closing")
        XCTAssertEqual(SenseRules.banner(pastItsClock, now: now), "Sense check. The time is up. Nothing is decided by it.")

        let noClock = try sense(endsAt: "")
        XCTAssertNil(SenseRules.rowLine(noClock, now: now))
        XCTAssertEqual(SenseRules.banner(noClock, now: now), "Sense check. Nothing is decided by it.")

        let closed = try sense(status: "withdrawn", state: "sounded", endsAt: "2026-12-09T12:00:00Z")
        XCTAssertEqual(closed.outcome, "closed", "a closed one carries `withdrawn` without anybody withdrawing it")
        XCTAssertNil(SenseRules.rowLine(closed, now: now), "the badge has said it")
        XCTAssertEqual(SenseRules.banner(closed, now: now), "This sense check has closed. Nothing was decided.")

        let withdrawn = try sense(status: "withdrawn", state: "withdrawn")
        XCTAssertEqual(withdrawn.outcome, "withdrawn")
        XCTAssertEqual(SenseRules.banner(withdrawn, now: now), "Withdrawn by the author.")

        let listRow = try proposal(#"{"id":"r","title":"T","status":"open","state":"sounding","sense_check":true,"voting_ends_at":"2026-12-16T12:00:00Z"}"#)
        XCTAssertEqual(PatchProposalList.rowLine(listRow, now: now), "2d left")
        XCTAssertEqual(PatchProposalList.bylineWord(listRow), "asked by")
        XCTAssertEqual(PatchGovernanceHome.senseChecksLine(1), "1 sense check")
        XCTAssertEqual(PatchGovernanceHome.senseChecksLine(2), "2 sense checks")
    }

    // MARK: - Never a vote

    func testEveryVoteGateIsClosedOnASenseCheckEvenWithNoState() throws {
        for p in [try sense(), try sense(state: nil, extra: #","can_vote":true"#)] {
            XCTAssertFalse(VoteRules.isVoting(p))
            XCTAssertFalse(VoteRules.castsBelow(p, now: now))
            XCTAssertFalse(VoteRules.showsVoteSection(p))
            XCTAssertFalse(VoteRules.showsButtons(p))
            XCTAssertFalse(VoteRules.soleVoter(p))
            XCTAssertFalse(VoteRules.needsMyVote(p))
            XCTAssertFalse(p.isDirectChange, "an empty voter list on a question is not a change somebody applied")
            XCTAssertEqual(ProposalDeciding.acts(p, standing: .active(.admin), acting: true), [])
        }
        let stateless = try sense(state: nil)
        XCTAssertEqual(stateless.outcome, "open", "with no state, an open status is still an open question")
    }

    func testOnlyItsAuthorWithdrawsItAndOnlyWhileItsClockRuns() throws {
        let mine = try sense(extra: #","author_id":"me""#)
        XCTAssertTrue(ProposalPosting.mayWithdraw(mine, me: "me", now: now))
        XCTAssertFalse(ProposalPosting.mayWithdraw(mine, me: "someone", now: now))
        let ended = try sense(endsAt: "2026-12-14T11:00:00Z", extra: #","author_id":"me""#)
        XCTAssertFalse(ProposalPosting.mayWithdraw(ended, me: "me", now: now), "the server refuses once the window has ended")
        XCTAssertEqual(ProposalPosting.withdrawLabel(mine), "Withdraw this sense check")
        XCTAssertEqual(ProposalPosting.withdrawMessage(mine), "It cannot be reopened.", "withdrawing one tells no members")
        let ordinary = try vote()
        XCTAssertEqual(ProposalPosting.withdrawLabel(ordinary), "Withdraw this proposal")
        XCTAssertEqual(ProposalPosting.withdrawMessage(ordinary), ProposalPosting.withdrawMessage)
    }

    // MARK: - The counts

    func testTheCountsAreSharesOfThoseWhoAnswered() throws {
        XCTAssertEqual(SenseRules.share(2, of: 4), 0.5)
        XCTAssertEqual(SenseRules.share(0, of: 0), 0, "nobody answered: no bar, not a division by zero")
        let counts = SenseCheck(open: false, good: 4, better: 2, rethink: 1, answered: 7, members: 12, myAnswer: "better")
        XCTAssertEqual(SenseRules.count(.rethink, in: counts), 1)
        XCTAssertEqual(SenseRules.answeredLine(counts), "7 of 12 members answered")
        XCTAssertEqual(SenseRules.youAnswered(counts), "You answered: Could be better.")
        var open = counts
        open.open = true
        XCTAssertNil(SenseRules.youAnswered(open), "said once it has closed")
        XCTAssertNil(SenseRules.youAnswered(SenseCheck(open: false)), "and only to a reader who answered")
        XCTAssertEqual(SenseRules.Answer.allCases.map(\.label), ["Looks good", "Could be better", "Needs a rethink"])
        XCTAssertEqual(SenseRules.Answer.allCases.map(\.identifier), ["senseGood", "senseBetter", "senseRethink"])
    }

    // MARK: - A reject that says why

    func testAReasonIsAskedOnlyOfARejectThatNeedsOne() throws {
        let required = try vote(extra: #","reject_needs_reason":true,"my_reason_comment_id":null"#)
        XCTAssertTrue(VoteRules.asksReason(required, for: .reject))
        XCTAssertFalse(VoteRules.asksReason(required, for: .approve))
        XCTAssertFalse(VoteRules.asksReason(required, for: .abstain))

        let held = try vote(extra: #","reject_needs_reason":true,"my_reason_comment_id":"c9""#)
        XCTAssertFalse(VoteRules.asksReason(held, for: .reject), "a live reason already stands")

        let notRequired = try vote(extra: #","reject_needs_reason":false"#)
        XCTAssertFalse(VoteRules.asksReason(notRequired, for: .reject))
        XCTAssertFalse(VoteRules.asksReason(try vote(), for: .reject), "an older server asks nothing")

        XCTAssertFalse(VoteRules.reasonReady("   \n"))
        XCTAssertTrue(VoteRules.reasonReady("Not over the winter show."))
        let long = String(repeating: "é", count: 2001)
        XCTAssertFalse(VoteRules.reasonReady(long), "counted in runes, as the server counts")
        XCTAssertEqual(VoteRules.reasonCharactersLeft(String(repeating: "a", count: 1900)), 100)
    }

    func testTheVoteBodyCarriesAReasonOnlyWhenThereIsOne() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(VoteBody(value: "approve")), as: UTF8.self), #"{"value":"approve"}"#)
        XCTAssertEqual(String(decoding: try encoder.encode(VoteBody(value: "reject", reason: "Because.")), as: UTF8.self),
                       #"{"reason":"Because.","value":"reject"}"#)
    }

    func testAVotersReasonAndACommentsTagDecode() throws {
        let p = try vote()
        XCTAssertEqual(p.voters?.first?.reasonCommentId, "c1")
        let comment = try decoder().decode(ProposalComment.self, from: Data(#"{"id":"c1","body":"Not in winter.","vote_reason":true}"#.utf8))
        XCTAssertEqual(comment.voteReason, true)
    }

    func testDeletingAReasonSaysTheRejectStays() {
        let reason = ProposalComment(id: "c", voteReason: true)
        XCTAssertEqual(Discussion.deleteMessage(reason, mine: true), "Your reject stays until you change your vote.")
        XCTAssertEqual(Discussion.deleteMessage(reason, mine: false), "Their reject stays.")
        let withReplies = ProposalComment(id: "c", replies: [ProposalComment(id: "r")], voteReason: true)
        XCTAssertEqual(Discussion.deleteMessage(withReplies, mine: false), "Its 1 reply goes with it. Their reject stays.")
        XCTAssertNil(Discussion.deleteMessage(ProposalComment(id: "plain"), mine: true))
    }

    // MARK: - Names kept back

    func testTheSentenceForEachReasonNamesAreKeptBack() throws {
        let cases: [(String?, String?)] = [
            ("after_close", "Names are shown when voting closes."),
            ("withdrawn", "This vote was withdrawn, so names are not shown."),
            ("room_only", "Names on this vote are shown to the patch's members."),
            ("never", "You won't see names on a vote about you."),
            ("shown", nil),
            (nil, nil),
            ("something_new", nil),
        ]
        for (value, sentence) in cases {
            var p = try vote()
            p.voterNames = value
            XCTAssertEqual(VoteRules.voterNamesNote(p), sentence, value ?? "absent")
        }
    }

    func testWithheldEntriesAreNeverDrawnAsRows() throws {
        let p = try proposal("""
        {"id":"rm","title":"Remove theo","status":"open","state":"voting","approve_count":1,"reject_count":1,"abstain_count":0,
         "removal":{"kind":"remove","interim_ban":false},
         "voters":[{"user_id":"","username":"","display_name":"","value":"approve","counted":true,"withheld":true},
                   {"user_id":"","username":"","display_name":"","value":"reject","counted":true,"withheld":true}]}
        """)
        XCTAssertTrue(VoteRules.listedVoters(p).isEmpty, "a server that says nothing of why still kept the names back")
        XCTAssertFalse(p.isDirectChange, "and the entries still say a vote was held")
        XCTAssertEqual(VoteRules.listedVoters(try vote()).count, 1)
    }
}
