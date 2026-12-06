// SPDX-License-Identifier: MPL-2.0
import XCTest
@testable import Patchwork

/// Raising a proposal and withdrawing your own, as values: who is shown the
/// door, what the form becomes under each way a patch decides, the window it
/// starts on, what is checked before sending, and exactly what is sent.
final class ProposalPostingTests: XCTestCase {
    private func json(_ body: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(body), as: UTF8.self)
    }
    private let majority = GovernanceRules(decisionMethod: "majority", defaultVoteDurationHours: 336, proposalVenue: "patchwork")
    private let adminDecides = GovernanceRules(decisionMethod: "admin", defaultVoteDurationHours: 48, proposalVenue: "patchwork")
    private let elsewhere = GovernanceRules(decisionMethod: "majority", defaultVoteDurationHours: 168, proposalVenue: "elsewhere")

    // MARK: The door

    func testMembersAndAdminsMayProposeAndNobodyElse() {
        XCTAssertTrue(ProposalPosting.mayPropose(signedIn: true, standing: .active(.member)))
        XCTAssertTrue(ProposalPosting.mayPropose(signedIn: true, standing: .active(.admin)))
        XCTAssertFalse(ProposalPosting.mayPropose(signedIn: true, standing: .active(.follower)), "following carries no authorship")
        XCTAssertFalse(ProposalPosting.mayPropose(signedIn: true, standing: .pending), "a request nobody has answered")
        XCTAssertFalse(ProposalPosting.mayPropose(signedIn: true, standing: nil), "a quilt admin with no role here is refused too")
        XCTAssertFalse(ProposalPosting.mayPropose(signedIn: false, standing: .active(.member)), "signed out is nobody")
    }

    func testTheDoorNamesTheOutcomeAndWaitsForTheRules() {
        XCTAssertEqual(ProposalPosting.door(signedIn: true, standing: .active(.member), rules: majority), "New proposal")
        XCTAssertEqual(ProposalPosting.door(signedIn: true, standing: .active(.admin), rules: majority), "New proposal")
        XCTAssertEqual(ProposalPosting.door(signedIn: true, standing: .active(.member), rules: adminDecides), "New proposal")
        XCTAssertEqual(ProposalPosting.door(signedIn: true, standing: .active(.admin), rules: adminDecides), "New change",
                       "a direct change is never called a proposal")
        XCTAssertNil(ProposalPosting.door(signedIn: true, standing: .active(.member), rules: nil), "no rules, no form to open")
        XCTAssertNil(ProposalPosting.door(signedIn: true, standing: .active(.follower), rules: majority))
        XCTAssertNil(ProposalPosting.door(signedIn: false, standing: nil, rules: majority))
    }

    // MARK: Each way a patch decides

    func testAVotingPatchVotes() {
        let outcome = ProposalPosting.outcome(rules: majority, isPatchAdmin: false, putToVote: false)
        XCTAssertEqual(outcome, .vote)
        XCTAssertEqual(ProposalPosting.outcome(rules: majority, isPatchAdmin: true, putToVote: false), .vote, "admins vote here too")
        XCTAssertTrue(ProposalPosting.asksDuration(outcome))
        XCTAssertEqual(ProposalPosting.durationLabel(outcome), "Voting duration")
        XCTAssertEqual(ProposalPosting.submitLabel(outcome, busy: false), "Submit proposal")
        XCTAssertEqual(ProposalPosting.submitLabel(outcome, busy: true), "Creating…")
        XCTAssertFalse(ProposalPosting.adminChooses(majority, isPatchAdmin: true), "nobody chooses on a voting patch")
    }

    func testAnAdminOfAnAdminDecidesPatchAppliesOrAsks() {
        XCTAssertTrue(ProposalPosting.adminChooses(adminDecides, isPatchAdmin: true))
        let applied = ProposalPosting.outcome(rules: adminDecides, isPatchAdmin: true, putToVote: false)
        XCTAssertEqual(applied, .applied)
        XCTAssertFalse(ProposalPosting.asksDuration(applied), "a direct change has no window")
        XCTAssertEqual(ProposalPosting.submitLabel(applied, busy: false), "Apply change")
        XCTAssertEqual(ProposalPosting.submitLabel(applied, busy: true), "Applying…")
        XCTAssertNil(ProposalPosting.outcomeNote(applied))
        for words in [ProposalPosting.submitLabel(applied, busy: false), ProposalPosting.submitLabel(applied, busy: true),
                      ProposalPosting.choices(adminDecides)[0].label, "New change"] {
            XCTAssertFalse(words.localizedCaseInsensitiveContains("propos"), words)
            XCTAssertFalse(words.localizedCaseInsensitiveContains("vote"), words)
            XCTAssertFalse(words.localizedCaseInsensitiveContains("submit"), words)
        }

        let asked = ProposalPosting.outcome(rules: adminDecides, isPatchAdmin: true, putToVote: true)
        XCTAssertEqual(asked, .advisoryVote)
        XCTAssertTrue(ProposalPosting.asksDuration(asked))
        XCTAssertEqual(ProposalPosting.durationLabel(asked), "How long to ask")
        XCTAssertEqual(ProposalPosting.submitLabel(asked, busy: false), "Open advisory vote")
        XCTAssertEqual(ProposalPosting.choices(adminDecides).map(\.label), ["Apply it now", "Ask the members first"])
    }

    func testAMembersProposalOnAnAdminDecidesPatchGoesToTheMaintainer() {
        XCTAssertFalse(ProposalPosting.adminChooses(adminDecides, isPatchAdmin: false))
        let outcome = ProposalPosting.outcome(rules: adminDecides, isPatchAdmin: false, putToVote: true)
        XCTAssertEqual(outcome, .toMaintainer, "a member's put_to_vote means nothing")
        XCTAssertFalse(ProposalPosting.asksDuration(outcome))
        XCTAssertEqual(ProposalPosting.submitLabel(outcome, busy: false), "Send to the maintainer")
        XCTAssertEqual(ProposalPosting.outcomeNote(outcome),
                       "This patch’s maintainer decides proposals. Yours goes to them, and they may ask the members before deciding.")
    }

    func testAPatchThatDecidesElsewhereHasNoBallotAndNoClock() {
        let member = ProposalPosting.outcome(rules: elsewhere, isPatchAdmin: false, putToVote: false)
        XCTAssertEqual(member, .discussion)
        XCTAssertFalse(ProposalPosting.asksDuration(member))
        XCTAssertTrue(ProposalPosting.outcomeNote(member)?.contains("no vote and no clock") == true)
        XCTAssertEqual(ProposalPosting.outcome(rules: elsewhere, isPatchAdmin: true, putToVote: false), .discussion)

        // Both at once: the server applies an admin's change first, and the
        // venue takes everything else — a member's request included.
        var both = adminDecides
        both.proposalVenue = "elsewhere"
        XCTAssertEqual(ProposalPosting.outcome(rules: both, isPatchAdmin: true, putToVote: false), .applied)
        XCTAssertEqual(ProposalPosting.outcome(rules: both, isPatchAdmin: true, putToVote: true), .discussion)
        XCTAssertEqual(ProposalPosting.outcome(rules: both, isPatchAdmin: false, putToVote: false), .discussion)
        let ask = ProposalPosting.choices(both)[1]
        XCTAssertFalse(ask.label.localizedCaseInsensitiveContains("members"), "asking first is not a vote there")
        XCTAssertEqual(ask.label, "Open it for discussion first")
    }

    // MARK: The window

    func testTheWindowStartsOnThePatchsOwnDefault() {
        XCTAssertEqual(ProposalPosting.defaultDuration(majority), 336, "not the web's hard-coded 72")
        XCTAssertEqual(ProposalPosting.defaultDuration(nil), 72, "the server's fallback")
        XCTAssertEqual(ProposalPosting.defaultDuration(GovernanceRules(defaultVoteDurationHours: 0)), 72)
        XCTAssertEqual(ProposalPosting.durationChoices(majority).map(\.hours), [24, 48, 72, 168, 336])
        let fiveDays = GovernanceRules(defaultVoteDurationHours: 120)
        XCTAssertEqual(ProposalPosting.durationChoices(fiveDays).map(\.hours), [24, 48, 72, 120, 168, 336],
                       "a default that is not one of the five joins them")
        XCTAssertEqual(ProposalPosting.durationChoices(fiveDays).first { $0.hours == 120 }?.label, "5 days")
        XCTAssertEqual(ProposalPosting.durationName(504), "3 weeks")
        XCTAssertEqual(ProposalPosting.durationName(36), "36 hours")
        XCTAssertEqual(ProposalPosting.durationName(72), "72 hours (3 days)")
        XCTAssertEqual(ProposalPosting.durationHint(majority), "This patch’s rules give a vote 2 weeks unless you choose otherwise.")
        XCTAssertTrue(ProposalPosting.durationHint(nil).hasPrefix("Tip: 72 hours"))
    }

    // MARK: Checked, then sent

    func testOnlyTheTitleIsCheckedAndInTheServersWords() {
        XCTAssertEqual(ProposalPosting.problem(ProposalDraft()), "title is required")
        XCTAssertEqual(ProposalPosting.problem(ProposalDraft(title: "  \n ")), "title is required", "a title of spaces is no title")
        XCTAssertEqual(EventPosting.sentenceCased("title is required"), "Title is required", "the web's own sentence")
        let long = ProposalDraft(title: String(repeating: "🧵", count: 500), body: String(repeating: "x", count: 100_000))
        XCTAssertNil(ProposalPosting.problem(long), "the server sets no length limit, so neither does this")
    }

    func testAVoteSendsItsWindowAndNoFlag() throws {
        let draft = ProposalDraft(title: "  Open on Tuesdays ", body: "\nBecause.\n", kind: .action, durationHours: 168, putToVote: true)
        let body = ProposalBody(draft, rules: majority, isPatchAdmin: true, ai: .off)
        XCTAssertEqual(try json(body), #"{"body":"Because.","duration_hours":168,"proposal_type":"action","title":"Open on Tuesdays"}"#)
    }

    func testADirectChangeSendsNoWindow() throws {
        let draft = ProposalDraft(title: "New projector", kind: .other, durationHours: 48)
        let body = ProposalBody(draft, rules: adminDecides, isPatchAdmin: true, ai: .off)
        XCTAssertEqual(try json(body), #"{"body":"","proposal_type":"other","put_to_vote":false,"title":"New projector"}"#)
    }

    func testAnAdvisoryVoteSendsBoth() throws {
        let draft = ProposalDraft(title: "New projector", durationHours: 24, putToVote: true)
        let body = ProposalBody(draft, rules: adminDecides, isPatchAdmin: true, ai: .off)
        XCTAssertEqual(body.durationHours, 24)
        XCTAssertEqual(body.putToVote, true)
    }

    func testARequestToTheMaintainerAndADiscussionSendNeither() {
        let draft = ProposalDraft(title: "Later starts", durationHours: 72, putToVote: true)
        let request = ProposalBody(draft, rules: adminDecides, isPatchAdmin: false, ai: .off)
        XCTAssertNil(request.durationHours)
        XCTAssertNil(request.putToVote, "only an admin who chooses sends the flag")
        let discussion = ProposalBody(draft, rules: elsewhere, isPatchAdmin: false, ai: .off)
        XCTAssertNil(discussion.durationHours, "no clock where nothing is put to a vote")
        XCTAssertNil(discussion.putToVote)
    }

    // MARK: A removal (web v0.37.0)

    func testARemovalIsAMembershipProposalNamingItsPersonAndHowItEnds() throws {
        var draft = ProposalDraft(title: "Ban Hana Sato", kind: .removal, durationHours: 336)
        XCTAssertEqual(ProposalPosting.problem(draft), "Choose who this removal is about")
        draft.removalTargetID = "u-hana"
        XCTAssertNil(ProposalPosting.problem(draft))
        XCTAssertEqual(try json(ProposalBody(draft, rules: majority, isPatchAdmin: false, ai: .off)),
                       #"{"body":"","duration_hours":336,"proposal_type":"membership","removal":"remove","target_user_id":"u-hana","title":"Ban Hana Sato"}"#,
                       "a removal sends no days and no interim flag it was not given")
        draft.removalKind = .ban
        draft.banDays = " 30 "
        XCTAssertEqual(try json(ProposalBody(draft, rules: majority, isPatchAdmin: false, ai: .off)),
                       #"{"ban_days":30,"body":"","duration_hours":336,"proposal_type":"membership","removal":"ban","target_user_id":"u-hana","title":"Ban Hana Sato"}"#)
        draft.banDays = ""
        XCTAssertNil(ProposalPosting.problem(draft), "empty is a ban with no end")
        XCTAssertNil(ProposalBody(draft, rules: majority, isPatchAdmin: false, ai: .off).banDays)
        draft.banDays = "0"
        XCTAssertNil(ProposalBody(draft, rules: majority, isPatchAdmin: false, ai: .off).banDays, "nought is no end, as the web sends it")
        draft.banDays = "two weeks"
        XCTAssertEqual(ProposalPosting.problem(draft), "Enter the number of days, or leave it empty for a ban with no end")
        draft.banDays = "-3"
        XCTAssertEqual(ProposalPosting.problem(draft), "Enter the number of days, or leave it empty for a ban with no end")
        draft.banDays = "14"
        draft.removalKind = .remove
        XCTAssertNil(ProposalBody(draft, rules: majority, isPatchAdmin: false, ai: .off).banDays, "days belong to a ban")
    }

    func testOnlyAnAdminBansAtOnceAndThatVoteSendsNoWindow() throws {
        var draft = ProposalDraft(title: "Ban Hana Sato", kind: .removal, durationHours: 336)
        draft.removalTargetID = "u-hana"
        draft.removalKind = .ban
        draft.interimBan = true
        XCTAssertEqual(try json(ProposalBody(draft, rules: majority, isPatchAdmin: true, ai: .off)),
                       #"{"body":"","interim_ban":true,"proposal_type":"membership","removal":"ban","target_user_id":"u-hana","title":"Ban Hana Sato"}"#,
                       "the server fixes the window of a vote behind an interim ban")
        let member = ProposalBody(draft, rules: majority, isPatchAdmin: false, ai: .off)
        XCTAssertNil(member.interimBan, "only an admin can ban somebody while the vote runs")
        XCTAssertEqual(member.durationHours, 336)
    }

    func testRemovalFieldsAreNotSentWithAnyOtherProposal() throws {
        var draft = ProposalDraft(title: "Open on Tuesdays", kind: .removal, durationHours: 168)
        draft.removalTargetID = "u-hana"
        draft.removalKind = .ban
        draft.banDays = "30"
        draft.interimBan = true
        draft.kind = .action
        XCTAssertEqual(try json(ProposalBody(draft, rules: majority, isPatchAdmin: true, ai: .off)),
                       #"{"body":"","duration_hours":168,"proposal_type":"action","title":"Open on Tuesdays"}"#,
                       "a removal left behind by a change of type is not sent")
    }

    func testARemovalIsReadFromTheListsWordAndTheDetailsObject() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let row = try decoder.decode(Proposal.self, from: Data(#"{"id":"p1","title":"Ban Hana","removal":"ban"}"#.utf8))
        XCTAssertEqual(row.removal, ProposalRemoval(kind: "ban"))
        XCTAssertEqual(row.removal?.label, "Ban")
        let removed = try decoder.decode(Proposal.self, from: Data(#"{"id":"p1","title":"Remove Hana","removal":"remove"}"#.utf8))
        XCTAssertEqual(removed.removal?.label, "Removal")
        let detail = try decoder.decode(Proposal.self, from: Data(#"{"id":"p1","title":"Ban Hana","removal":{"kind":"ban","interim_ban":true,"ban_days":1}}"#.utf8))
        XCTAssertEqual(detail.removal, ProposalRemoval(kind: "ban", banDays: 1, interimBan: true))
        XCTAssertEqual(detail.removal?.sentence("Hana Sato"),
                       "If this passes, Hana Sato is banned from this patch for 1 day, and can’t join, follow or ask to join until the ban ends. They don’t vote on it. An admin banned them while the vote runs. If it doesn’t pass, they are back as they were.")
        let plain = try decoder.decode(Proposal.self, from: Data(#"{"id":"p1","title":"Remove Hana","removal":{"kind":"remove","interim_ban":false}}"#.utf8))
        XCTAssertEqual(plain.removal?.sentence("Hana Sato"),
                       "If this passes, Hana Sato is removed from this patch, and can come back the way anyone joins it. They don’t vote on it.")
        XCTAssertNil(try decoder.decode(Proposal.self, from: Data(#"{"id":"p1","title":"T","removal":null}"#.utf8)).removal)
        XCTAssertNil(try decoder.decode(Proposal.self, from: Data(#"{"id":"p1","title":"T"}"#.utf8)).removal)
    }

    func testARemovalIsAboutSomebodyElseInTheRoomAndOpensWithTheirName() {
        let rows = [
            PatchMember(id: "1", userId: "me", username: "me", displayName: "Me", avatarUrl: nil, role: "admin"),
            PatchMember(id: "2", userId: "u-ines", username: "ines", displayName: "Ines Duarte", avatarUrl: nil, role: "admin"),
            PatchMember(id: "3", userId: "u-hana", username: "hana", displayName: "Hana Sato", avatarUrl: nil, role: "member"),
            PatchMember(id: "4", userId: "u-dot", username: "dot", displayName: "Dot Reyes", avatarUrl: nil, role: "follower"),
        ]
        let people = ProposalPosting.removable(rows, me: "me")
        XCTAssertEqual(people.map(\.id), ["u-ines", "u-hana"], "leaving is how you remove yourself; a follower is banned directly")
        XCTAssertEqual(people.map(\.name), ["Ines Duarte (admin)", "Hana Sato"])
        XCTAssertEqual(ProposalPosting.removalTitle(.ban, name: "Hana Sato"), "Ban Hana Sato")
        XCTAssertEqual(ProposalPosting.removalTitle(.remove, name: "Hana Sato"), "Remove Hana Sato")
        XCTAssertTrue(ProposalPosting.removalHint(.ban).hasSuffix(" They can read this proposal but don’t vote on it."))
        XCTAssertEqual(ProposalPosting.Kind.removal.proposalType, "membership")
        XCTAssertEqual(ProposalPosting.Kind.removal.label, "Removal")
    }

    func testTheAnswerIsReadAsAProposal() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let made = try decoder.decode(Proposal.self, from: Data("""
        {"id":"p9","node_id":"n1","author_id":"u1","title":"New projector","body":"","status":"approved",
         "proposal_type":"other","duration_hours":48,"voting_ends_at":null,"created_at":"2026-10-13T10:00:00Z",
         "updated_at":"2026-10-13T10:00:00Z","target_doc":"","proposed_branch":"","proposed_body":"",
         "proposed_title":"","git_sha":"","state":"in_effect"}
        """.utf8))
        XCTAssertEqual(made.id, "p9")
        XCTAssertNil(made.votingEndsAt)
        XCTAssertEqual(made.state, "in_effect")
    }

    // MARK: Who the web offers a nomination

    func testTheNominationNoteOnlyWhereTheWebWouldOfferIt() {
        let meritocratic = GovernanceRules(leadershipModel: "meritocratic", leadershipVenue: "patchwork")
        XCTAssertTrue(ProposalPosting.webOffersNomination(rules: meritocratic, seats: [], isPatchAdmin: true))
        XCTAssertFalse(ProposalPosting.webOffersNomination(rules: meritocratic, seats: [], isPatchAdmin: false))
        let elected = GovernanceRules(leadershipModel: "elected", leadershipVenue: "patchwork")
        let vacant = GovernanceSeat(id: "s1", username: nil, displayName: nil, termEndsAt: nil, vacant: true, fill: nil,
                                    contestOpens: nil, contestDue: nil, contestId: nil, holderWithheld: nil)
        let held = GovernanceSeat(id: "s2", username: "rowan", displayName: nil, termEndsAt: nil, vacant: false, fill: nil,
                                  contestOpens: nil, contestDue: nil, contestId: nil, holderWithheld: nil)
        XCTAssertTrue(ProposalPosting.webOffersNomination(rules: elected, seats: [held, vacant], isPatchAdmin: true))
        XCTAssertFalse(ProposalPosting.webOffersNomination(rules: elected, seats: [held], isPatchAdmin: true), "no vacancy")
        let away = GovernanceRules(leadershipModel: "meritocratic", leadershipVenue: "elsewhere")
        XCTAssertFalse(ProposalPosting.webOffersNomination(rules: away, seats: [], isPatchAdmin: true))
        XCTAssertFalse(ProposalPosting.webOffersNomination(rules: GovernanceRules(leadershipModel: "maintainer"), seats: [], isPatchAdmin: true))
    }

    // MARK: Withdrawing

    func testOnlyTheAuthorWithdrawsAnOpenProposal() {
        var mine = Proposal(id: "p1", title: "T", status: "open", state: "voting")
        mine.authorId = "me"
        XCTAssertTrue(ProposalPosting.mayWithdraw(mine, me: "me"))
        XCTAssertFalse(ProposalPosting.mayWithdraw(mine, me: "someone-else"), "the web offers it to the author only")
        XCTAssertFalse(ProposalPosting.mayWithdraw(mine, me: nil))
        for state in ["awaiting_admin", "elsewhere"] {
            var waiting = mine
            waiting.state = state
            XCTAssertTrue(ProposalPosting.mayWithdraw(waiting, me: "me"), state)
        }
        var applied = mine
        applied.status = "approved"; applied.state = "in_effect"
        XCTAssertFalse(ProposalPosting.mayWithdraw(applied, me: "me"), "only an open one")
        var gone = mine
        gone.status = "withdrawn"; gone.state = "withdrawn"
        XCTAssertFalse(ProposalPosting.mayWithdraw(gone, me: "me"))
        var election = mine
        election.seatsContested = 2
        XCTAssertFalse(ProposalPosting.mayWithdraw(election, me: "me"), "the calendar opens an election, and nobody withdraws one")
        var legacy = Proposal(id: "p2", title: "T", status: "open")
        legacy.authorId = "me"
        XCTAssertTrue(ProposalPosting.mayWithdraw(legacy, me: "me"), "an open row with no state is voting")
    }

    func testTheWithdrawalPath() {
        XCTAssertEqual(ProposalPosting.withdrawLabel, "Withdraw this proposal")
        XCTAssertEqual(ProposalPosting.withdrawQuestion, "Are you sure?")
    }
}
