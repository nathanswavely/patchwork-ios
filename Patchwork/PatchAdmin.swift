// SPDX-License-Identifier: MPL-2.0

import Foundation

// What a patch's admin answers from a phone: the requests to join, the
// events somebody suggested, the invitations, and removing somebody and
// taking them back. Reference: the web's `PatchSettingsMembers.svelte` and
// `PatchEvents.svelte` ("Suggested events"), the server's `ListMembers`,
// `UpdateMember`, `InviteMember`, `RescindInvitation`,
// `ListNodeEventSubmissions` and `ReviewEventSubmission`, and web ADRs 026,
// 040, 081, 093 and 098.
//
// None of it is step-up gated. Role changes are in `PatchSettings.swift`:
// the server refuses most promotions with a sentence about how the patch
// makes its admins, so a promotion is offered only where the patch's rules
// say it would be honoured.

// MARK: - The shapes

/// One outstanding invitation, as the members listing carries it to the
/// patch's own admins (`invitedPeople`).
struct InvitedPerson: Decodable, Identifiable, Hashable {
    let id: String
    let userId: String
    let username: String?
    let displayName: String?
    let avatarUrl: String?
    let invitedAt: String?
    /// Whether they already follow the patch (web v0.37.0): the invitation
    /// sits beside the follow. Nothing is drawn from it, as on the web.
    var following: Bool? = nil
    var name: String {
        let display = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !display.isEmpty { return display }
        let handle = (username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return handle.isEmpty ? "Someone" : handle
    }
    var initial: String { String(name.first ?? "?").uppercased() }
    var avatar: URL? { (avatarUrl?.isEmpty == false) ? URL(string: avatarUrl!) : nil }
}

/// A suggestion waiting on the patch's admins: the event as it was
/// suggested, and who suggested it.
///
/// The server's list reads fewer columns than an event has: `timezone`, the
/// image pair and the event's page arrive as empty strings, whatever the
/// event holds. So the time is read in the patch's own zone here, and the
/// event is handed to its page carrying that zone (`PatchworkEvent.inZone`).
struct EventSubmission: Decodable, Identifiable, Hashable {
    let event: PatchworkEvent
    let submitterUsername: String?
    let submitterDisplayName: String?
    var id: String { event.id }
    /// The web's "Suggested by {display_name || username || 'unknown'}".
    var submitter: String {
        for candidate in [submitterDisplayName, submitterUsername] {
            let text = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { return text }
        }
        return "unknown"
    }
    private enum CodingKeys: String, CodingKey { case submitterUsername, submitterDisplayName }
    init(from decoder: Decoder) throws {
        event = try PatchworkEvent(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        submitterUsername = try container.decodeIfPresent(String.self, forKey: .submitterUsername)
        submitterDisplayName = try container.decodeIfPresent(String.self, forKey: .submitterDisplayName)
    }
    init(event: PatchworkEvent, submitterUsername: String?, submitterDisplayName: String?) {
        self.event = event
        self.submitterUsername = submitterUsername
        self.submitterDisplayName = submitterDisplayName
    }
}

struct SubmissionPage: Decodable {
    let items: [EventSubmission]?
}

/// What a write answers. Only the status is ever read, and nothing waits on
/// it: the screens draw the act as done the moment it is asked for.
struct AdminAnswer: Decodable {
    let status: String?
}

extension PatchworkEvent {
    /// The same event, keeping time in the zone given — for a suggestion,
    /// whose list row arrives with its zone blank, so the page it opens says
    /// the hour the patch means before its own read comes back.
    func inZone(_ zone: TimeZone) -> PatchworkEvent {
        guard (timezone ?? "").isEmpty else { return self }
        var copy = PatchworkEvent(
            id: id, title: title, description: description, location: location, startsAt: startsAt,
            endsAt: endsAt, timezone: zone.identifier, nodeName: nodeName, nodeSlug: nodeSlug, eventUrl: eventUrl,
            nodeId: nodeId, nodeStatus: nodeStatus, visibility: visibility, recurrence: recurrence,
            imageUrl: imageUrl, imageAlt: imageAlt, latitude: latitude, longitude: longitude, status: status,
            sourceId: sourceId, links: links, mentions: mentions, createdBy: createdBy, viewerTrusted: viewerTrusted,
            aiUse: aiUse, imageAi: imageAi)
        copy.cancelledAt = cancelledAt
        copy.admission = admission
        copy.coHosts = coHosts
        return copy
    }
}

// MARK: - The rules

enum PatchAdmin {
    /// Whether the reader runs this patch, read off the membership index.
    ///
    /// Never off `is_admin` alone, and never the quilt's admin: the members
    /// listing quietly answers anybody else's `status=pending` with the
    /// active list rather than a refusal, and the invitation routes answer an
    /// instance admin with no role here 404 (web ADR 081's room rule). So the
    /// door is drawn only where every act behind it will be honoured.
    static func runs(_ standing: Standing?) -> Bool { standing == .active(.admin) }

