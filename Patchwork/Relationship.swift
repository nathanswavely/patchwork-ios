// SPDX-License-Identifier: MPL-2.0

import Foundation

/// What a reader *is* to a patch, and what a patch will accept from them.
///
/// The web keeps this in one component (`PatchRelationship.svelte`) so the
/// profile, the cards and the dashboard cannot disagree about who you are.
/// Here it is a value with no view in it at all: the rules below are the
/// server's, read off the node payload and the membership index, and they are
/// checked in `RelationshipTests` without a window open. Nothing in this file
/// invents an act — every branch corresponds to a call the server accepts, and
/// the branches that correspond to none show no control.

/// The three roles an *active* row can hold. The server sends no role at all
/// on a pending one, which is why `Standing` carries the role rather than
/// `Membership` handing one out.
enum MembershipRole: String, Codable, Hashable, CaseIterable {
    case admin, member, follower

    /// The standing mark's word, as the web writes it.
    var mark: String {
        switch self {
        case .admin: return "Admin"
        case .member: return "Member"
        case .follower: return "Following"
        }
    }

    /// The mark's glyph: a heart for following, people for a member, a wrench
    /// for whoever holds the spanner.
    var symbol: String {
        switch self {
        case .admin: return "wrench.and.screwdriver"
        case .member: return "person.2"
        case .follower: return "heart.fill"
        }
    }

    /// The one way out, in the word the act is called by. Following is left by
    /// unfollowing; a membership is left by leaving. Both are `…/leave`.
    var exit: String { self == .follower ? "Unfollow" : "Leave" }
}

/// Where a reader stands with one patch: in it, or waiting to be let in.
/// Anything else is no standing at all, which is `nil`.
enum Standing: Equatable {
    case active(MembershipRole)
    case pending

    /// The patch's own answer about the reader, which `GET nodes/{slug}`
    /// carries when there is a session. It is the first frame's answer — the
    /// membership index is the one every surface reads — but it is the
    /// server's word either way, so a profile opened before the index came
    /// back is right rather than blank.
    static func from(node: Patch) -> Standing? {
        guard node.isMember == true || node.isAdmin == true else { return nil }
        if let role = node.membershipRole.flatMap(MembershipRole.init(rawValue:)) { return .active(role) }
        return .active(node.isAdmin == true ? .admin : .member)
    }
}

/// One row of `GET me/nodes`: a patch this reader holds something on, with
/// enough of the patch travelling alongside it that a dashboard can name the
/// patch without asking the quilt about it again.
struct Membership: Decodable, Identifiable, Hashable {
    let id: String
    let userId: String?
    let nodeId: String?
    /// The role the row holds. A pending row's role is what it would become,
    /// and is not read: `standing` gives a pending row none.
    let role: String?
    /// `active` or `pending`. Nothing else is served.
    let status: String?
    let visible: Bool?
    let joinedAt: String?
    let nodeName: String?
    let nodeSlug: String?
    let nodeDescription: String?
    let nodeVisibility: String?
    let membershipPolicy: String?
    let nodeStatus: String?
    /// How many of the reader's own contact items this patch can read (web
    /// ADR 083). Only ever about the reader's card, and only the My Patches
    /// page reads it: "Reachable by 2".
    let contactItemsShared: Int?
    /// An unanswered request to join (web v0.37.0). It sits beside the
    /// standing rather than in place of it: a follower who asks stays an
    /// active follower and carries the request here. Absent on an older
    /// quilt, where a request is a pending row and nothing else.
    var requested: Bool? = nil
    /// When they asked, set only while `requested`.
    var requestedAt: String? = nil
    /// The name the reader goes by there, the label its admins gave them,
    /// and whether they handed one back (`YouInPatch.swift`).
    var patchName: String? = nil
    var title: String? = nil
    var titleDeclined: Bool? = nil

    var slug: String { nodeSlug ?? "" }
    var name: String { (nodeName?.isEmpty == false) ? nodeName! : slug }

    /// Whether the reader has asked to join and not been answered, whatever
    /// standing the row has beside it. An older quilt says so only by a
    /// pending row, which is read the same way.
    var hasRequest: Bool { requested ?? (status == "pending") }

    /// The row read as a standing. A role that does not parse on an active row
    /// is read as plain membership: the server does not send one, and the
    /// alternative — dropping the row — would hide a membership the reader has.
    var standing: Standing? {
        switch status {
        case "active": return .active(MembershipRole(rawValue: role ?? "") ?? .member)
        case "pending": return .pending
        default: return nil
        }
    }
}

/// `GET me/nodes`, which answers `{"items":[…]}` — and a bare array is read
/// the same way rather than thrown out, because the quilt is the authority on
/// its own envelope and this client only needs the rows.
struct MembershipPage: Decodable {
    let items: [Membership]
    /// Where the next page starts, or empty on the last one. The index is
    /// served twenty rows at a time, oldest first, so the newest follow is
    /// the row a client that reads one page never sees.
    let nextCursor: String?
    init(from decoder: Decoder) throws {
        if let array = try? [Membership](from: decoder) { items = array; nextCursor = nil; return }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        items = try container.decodeIfPresent([Membership].self, forKey: .items) ?? []
        nextCursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
    }
    private enum CodingKeys: String, CodingKey { case items, nextCursor }