    /// Who reviews a suggestion: the patch's admins, or the quilt's admin
    /// (the web's `canReview`, and the server's `ReviewEventSubmission`).
    static func reviews(standing: Standing?, isInstanceAdmin: Bool) -> Bool {
        isInstanceAdmin || runs(standing)
    }

    /// Whether Remove (or Propose removal) is offered on a member's row.
    /// Never on the reader themselves — the server refuses it ("you can't
    /// remove yourself; leave the patch instead") — and never on a row that
    /// is not an active member or admin: a follower can follow again at
    /// once, so a follower can only be banned.
    static func mayRemove(_ member: PatchMember, me: String?) -> Bool {
        guard let userId = member.userId, !userId.isEmpty, userId != me else { return false }
        guard member.status == nil || member.status == "active" else { return false }
        return member.role == "member" || member.role == "admin"
    }

    /// Whether Ban is offered: as Remove, and on a follower too.
    static func mayBan(_ member: PatchMember, me: String?) -> Bool {
        guard let userId = member.userId, !userId.isEmpty, userId != me else { return false }
        guard member.status == nil || member.status == "active" else { return false }
        return member.role == "member" || member.role == "admin" || member.role == "follower"
    }

    /// Whether this patch removes its members and admins by vote (web
    /// v0.37.0, the server's `removalByVote`): the members vote on its
    /// proposals, here. An admin-decides patch and one that decides at its
    /// meetings leave removal to an admin. Rules not read are no answer, and
    /// the caller offers no removal act at all.
    static func removalByVote(_ rules: GovernanceRules?) -> Bool {
        guard let rules else { return false }
        return !ProposalPosting.adminDecides(rules) && !ProposalPosting.decidesElsewhere(rules)
    }

    /// The line under the member list that says how removal works here: on
    /// a voting patch, that it is a vote; on an open patch an admin rules,
    /// that removing alone does not keep anybody out.
    static func removalNote(rules: GovernanceRules?, membershipPolicy: String?) -> String? {
        guard let rules else { return nil }
        if removalByVote(rules) {
            return "This patch decides removals by vote. Proposing one lets an admin ban the person at once while the members vote."
        }
        if membershipPolicy == "open" {
            return "This patch is open, so someone removed can rejoin right away. Ban them to keep them out."
        }
        return nil
    }

    /// The furthest a ban can be set, in days (the server's cap).
    static let maxBanDays = 3650

    /// The end of a ban as the web sends it: the start of the chosen day,
    /// where the reader is, as an instant.
    static func banUntil(_ day: Date, calendar: Calendar = .current) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: calendar.startOfDay(for: day))
    }

    /// What a banned row says under the name: that the ban runs while a
    /// removal is voted on, or when it ends, or only that it is a ban.
    enum BanNote: Equatable {
        case whileVoting(proposalId: String)
        case until(String)
        case open
        var text: String {
            switch self {
            case .whileVoting: return "while the members vote"
            case .until(let day): return "until \(day)"
            case .open: return "Banned"
            }
        }
    }
    static func banNote(_ member: PatchMember) -> BanNote {
        if let id = member.interimProposalId, !id.isEmpty { return .whileVoting(proposalId: id) }
        if let day = ProfileDate.day(member.bannedUntil) { return .until(day) }
        return .open
    }

    // MARK: Queries

    /// A page of the queue, oldest request first, as the server orders it.
    static func membersQuery(status: String, after: String? = nil, limit: Int = 20) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "status", value: status), URLQueryItem(name: "limit", value: String(limit))]
        if let after, !after.isEmpty { items.append(URLQueryItem(name: "after", value: after)) }
        return items
    }

    // MARK: The four acts on a membership

    /// One `PATCH nodes/{slug}/members/{userId}` and everything said about
    /// it. Rejecting and lifting a ban send the same body; the server tells
    /// them apart by the row's state. Remove and Ban are two acts since web
    /// v0.37.0: removing lets somebody back the way anyone joins, banning
    /// keeps them out until the ban ends.
    enum MemberAct: Equatable {
        case approve, reject, remove
        case ban(until: Date?)
        case liftBan
        var status: String {
            switch self {
            case .approve: return "active"
            case .reject, .liftBan: return "left"
            case .remove: return "removed"
            case .ban: return "banned"
            }
        }
        var body: StatusBody {
            if case .ban(let until?) = self { return StatusBody(status: status, bannedUntil: PatchAdmin.banUntil(until)) }
            return StatusBody(status: status)
        }
        /// The button, and the confirmation's button (the web's
        /// `ConfirmAction` labels).
        var title: String {
            switch self {
            case .approve: return "Approve"
            case .reject: return "Reject"
            case .remove: return "Remove"
            case .ban: return "Ban"
            case .liftBan: return "Lift ban"
            }
        }
        var destructive: Bool {
            switch self {
            case .reject, .remove, .ban: return true
            case .approve, .liftBan: return false
            }
        }
        /// The web's toasts.
        var done: String {
            switch self {
            case .approve: return "Member approved"
            case .reject: return "Request rejected"
            case .remove: return "Removed"
            case .ban: return "Banned"
            case .liftBan: return "Ban lifted"
            }
        }
        var failed: String {
            switch self {
            case .approve: return "Failed to approve member"
            case .reject: return "Failed to reject member"
            case .remove: return "Failed to remove"
            case .ban: return "Failed to ban"
            case .liftBan: return "Failed to lift the ban"
            }
        }
        /// The line for this person: a follower's request rejected leaves
        /// them following, and a ban an admin placed while a removal is
        /// voted on lifts back to where they were.
        func consequence(for member: PatchMember) -> String {
            switch self {
            case .reject where member.role == "follower":
                return "\(consequence(member.name)) \(PatchAdmin.followsRejected)"
            case .liftBan where !(member.interimProposalId ?? "").isEmpty:
                return "\(member.name) is back as they were. The vote keeps running."
            default:
                return consequence(member.name)
            }
        }
        /// The line under the web's "Are you sure?": what the act does that
        /// the button cannot say — who is told, and what they can do next.
        /// The web says only "Are you sure?"; these are the app's, from the
        /// server's notifications.
        func consequence(_ name: String) -> String {
            switch self {
            case .approve:
                return "\(name) becomes a member and is told their request was approved."
            case .reject:
                return "\(name) isn’t told, and can ask to join again later."
            case .remove:
                return "\(name) is told they were removed, and can rejoin the way anyone joins this patch."
            case .ban:
                return "\(name) is told they were banned, and can’t join, follow or ask to join while the ban lasts."
            case .liftBan:
                return "\(name) is told, and can come back the way anyone joins this patch. Lifting the ban doesn’t make them a member."
            }
        }
    }

    /// `banned_until` goes only with a ban that ends.
    struct StatusBody: Encodable, Equatable {
        let status: String
        var bannedUntil: String? = nil
    }

    // MARK: Reviewing a suggestion

    /// `PATCH events/{id}/review`. The note goes only with a decline, and
    /// only where somebody wrote one, trimmed — the web's rule.
    struct ReviewBody: Encodable, Equatable {
        let action: String
        let note: String?
    }
    static func reviewBody(approve: Bool, note: String = "") -> ReviewBody {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReviewBody(action: approve ? "approve" : "reject", note: approve || text.isEmpty ? nil : text)
    }

    // MARK: Inviting

    struct InviteBody: Encodable, Equatable { let username: String }
    /// The name as typed, trimmed; nothing to send while it is empty. The
    /// server strips a leading `@` itself, so a pasted handle is kept as it
    /// came.
    static func inviteBody(_ text: String) -> InviteBody? {
        let username = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, username != "@" else { return nil }
        return InviteBody(username: username)
    }

    // MARK: Words

    /// The Dashboard's asks, in the web's words for the requests.
    static func requestsLabel(_ count: Int) -> String {
        count == 1 ? "1 pending member request" : "\(count) pending member requests"
    }
    static func suggestionsLabel(_ count: Int) -> String {
        count == 1 ? "1 suggested event" : "\(count) suggested events"
    }
    static func queueCount(_ count: Int) -> String {
        count == 1 ? "1 request waiting" : "\(count) requests waiting"
    }
    /// "Asked 2d ago": the request's own moment (`joined_at` on a pending
    /// row is when it was made).
    static func asked(_ joinedAt: String?, now: Date = Date()) -> String? {
        let ago = NotificationTime.ago(joinedAt, now: now)
        return ago.isEmpty ? nil : "Asked \(ago)"
    }
    static func invitedLine(_ invitedAt: String?, now: Date = Date()) -> String? {
        let ago = NotificationTime.ago(invitedAt, now: now)
        return ago.isEmpty ? nil : "Invited \(ago)"
    }
    /// The intro note, in curly quotes as the web sets it.
    static func quoted(_ message: String?) -> String? {
        let text = (message ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : "“\(text)”"
    }

    /// "Sat, Oct 18 · 7:00 PM · Library basement": the web's suggested-event
    /// line (`formatEventDate` · `formatEventTime` · location), the year
    /// added only when it is not this one, read in the zone given.
    static func submissionLine(_ event: PatchworkEvent, zone: TimeZone, now: Date = Date()) -> String {
        var parts: [String] = []
        if let date = event.date {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US")
            day.timeZone = zone
            day.setLocalizedDateFormatFromTemplate(sameYear ? "EEE MMM d" : "EEE MMM d y")
            let time = DateFormatter()
            time.locale = Locale(identifier: "en_US")
            time.timeZone = zone
            time.setLocalizedDateFormatFromTemplate("h:mm a")
            // The system sets a narrow no-break space before "PM"; a plain
            // one reads the same and matches what is typed and searched.
            parts = [day.string(from: date), time.string(from: date)].map { $0.replacingOccurrences(of: "\u{202F}", with: " ") }
        }
        if let location = event.location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty {
            parts.append(location)
        }
        return parts.joined(separator: " · ")
    }

    static let approvedTier = "Approving publishes a suggestion to everyone. To keep it to followers or members, edit the event once it’s approved."
    static let declineConsequence = "Declining deletes the suggestion from this quilt. Whoever suggested it is told it was declined, with your note if you write one."
    static let inviteHelp = "They’re notified and join only if they accept."
    /// The web's tooltip on a request from a follower, said to VoiceOver.
    static let followsHint = "Already follows this patch. Rejecting the request leaves them following."
    static let followsRejected = "Rejecting the request leaves them following."

    // MARK: Where a request notification goes

    /// `membership.request` links to `/patches/{slug}/members?status=pending`.
    /// The queue is an admin's; anybody else the link reaches (an admin who
    /// has since stepped down) is shown the roster, as before.
    static func requestsRoute(slug: String, standing: Standing?) -> NotificationRoute {
        runs(standing) ? .joinRequests(slug) : .members(slug)
    }
}