    /// The whole index, a page at a time. `limit` is the server's ceiling and
    /// `after` its cursor. The page cap is a guard against a cursor that
    /// never runs out, not a limit anyone is expected to meet.
    static let pageSize = 100
    static let pageCap = 50
    static func query(after cursor: String?) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "limit", value: String(pageSize))]
        if let cursor, !cursor.isEmpty { items.append(URLQueryItem(name: "after", value: cursor)) }
        return items
    }
    static func all(_ fetch: ([URLQueryItem]) async throws -> MembershipPage) async throws -> [Membership] {
        var rows: [Membership] = []
        var cursor: String?
        for _ in 0..<pageCap {
            let page = try await fetch(query(after: cursor))
            rows += page.items
            guard let next = page.nextCursor, !next.isEmpty, next != cursor else { break }
            cursor = next
        }
        return rows
    }
}

/// What `…/join`, `…/leave` and `…/withdraw` answer with.
struct MembershipAct: Decodable {
    let status: String?
    let membershipId: String?
}

/// The body of a join. `role: "follower"` is following; no role is joining,
/// with an optional message the patch's admins read. Both nil encodes as `{}`,
/// which is exactly what the server wants for a plain join.
struct JoinRequest: Encodable {
    var role: String?
    var message: String?
}

/// The one decision: given a patch and where the reader stands with it, which
/// control belongs on screen.
enum Relationship: Equatable {
    /// No control at all. A banned reader has nothing to press, and a patch
    /// that has moved is read-only — the moved notice already explains it.
    case none
    /// A standing to wear, and one exit out of it — and, for a follower, a
    /// request or an invitation that sits beside the follow rather than in
    /// place of it (web v0.37.0).
    case holding(MembershipRole, beside: Beside?)
    /// A request the patch has not answered yet, from somebody with no
    /// standing. They may still follow while they wait, where the patch is
    /// public: the server keeps the request.
    case requested(follow: Bool)
    /// An invitation this reader has not answered yet (web ADR 098). The
    /// requester's mirror image: a request waits on the patch's admins, an
    /// invitation waits on the reader, so its two answers sit in the open
    /// where Follow would be rather than behind a menu.
    case invited
    /// A stranger, and what this patch will take from one.
    case offering(Offer)

    /// What can sit beside a follow. Only a follower has either: a member or
    /// an admin has nothing left to ask for or be asked into.
    enum Beside: Equatable {
        case request, invitation
    }

    /// Follow and Join are independent offers: a public unclaimed listing can
    /// be followed and not joined, an invite-only public patch can be followed
    /// and not joined, and a claimed private patch can be joined and not
    /// followed.
    struct Offer: Equatable {
        var follow = false
        var join: Join?
        var isEmpty: Bool { !follow && join == nil }
    }

    /// The policy, read aloud on the button. `approval_required` asks; `open`
    /// admits.
    enum Join: Equatable {
        case now
        case request
        var title: String { self == .request ? "Request to join" : "Join" }
    }

    /// The web's rules, in the web's order. Every guard above the offers is a
    /// state the server would refuse an act in.
    ///
    /// `invited` is read from `users/me/invitations` rather than from the
    /// node or the membership index, because the server serves an invited
    /// row on neither: it is not membership anywhere (web ADR 098). It is
    /// hidden on a moved patch for the reason the offers are — accepting is
    /// a join, and the server declines those there. A member or an admin
    /// wears their standing whatever else is said; a follower wears it with
    /// the invitation, or else the request, beside it.
    ///
    /// `requested` is the index's `hasRequest`, which a pending row also
    /// answers, so a request with no standing is read from either.
    static func resolve(node: Patch, standing: Standing?, requested: Bool = false, invited: Bool = false) -> Relationship {
        if node.isBanned == true { return .none }
        if node.movedTo?.isEmpty == false { return .none }
        let follow = (node.visibility ?? "public") == "public"
        switch standing {
        case .active(.follower):
            return .holding(.follower, beside: invited ? .invitation : (requested ? .request : nil))
        case .active(let role): return .holding(role, beside: nil)
        case .pending: return .requested(follow: follow)
        case nil: break
        }
        if requested { return .requested(follow: follow) }
        if invited { return .invited }
        var offer = Offer()
        // Following is a public act on a public patch and nothing else. A
        // patch that states no visibility is one the tree served, and the
        // tree serves only public patches (its SQL says so and sends no
        // `visibility` key); the node endpoint always states it, so a private
        // patch reached directly still says "private" and is refused here.
        offer.follow = follow
        // Joining needs somebody to join: an unclaimed listing has no members
        // to be one of, and an invite-only patch does the asking itself.
        if !node.communityListing, node.membershipPolicy != "invite_only" {
            offer.join = node.membershipPolicy == "approval_required" ? .request : .now
        }
        return offer.isEmpty ? .none : .offering(offer)
    }

    /// What a join turned out to be, said in the web's words. It is read off
    /// the status the server answered with rather than off the policy the
    /// button was drawn from: the policy can change between the two.
    static func joinOutcome(status: String?) -> String {
        status == "pending" ? "Membership request sent" : "You are now a member"
    }

    /// What a follow turned out to be, in the web's words. The server answers
    /// a follow and a join with the same `active`, so the act has to say
    /// which of the two it was.
    static let followOutcome = "Following patch"

    /// The invitation's two answers, in the web's words: accepting is
    /// joining, so it says what a join says.
    static let acceptOutcome = "You are now a member"
    static let declineOutcome = "Invitation declined"
    /// The label the two answers sit beside (web `PatchRelationship.svelte`):
    /// who asked, where the invitation says, and otherwise the plain line.
    static let invitedLabel = "You've been invited to join"
    static func invitedLabel(by inviter: String?) -> String {
        let name = (inviter ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? invitedLabel : "\(name) invited you to join"
    }
    /// The request's own mark, and its one way back.
    static let requestedMark = "Membership requested"
    static let withdrawTitle = "Withdraw request"
}