// MARK: - The calls

extension PatchworkAPI {
    /// A page of the members listing under one status — `pending` or
    /// `banned`, which the server honours only for the patch's admins.
    func members(slug: String, status: String, after: String? = nil, limit: Int = 20) async throws -> MemberPage {
        try await get("nodes/\(slug)/members", query: PatchAdmin.membersQuery(status: status, after: after, limit: limit))
    }
    /// How long a queue is: the listing's own count under that status, read
    /// from a page of one (the web Dashboard's way).
    func memberTotal(slug: String, status: String) async throws -> Int {
        try await members(slug: slug, status: status, limit: 1).memberCount ?? 0
    }
    /// How many are banned. The banned listing holds every role, and counts
    /// followers apart from members, so the two are added.
    func bannedTotal(slug: String) async throws -> Int {
        let page = try await members(slug: slug, status: "banned", limit: 1)
        return (page.memberCount ?? 0) + (page.followerCount ?? 0)
    }
    /// A page of a patch's followers, for its admins (`role=follower`).
    func followers(slug: String, after: String? = nil, limit: Int = 50) async throws -> MemberPage {
        var query = [URLQueryItem(name: "role", value: "follower"), URLQueryItem(name: "limit", value: String(limit))]
        if let after, !after.isEmpty { query.append(URLQueryItem(name: "after", value: after)) }
        return try await get("nodes/\(slug)/members", query: query)
    }
    func setMember(slug: String, userId: String, _ act: PatchAdmin.MemberAct) async throws {
        let _: AdminAnswer = try await patch("nodes/\(slug)/members/\(userId)", body: act.body)
    }
    /// Unpaged, newest first.
    func eventSubmissions(slug: String) async throws -> [EventSubmission] {
        let page: SubmissionPage = try await get("nodes/\(slug)/event-submissions")
        return page.items ?? []
    }
    func review(eventID: String, approve: Bool, note: String = "") async throws {
        let _: AdminAnswer = try await patch("events/\(eventID)/review", body: PatchAdmin.reviewBody(approve: approve, note: note))
    }
    func invite(slug: String, body: PatchAdmin.InviteBody) async throws {
        let _: AdminAnswer = try await post("nodes/\(slug)/invitations", body: body)
    }
    func rescindInvitation(slug: String, userId: String) async throws {
        try await deleteVoid("nodes/\(slug)/invitations/\(userId)")
    }
}
