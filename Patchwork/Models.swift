// SPDX-License-Identifier: MPL-2.0

import Foundation

struct Quilt: Codable, Identifiable, Hashable {
    var url: URL
    var name: String
    var id: String { url.absoluteString }
    static var directory: [Quilt] {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") {
            return [Quilt(url: URL(string: "https://quilt.example.org")!, name: "Sample quilt")]
        }
        #endif
        return [Quilt(url: URL(string: "https://lancasterpatchwork.org")!, name: "Lancaster Patchwork")]
    }
    /// The quilt a first launch opens a window onto, before anybody has
    /// chosen one: the directory's head.
    static var featured: Quilt { directory[0] }
}

struct Instance: Decodable {
    let name: String
    let description: String
    let geography: Geography
    let neighborQuilts: [Neighbor]?
    let modules: [String: Bool]?
    let stats: Stats?
    let version: String?
    /// Whether this quilt takes patch suggestions at all. It gates the one
    /// exit this browsing client offers to the website's submission form; it
    /// never stands in for a native form, which needs sign-in.
    let submissionsEnabled: Bool?
    /// The quilt's zone, and the point its map starts from — which is where
    /// the patch form's map opens when the address suggests nowhere.
    struct Geography: Decodable {
        let timezone: String?
        var latitude: Double? = nil
        var longitude: Double? = nil
    }
    /// Whether this quilt can send email. An account invite link asks for an
    /// address only where it can (web ADR 071).
    var emailEnabled: Bool? = nil
    /// Whether this quilt's forms ask if AI made a post (web ADR 2026-10-20):
    /// `off`, `optional` or `required`. Absent is a quilt from before the
    /// question, which asks nothing.
    var aiDisclosure: String? = nil
    struct Neighbor: Decodable { let name: String; let url: String }
    struct Stats: Decodable { let nodeCount: Int?; let eventCount: Int?; let memberCount: Int? }
}

/// The Label (docs/adr/023): the quilt's public statement of how it is run
/// and paid for, readable signed out because its most important reader has no
/// account yet. Every field is optional — an unpublished Label answers with
/// `published: false` and little else.
struct QuiltLabel: Decodable {
    let published: Bool?
    let stewards: [Steward]?
    let prose: String?
    let costItems: [CostItem]?
    let currency: String?
    let totalMonthlyMinor: Int?
    /// The figures have not been reviewed since `statedOn`.
    let stale: Bool?
    let statedOn: String?
    let version: String?
    let federation: Bool?
    let multiQuilt: Bool?
    let supportUrl: String?
    let feedbackUrl: String?
    let seamrippedFromName: String?
    let seamrippedFromUrl: String?
    struct Steward: Decodable, Hashable, Identifiable {
        let username: String
        let displayName: String?
        let avatarUrl: String?
        let blurb: String?
        var id: String { username }
        var title: String { (displayName?.isEmpty == false ? displayName : nil) ?? "@" + username }
    }
    struct CostItem: Decodable, Hashable {
        let service: String?
        let purpose: String?
        let why: String?
        let amountMinor: Int?
        let period: String?
        var periodWord: String { period == "yearly" ? "/year" : "/month" }
    }
    /// Minor units in the quilt's own currency, the way the web formats it.
    static func money(_ minor: Int?, _ currency: String?) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = (currency?.isEmpty == false ? currency : nil) ?? "USD"
        let amount = NSNumber(value: Double(minor ?? 0) / 100)
        return formatter.string(from: amount) ?? String(format: "%.2f %@", amount.doubleValue, currency ?? "")
    }
}

/// The lining: the shared baseline community-standards charter every active
/// patch on this quilt starts from (docs/adr/037). This is the shipped
/// baseline only, never one patch's amended copy.
struct Lining: Decodable {
    let title: String?
    let body: String?
}

/// A legal document — the privacy policy or the user agreement (docs/adr/028).
/// The server always has something to serve, so there is no empty state.
struct LegalDocument: Decodable {
    let title: String?
    let markdown: String?
    /// True when the stewards replaced the shipped default, which is the only
    /// case where "last updated" says anything.
    let customized: Bool?
    let updatedAt: String?
    var updatedDay: String? {
        guard customized == true, let updatedAt, updatedAt.count >= 10 else { return nil }
        return String(updatedAt.prefix(10))
    }
}

struct Patch: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let slug: String
    let description: String?
    let tags: [String]?
    let memberCount: Int?
    let followerCount: Int?
    let address: String?
    let latitude: Double?
    let longitude: Double?
    let eventCount: Int?
    /// The events that size a tile: a repeating event counted once, however
    /// many dates it has (web ADR 2026-12-20). Absent on an older quilt,
    /// where every date counts as it did before.
    let sizingEventCount: Int?
    let upcomingEventCount: Int?
    let isUnclaimed: Bool?
    let status: String?
    let imageUrl: String?
    let imageAlt: String?
    let website: String?
    let links: [PatchLink]?
    let activatedAt: String?
    let createdAt: String?
    let appearance: Appearance?
    /// The atproto DID a claim proved, the forwarding address of a patch that
    /// left, whether the patch is publicly readable at all, and the two
    /// disclosure settings a signed-out reader is governed by.
    let did: String?
    let movedTo: String?
    let visibility: String?
    let publicMemberList: String?
    let publicGovernanceRecord: String?
    /// How this patch takes members — `open`, `approval_required` or
    /// `invite_only` — which is what decides whether Join is offered at all
    /// and which word its button wears.
    let membershipPolicy: String?
    /// Who the reader is to this patch. `nodes/{slug}` carries these only
    /// where there is a session, which is exactly the shape the rules want:
    /// no session, no control.
    let isMember: Bool?
    let isAdmin: Bool?
    /// Present only while the row is active.
    let membershipRole: String?
    let isBanned: Bool?
    /// Where this patch keeps time (web ADR 045), as an IANA name. Empty or
    /// absent means it inherits the quilt's, which is the stored value's
    /// own meaning rather than a gap in the payload.
    let timezone: String?
    /// The patch admins' switch for whether a stranger may suggest an event
    /// here at all (web ADR 026). Absent reads as no, as the web reads it.
    let acceptEventSuggestions: Bool?
    /// What this patch's followers may have (web ADR 2026-09-19). Only the
    /// events switch is read: it is a ceiling on an event's tier.
    let followerPermissions: FollowerPermissions?
    /// The patch's own declaration that its work relies heavily on AI (web
    /// ADR 2026-10-20, decision 6): true wears a badge, null is unanswered.
    var aiWork: Bool? = nil
    /// Whether AI made the description and the image, as an event's are
    /// asked; only `generated` is shown, and only the description's here,
    /// since the profile draws no patch image.
    var aiUse: String? = nil
    var imageAi: String? = nil
    /// Every place the patch is, in its admins' order; absent on an older
    /// quilt, where `places` reads the one on the patch (`PatchLocations`).
    var locations: [PatchLocation]? = nil
    /// Self-declared, a badge on its page and nothing more.
    var nonprofit: Bool? = nil
    /// Sizing activity in member-equivalents, for the quilt and the map alike.
    var activity: Int { (memberCount ?? 0) + (sizingEventCount ?? eventCount ?? 0) + (followerCount ?? 0) / 3 }
    var communityListing: Bool { isUnclaimed == true || status == "unclaimed" }
}

/// `follower_permissions`, the four switches a patch's rules carry. Two are
/// decoded, because they are the two this client acts on: where `events` is
/// false the Followers tier is not offered on the event form, and where
/// `proposals` is false a follower is offered no composer. Absent reads as
/// allowed, which is the server's own default for a patch that
/// has never opened its rules editor.
struct FollowerPermissions: Decodable, Hashable {
    let events: Bool?
    /// Whether followers may comment and react on proposals (web ADR 050).
    /// It gates taking part, never reading.
    var proposals: Bool? = nil
}

/// What a patch chose for its tile — palette, block, rotation, bundle, motif —
/// as one concept (docs/adr/004). Every key is optional and every value is
/// opaque until a registry recognises it; an unknown key falls back to the
/// hash-assigned tile rather than erroring, so a foreign quilt's custom
/// palette degrades instead of breaking the quilt.
struct Appearance: Decodable, Hashable {
    let palette: String?
    let block: Block?
    let rotation: Int?
    let bundle: [String]?
    let icon: String?
    /// A curated slug, or a drafted block embedded inline (docs/adr/029).
    enum Block: Hashable {
        case curated(String)
        case drafted(DraftedBlock)
    }
    private enum CodingKeys: String, CodingKey { case palette, block, rotation, bundle, icon }
    init(palette: String? = nil, block: Block? = nil, rotation: Int? = nil, bundle: [String]? = nil, icon: String? = nil) {
        self.palette = palette; self.block = block; self.rotation = rotation; self.bundle = bundle; self.icon = icon
    }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        palette = try container.decodeIfPresent(String.self, forKey: .palette)
        rotation = try container.decodeIfPresent(Int.self, forKey: .rotation)
        bundle = try container.decodeIfPresent([String].self, forKey: .bundle)
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        if let slug = try? container.decodeIfPresent(String.self, forKey: .block) { block = .curated(slug) }
        else if let draft = try? container.decodeIfPresent(DraftedBlock.self, forKey: .block) { block = .drafted(draft) }
        else { block = nil }
    }
}

/// A drafted block: a square grid, seams between wall anchors, and the bundle
/// slot each piece is cut from, all in quarter-cell units (docs/adr/029).
struct DraftedBlock: Decodable, Hashable {
    let grid: Int
    let seams: [[Int]]?
    let colors: [String: [Int]]?
    init(grid: Int, seams: [[Int]]? = nil, colors: [String: [Int]]? = nil) { self.grid = grid; self.seams = seams; self.colors = colors }
}

/// One term of the quilt's tag vocabulary. A tag may carry a motif, which is
/// how a patch that chose none still wears a mark that says what it is.
struct TagTerm: Decodable, Hashable {
    let name: String
    let motif: String?
    let nodeCount: Int?
}

/// A `{url, label}` pair, the server's `NodeLink` — a patch's links and a
/// person's alike. Encodable too, because a person saves their own.
struct PatchLink: Codable, Hashable {
    let url: String
    let label: String
}

struct Affinity: Decodable, Hashable {
    let source: String
    let target: String
    let strength: Double
}

/// The patch payload's envelope. `is_unclaimed` and `lining_status` ride here
/// rather than on the node, so a reader that only unpacks `node` loses the two
/// facts the head has to wear (web ADR 037, ADR 042).
struct PatchResponse: Decodable {
    let node: Patch
    /// Sent beside the node rather than on it.
    var locations: [PatchLocation]? = nil
    /// The node with its locations on it, which is what every page keeps.
    var patch: Patch {
        var copy = node
        copy.locations = locations ?? node.locations
        return copy
    }
    let isUnclaimed: Bool?
    let liningStatus: String?
    /// The reader's own relation to this patch. A quilt is free to put these
    /// on the envelope rather than the node, so both are read and the node is
    /// handed whichever one answered.
    let isMember: Bool?
    let isAdmin: Bool?
    let membershipRole: String?
    let isBanned: Bool?
    /// Whether this reader's trusted-contributor grant — quilt-wide, or
    /// scoped to this one patch — reaches it (web ADR 2026-09-18). Only ever
    /// true on an unclaimed patch, where it turns a suggestion into a post.
    let viewerTrusted: Bool?
    /// Whether the patch takes asks to volunteer, and its members' requests
    /// for help (web v0.45.0). Absent on an older quilt, where neither door
    /// is drawn.
    var takesVolunteers: Bool? = nil
    var takesRequests: Bool? = nil
    /// Banned, wherever this quilt said so. A banned reader is offered
    /// nothing at all, which is a fact about them rather than about the patch.
    var banned: Bool { isBanned ?? node.isBanned ?? false }
    /// The patch's own answer about the reader, read off whichever of the two
    /// levels carried it.
    var standing: Standing? {
        if let role = (membershipRole ?? node.membershipRole).flatMap(MembershipRole.init(rawValue:)) { return .active(role) }
        if isMember == true || node.isMember == true {
            return .active((isAdmin ?? node.isAdmin) == true ? .admin : .member)
        }
        return nil
    }
}

struct TreeResponse: Decodable {
    let tree: Root
    let affinity: [Affinity]?
    struct Root: Decodable { let children: [Patch]? }
}

struct PatchworkEvent: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let description: String?
    let location: String?
    let startsAt: String
    let endsAt: String?
    let timezone: String?
    let nodeName: String?
    let nodeSlug: String?
    let eventUrl: String?
    /// Everything below is additive and optional: the list endpoint sends
    /// some of it, the detail endpoint the rest, and a quilt running an older
    /// build sends none of it. Absent is never an error.
    let nodeId: String?
    let nodeStatus: String?
    let visibility: String?
    let recurrence: String?
    let imageUrl: String?
    let imageAlt: String?
    let latitude: Double?
    let longitude: Double?
    let status: String?
    let sourceId: String?
    let links: [EventLink]?
    let mentions: [EventMention]?
    /// Who posted it, which with the reader's standing is what decides
    /// whether they may edit it — the server sends no `may_edit` here.
    let createdBy: String?
    /// The detail's answer to whether the reader holds trusted-contributor
    /// standing for this patch (quilt-wide or scoped to it).
    let viewerTrusted: Bool?
    /// Whether AI made the words and the image (`none`, `assisted`,
    /// `generated`, or nil for unanswered). Only `generated` is shown.
    var aiUse: String? = nil
    var imageAi: String? = nil
    /// When the event was called off, or nil while it is on (web ADR
    /// 2026-12-23). The row stays in every list and says so. `$cancelledAt`
    /// is whether the quilt said either way: one too old to know the mark
    /// sends no key, and is offered no control for it.
    @Stated var cancelledAt: String? = nil
    /// `paid`, or nil for unsaid — which never means free (web ADR
    /// 2026-12-09), so nothing here may read it that way.
    var admission: String? = nil
    /// The reader's own mark, and — for the event's hosts only — how many
    /// people have made one. Never a name (web ADR 2026-12-08).
    var viewerGoing: Bool? = nil
    var goingCount: Int? = nil
    /// The series a date still follows and its rule, on the detail; a list
    /// row carries only how often (web ADRs 2026-12-04 and 2026-12-09).
    var seriesId: String? = nil
    var `repeat`: RepeatRule? = nil
    var repeats: EventRepeats? = nil
    /// The confirmed co-hosts as a list row names them.
    var coHosts: [EventCoHost]? = nil
    /// Whether the reader edits this event because the patch that holds it
    /// gave their co-hosting patch the pen (web ADR 2026-10-19).
    var viewerCoEdits: Bool? = nil

    var cancelled: Bool { cancelledAt?.isEmpty == false }
    var date: Date? { Self.parseDate(startsAt) }
    var endDate: Date? { endsAt.flatMap(Self.parseDate) }
    static func parseDate(_ value: String) -> Date? {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = parser.date(from: value) { return date }
        parser.formatOptions = [.withInternetDateTime]
        return parser.date(from: value)
    }
    /// An event's time belongs to the place it happens, not to its reader:
    /// every formatter here reads the instant in the event's own zone.
    var zone: TimeZone { TimeZone(identifier: timezone ?? "") ?? .current }
    var dateLabel: String { label(dateStyle: .full) }
    var shortDateLabel: String { label(dateStyle: .medium) }
    func label(dateStyle: DateFormatter.Style) -> String {
        guard let date else { return "Time to be confirmed" }
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.dateStyle = dateStyle
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    private func timeLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    /// Whether the two ends land on one calendar day *in the event's zone* —
    /// the day the organizer meant, not the reader's and not UTC's.
    var endsOnTheSameDay: Bool {
        guard let date, let endDate else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.isDate(date, inSameDayAs: endDate)
    }
    /// "Sunday, 20 September 2026 at 2:00 PM – 5:00 PM" on one day; the whole
    /// of the other end when the event runs past midnight.
    func rangeLabel(dateStyle: DateFormatter.Style = .full) -> String {
        let start = label(dateStyle: dateStyle)
        guard let endDate else { return start }
        return endsOnTheSameDay
            ? "\(start) – \(timeLabel(endDate))"
            : "\(start) – \(PatchworkEvent.labelFor(endDate, zone: zone, dateStyle: dateStyle))"
    }
    private static func labelFor(_ date: Date, zone: TimeZone, dateStyle: DateFormatter.Style) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.dateStyle = dateStyle
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    /// What the event says about who it is for. Public wears nothing: a chip
    /// on every row would say nothing at all.
    var tierLabel: String? {
        switch visibility {
        case "followers": return "Followers"
        case "members": return "Members only"
        default: return nil
        }
    }
    /// Events on unclaimed patches wear the community-submitted label away
    /// from their patch.
    var communitySubmitted: Bool { nodeStatus == "unclaimed" }
    var awaitingReview: Bool { status == "pending_review" }
    /// From a calendar feed the patch attached (web ADR 031): the source is
    /// authoritative, so nobody edits it here.
    var imported: Bool { sourceId?.isEmpty == false }
    /// The word an organizer stored, told the truth: nothing expands a
    /// recurrence, so this page is one date of whatever they meant.
    var recurrenceNote: String? {
        let labels = [
            "daily": "The organizer says this repeats daily",
            "weekly": "The organizer says this repeats weekly",
            "biweekly": "The organizer says this repeats every two weeks",
            "monthly": "The organizer says this repeats monthly",
        ]
        guard let recurrence, let label = labels[recurrence] else { return nil }
        return label + " — only this date is on the calendar"
    }
    /// "with X": only a settled handshake is anybody else's business.
    var confirmedLinks: [EventLink] { (links ?? []).filter { $0.status == "confirmed" } }
    var flyerURL: URL? {
        guard let imageUrl, !imageUrl.isEmpty else { return nil }
        guard let url = URL(string: imageUrl), url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }
    /// The event's own page out on the web, only where the scheme is one a
    /// browser can follow — an imported event gets this straight from a feed.
    var externalURL: URL? {
        guard let eventUrl, !eventUrl.isEmpty else { return nil }
        guard let url = URL(string: eventUrl), url.scheme == "https" || url.scheme == "http" else { return nil }
        return url
    }
}

/// An optional field that remembers whether the server sent its key at all.
/// `null` and absent decode alike everywhere else; here absent means the
/// quilt runs a build from before the field existed.
@propertyWrapper
struct Stated<Value: Decodable & Hashable>: Decodable, Hashable {
    var wrappedValue: Value?
    private(set) var projectedValue = false
    init(wrappedValue: Value?) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        wrappedValue = container.decodeNil() ? nil : try container.decode(Value.self)
        projectedValue = true
    }
}

extension KeyedDecodingContainer {
    /// What a synthesized `init(from:)` calls for a `@Stated` field, so an
    /// absent key is an unstated nil rather than an error.
    func decode<Value>(_ type: Stated<Value>.Type, forKey key: Key) throws -> Stated<Value> {
        guard contains(key) else { return Stated(wrappedValue: nil) }
        return try Stated(from: superDecoder(forKey: key))
    }
}

/// A patch's presence on another patch's event, once both sides agreed.
struct EventLink: Decodable, Identifiable, Hashable {
    let id: String
    let nodeId: String?
    let nodeName: String?
    let nodeSlug: String?
    let nodeStatus: String?
    let status: String?
    /// Which side asked: `owner` or `linked`. The other side confirms.
    var initiatedBy: String? = nil
    /// Stated only to the two sides of the link.
    var canEdit: Bool? = nil
    var name: String { nodeName ?? nodeSlug ?? "A patch" }
}

/// A co-host as a list row carries it: a name and where it goes.
struct EventCoHost: Decodable, Hashable {
    let name: String
    let slug: String
}

/// A display-only doorway to a patch on another quilt.
struct EventMention: Decodable, Identifiable, Hashable {
    let id: String
    let host: String
    let slug: String
    let name: String?
    var title: String { name?.isEmpty == false ? name! : slug }
    var url: URL? { URL(string: "https://\(host)/patches/\(slug)") }
}

struct EventPage: Decodable {
    let items: [PatchworkEvent]?
    let nextCursor: String?
}

enum QuiltAddress {
    static func parse(_ input: String) throws -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw APIError.address }
        let value = text.contains("://") ? text : "https://" + text
        guard var parts = URLComponents(string: value), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, !host.contains(" "),
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { throw APIError.address }
        parts.scheme = "https"
        parts.host = host.lowercased()
        parts.path = ""
        guard let url = parts.url else { throw APIError.address }
        return url
    }
}

// MARK: - Profile depth
//
// Everything below is the public (signed-out) half of a patch's face beyond
// its head: who is in it, how it decides, what it has decided, and the same
// face read from another quilt. Appended as one block so the shared file
// grows rather than moves.

/// How much of its roster a patch publishes (web ADR 095). The counts stay
/// public at every rung — the quilt sizes the patch's tile by them — so a
/// withheld list is never reported as an empty one.
enum RosterDisclosure: String, Hashable {
    case everyone, admins, nobody
    init(_ raw: String?) { self = RosterDisclosure(rawValue: raw ?? "") ?? .everyone }
}

struct PatchMember: Decodable, Identifiable, Hashable {
    let id: String
    let userId: String?
    let username: String?
    let displayName: String?
    let avatarUrl: String?
    let role: String?
    /// The row's state and when it began. A patch's admins read these on
    /// the queues: `pending` with the moment the request was made, `banned`
    /// on the removed list. Absent on an older quilt, and never needed by
    /// the public roster.
    var status: String? = nil
    var joinedAt: String? = nil
    /// The join sheet's intro note (web ADR 040). The server sends it only
    /// on the admins' pending listing, and only where somebody wrote one.
    var joinMessage: String? = nil
    /// On the banned listing: when a ban ends, where it ends, and the
    /// removal vote a ban an admin placed while it runs belongs to.
    var bannedUntil: String? = nil
    var interimProposalId: String? = nil
    /// Set when `displayName` is a name they go by in this patch alone (web
    /// ADR 2026-12-08), and the label its admins gave them, which is a word
    /// and never a power (web issue 551).
    var patchName: String? = nil
    var title: String? = nil
    var titleDeclined: Bool? = nil
    /// "@handle · Treasurer", under the name where there is either.
    var aside: String? {
        var parts: [String] = []
        if patchName?.isEmpty == false, let username, !username.isEmpty { parts.append("@\(username)") }
        if let title, !title.isEmpty { parts.append(title) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    /// The name as the API gives it: whichever of the two the person filled in.
    var name: String {
        let display = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !display.isEmpty { return display }
        let handle = (username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return handle.isEmpty ? "Someone" : handle
    }
    var initial: String { String(name.first ?? "?").uppercased() }
    var avatar: URL? { (avatarUrl?.isEmpty == false) ? URL(string: avatarUrl!) : nil }
}

struct MemberPage: Decodable {
    let items: [PatchMember]?
    let nextCursor: String?
    let memberCount: Int?
    let followerCount: Int?
    let publicMemberList: String?
    /// Outstanding invitations, under their own key and for the patch's own
    /// admins only (web ADR 098). Everybody else is sent no such key.
    var invited: [InvitedPerson]? = nil
}

/// The roster as a reader outside the patch is shown it. A signed-out reader
/// is always an outsider, so the patch's setting decides on its own.
struct MemberRoster: Equatable {
    var disclosure: RosterDisclosure = .everyone
    /// Admins and members, never followers: the two are counted apart and
    /// never summed (web CONTEXT.md "Member count").
    var members: [PatchMember] = []
    var memberCount = 0
    var followerCount = 0
    var cursor: String?
    var withheld: Bool { disclosure == .nobody }
    var adminsOnly: Bool { disclosure == .admins }
    var title: String { adminsOnly ? "Admins" : "Members" }
    /// Two kinds of empty, two sentences. A withheld list must never read as
    /// a patch with nobody in it.
    var emptyTitle: String { withheld ? "Member list not published" : "No members yet" }
    var emptyMessage: String {
        withheld
            ? "This patch doesn’t publish its member list."
            : "Nobody has joined this patch yet."
    }
    var countLine: String {
        var parts = [memberCount == 1 ? "1 member" : "\(memberCount) members"]
        if followerCount > 0 { parts.append(followerCount == 1 ? "1 following" : "\(followerCount) following") }
        return parts.joined(separator: " · ")
    }
    init() {}
    /// `inRoom` is a reader who is an active member or admin of the patch.
    /// The server lists everyone to them whatever the patch publishes (the
    /// setting governs visitors), so for them the list is never withheld.
    init(page: MemberPage, inRoom: Bool = false) {
        disclosure = inRoom ? .everyone : RosterDisclosure(page.publicMemberList)
        members = (page.items ?? []).filter { $0.role != "follower" }
        memberCount = page.memberCount ?? members.count
        followerCount = page.followerCount ?? 0
        cursor = page.nextCursor
    }
    mutating func append(_ page: MemberPage) {
        let known = Set(members.map(\.id))
        members += (page.items ?? []).filter { $0.role != "follower" && !known.contains($0.id) }
        memberCount = page.memberCount ?? memberCount
        followerCount = page.followerCount ?? followerCount
        cursor = page.nextCursor
    }
}

struct GovernanceDocument: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let body: String?
    /// "charter" or "lining" — the shared baseline every patch starts with.
    let kind: String?
    let visibility: String?
    let version: Int?
    let createdAt: String?
    let updatedAt: String?
    /// The patch it belongs to, and the file its history lives in — the
    /// target an amendment names (`governanceFilename(title)`).
    var nodeId: String? = nil
    var filename: String? = nil
}

struct GovernanceDocumentPage: Decodable {
    let items: [GovernanceDocument]?
    /// Whether this listing held only what the patch published, so an empty
    /// one can say which kind of empty it is without counting what it was
    /// not shown (web ADR 036).
    let publishedOnly: Bool?
}

/// `GovernanceConfig`: the patch's live rules on the overview, and the
/// photograph of them a vote keeps as its `voting_terms` (web ADR 047).
struct GovernanceRules: Decodable, Hashable {
    var decisionMethod: String? = nil
    var quorumPercent: Int? = nil
    var defaultVoteDurationHours: Int? = nil
    var leadershipModel: String? = nil
    var leadershipVenue: String? = nil
    var proposalVenue: String? = nil
    var inactivityDays: Int? = nil
    var adminTermMonths: Int? = nil
    var maxAdmins: Int? = nil
    /// Read instead of `decisionMethod`, and only, on an amendment.
    var amendmentThreshold: String? = nil
    var amendmentAutoApply: Bool? = nil
    var successionPolicy: String? = nil
    /// The configured bar. Never printed: `tenure_days` on the proposal is
    /// the bar in force (web ADR 098).
    var minVotingTenureDays: Int? = nil
    var subjectRecusal: Bool? = nil
    var nominationDays: Int? = nil
    var successionMethod: String? = nil
}

struct GovernanceAdmin: Decodable, Identifiable, Hashable {
    let userId: String
    let username: String?
    let displayName: String?
    let avatarUrl: String?
    let joinedAt: String?
    var id: String { userId }
    var name: String {
        let display = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !display.isEmpty { return display }
        let handle = (username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return handle.isEmpty ? "Someone" : handle
    }
    var initial: String { String(name.first ?? "?").uppercased() }
    var avatar: URL? { (avatarUrl?.isEmpty == false) ? URL(string: avatarUrl!) : nil }
}

/// One chair on a council (web ADR 100). A chair whose holder this reader is
/// not shown is *held*, not vacant: three states, never two.
struct GovernanceSeat: Decodable, Identifiable, Hashable {
    let id: String
    /// The chair's own label, which outlives whoever sits in it.
    var title: String? = nil
    let username: String?
    let displayName: String?
    let termEndsAt: String?
    let vacant: Bool?
    let fill: String?
    let contestOpens: String?
    let contestDue: Bool?
    let contestId: String?
    let holderWithheld: Bool?
    var isVacant: Bool { vacant == true }
    var holder: String {
        if isVacant { return "Vacant" }
        if holderWithheld == true { return "Held" }
        let display = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !display.isEmpty { return display }
        let handle = (username ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return handle.isEmpty ? "Held" : handle
    }
    /// One sentence about this chair, in the words the web uses for it.
    var fate: String {
        switch fill {
        case "contest_open":
            return isVacant
                ? "In the contest running now."
                : "Held until \(ProfileDate.day(termEndsAt) ?? "the term ends"), and in the contest running now."
        case "nomination":
            return "Filled by nomination: an admin puts a member forward and the members ratify it."
        case "contest_scheduled":
            let opens = ProfileDate.day(contestOpens)
            if contestDue == true { return "Its contest is due to open." }
            return opens.map { "Contested from \($0)." } ?? "Contested when the calendar opens."
        default:
            if let ends = ProfileDate.day(termEndsAt) { return "Held until \(ends)." }
            return isVacant ? "Vacant, with no contest scheduled." : "Held, with no term end set."
        }
    }
}

struct GovernanceElection: Decodable, Hashable {
    let id: String
    let phase: String?
    let seats: Int?
    let nominationsCloseAt: String?
    let votingEndsAt: String?
    let candidates: Int?
}

struct GovernanceOverview: Decodable {
    let rules: GovernanceRules?
    let admins: [GovernanceAdmin]?
    /// Which kind of empty `admins` is. Read before its length, or a patch
    /// that withholds its roster is reported as leaderless (web ADR 095).
    let adminsWithheld: Bool?
    let proposalsWithheld: Bool?
    let election: GovernanceElection?
    let seats: [GovernanceSeat]?
    let nextTermEnd: String?
    let nextContestOpens: String?
    let membershipPolicy: String?
    let memberCount: Int?
    let documentCount: Int?
    let openProposals: Int?
    let passedProposals: Int?
    let rejectedProposals: Int?
    /// Open proposals whose electorate holds this reader and that hold no
    /// ballot of theirs. Zero for a follower and for nobody signed in.
    var needsVote: Int? = nil
    /// Open sense checks, which `openProposals` no longer counts (web
    /// v0.43.0): a question is not a proposal waiting on anybody.
    var openSenseChecks: Int? = nil
    var leadershipLabel: String {
        switch rules?.leadershipModel {
        case "maintainer": return "Maintainer"
        case "meritocratic": return "Meritocratic"
        case "elected": return "Elected council"
        case let other?: return other.capitalized
        default: return "Not set"
        }
    }
    /// The council block renders only where this patch actually runs one.
    var showsCouncil: Bool { rules?.leadershipModel == "elected" && rules?.leadershipVenue != "elsewhere" }
    /// How decisions are made, in sentences. A patch that decides elsewhere
    /// gets the venue line instead: narrating a quorum it does not run would
    /// state what nothing enforces (web ADR 049).
    var decisionNarrative: String {
        guard let rules else { return "" }
        if rules.proposalVenue == "elsewhere" {
            return "Proposals are decided outside Patchwork. They stay open here for discussion, and adoption is recorded on the charter."
        }
        var text: String
        switch rules.decisionMethod {
        case "admin": text = "The maintainer makes all decisions for this patch, and may ask the members before deciding."
        case "majority": text = "This patch decides things by majority vote. More than half must agree."
        case "supermajority": text = "Decisions require a supermajority: at least 2 out of 3 voters must agree."
        case "consensus": text = "Decisions are by consensus: one reject blocks a proposal, and a proposal nobody rejects carries."
        case let other?: text = "Decisions use \(other) voting."
        default: return ""
        }
        if let quorum = rules.quorumPercent, quorum > 0 {
            text += " At least \(quorum)% of members must participate for a vote to count."
        } else if rules.decisionMethod != "admin" {
            text += " Any number of votes counts. No minimum participation required."
        }
        if rules.decisionMethod != "admin", let hours = rules.defaultVoteDurationHours, hours > 0 {
            let days = Int((Double(hours) / 24).rounded())
            text += days <= 1 ? " Proposals stay open for \(hours) hours." : " Proposals stay open for \(days) days."
        }
        return text
    }
    var leadershipNarrative: String {
        guard let rules, rules.leadershipVenue != "elsewhere" else { return "" }
        var text: String
        switch rules.leadershipModel {
        case "maintainer": text = "One person maintains this patch. They handle day-to-day decisions and can designate a successor."
        case "meritocratic": text = "Admins earn their role through sustained contribution. When a seat opens, existing admins nominate from active members and the community ratifies."
        case "elected": text = "The community elects admins for fixed terms. Regular elections ensure power rotates."
        default: return ""
        }
        if let days = rules.inactivityDays, days > 0 {
            text += " An admin who does not vote, propose or comment here for \(days) days is warned, and the seat is declared vacant at \(days * 2) days."
        }
        return text
    }
}

struct Proposal: Decodable, Identifiable, Hashable {
    var id: String
    var title: String
    var body: String? = nil
    var status: String? = nil
    var state: String? = nil
    var proposalType: String? = nil
    var targetDoc: String? = nil
    var authorName: String? = nil
    /// JSON `null` for `awaiting_admin`, `elsewhere` and an election still
    /// nominating: there is no clock on any of them.
    var votingEndsAt: String? = nil
    var createdAt: String? = nil
    var approveCount: Int? = nil
    var rejectCount: Int? = nil
    var abstainCount: Int? = nil
    var electionPhase: String? = nil
    var aiUse: String? = nil
    // The detail payload (`GET proposals/{id}`). A list row carries none of
    // these, so every one is optional and a list row is still a proposal.
    var nodeId: String? = nil
    var authorId: String? = nil
    var durationHours: Int? = nil
    var targetUserName: String? = nil
    /// Greater than zero on an election, and only on one (web ADR 051).
    var seatsContested: Int? = nil
    var nominationsCloseAt: String? = nil
    var candidates: [Candidate]? = nil
    var electionTurnout: ElectionTurnout? = nil
    /// The reader took part in an election while approving nobody.
    var iAbstained: Bool? = nil
    /// `""`, `approve`, `reject` or `abstain`: the reader's ballot.
    var myVote: String? = nil
    /// The electorate under this vote's frozen terms (web ADR 044, 047).
    var eligibleVoters: Int? = nil
    /// The server's answer to "may this reader vote here now". Not
    /// phase-aware for an election: read `electionPhase` beside it.
    var canVote: Bool? = nil
    /// The rules photographed when voting opened (web ADR 047).
    var votingTerms: GovernanceRules? = nil
    /// The tenure bar actually in force (web ADR 098), never the configured
    /// number, and the day it lifts for a reader it is holding back.
    var tenureDays: Int? = nil
    var voteEligibleAt: String? = nil
    var appliedAt: String? = nil
    /// Any tally here advises a maintainer; it does not decide (web ADR 092).
    var advisory: Bool? = nil
    var canDecide: Bool? = nil
    var declinedBy: String? = nil
    /// Every ballot ever cast, counted or not. Only the detail carries it.
    var voters: [Ballot]? = nil
    // An amendment's texts (the detail only): what it would replace and
    // what it proposes. Both are withheld, and `docTextHidden` set, where
    // the document is members only and the reader is not in the room.
    var currentDocContent: String? = nil
    var proposedBody: String? = nil
    var proposedTitle: String? = nil
    var docTextHidden: Bool? = nil
    /// The document was adopted at a meeting after this was drafted, so its
    /// diff compares against a text that has moved (web ADR 053).
    var groundMoved: Bool? = nil
    var groundMovedAt: String? = nil
    /// A removal (web v0.37.0): the other proposal about a person, a
    /// membership proposal told apart from a nomination by this.
    var removal: ProposalRemoval? = nil
    /// A sense check (web v0.43.0): a question put to the members that
    /// decides nothing. `true` or `false` on a list row, the whole object on
    /// the proposal's own page, absent on anything older.
    var senseCheck: SenseMark? = nil
    /// A reject here must say why: the frozen terms ask, and there is a
    /// ballot to cast. False everywhere else.
    var rejectNeedsReason: Bool? = nil
    /// The comment the reader's own reject was posted with, while it exists.
    /// A reader holding one may change their vote back to reject without
    /// writing another.
    var myReasonCommentId: String? = nil
    /// Why the voter list is or is not names, for this reader: `shown`,
    /// `after_close`, `withdrawn`, `room_only` or `never` (a removal only).
    var voterNames: String? = nil
    /// What happens next, on a settled one, and whether the reader may add
    /// to it (`ProposalChanges.swift`).
    var outcomes: [OutcomeNote]? = nil
    var canAddOutcome: Bool? = nil
    var isSenseCheck: Bool {
        switch senseCheck {
        case .row, .detail: return true
        case .no, nil: return false
        }
    }
    /// The counts and the reader's answer, which only the detail carries.
    var sense: SenseCheck? {
        if case .detail(let sense) = senseCheck { return sense }
        return nil
    }
    var ballots: Int { (approveCount ?? 0) + (rejectCount ?? 0) + (abstainCount ?? 0) }
    /// Born applied under admin-decides rules: a direct change, not a vote
    /// nobody turned up to (web ADR 041). The detail says so off its voter
    /// list, which is the whole record (web ADR 044); a list row carries no
    /// voters, so it falls back to an approved row with no ballots, which is
    /// the web list's own test.
    ///
    /// A member's request the maintainer approved without asking anybody is
    /// also in effect with nobody on the voter list, and it is not a direct
    /// change: its author did not apply it. A direct change is stamped
    /// applied the instant it was made (`settleApplied` is handed the
    /// creation time), and a decision is stamped later, so where the detail
    /// carries both times they tell the two apart. The web reads the voter
    /// list alone and calls the request "Applied by" its author.
    var isDirectChange: Bool {
        // A sense check's page sends an empty voter list too: it has no
        // ballot at all, and was applied by nobody.
        if isSenseCheck { return false }
        if let voters {
            guard VoteRules.effectiveState(self) == "in_effect", voters.isEmpty, !isElection else { return false }
            if let applied = appliedAt.flatMap(PatchworkEvent.parseDate), let created = createdAt.flatMap(PatchworkEvent.parseDate) {
                return abs(applied.timeIntervalSince(created)) < 1
            }
            return true
        }
        return status == "approved" && ballots == 0
    }
    var isElection: Bool { (seatsContested ?? 0) > 0 || !(electionPhase ?? "").isEmpty }
    /// What this proposal's outcome is *called*. `state` is read before
    /// `status` because a lapsed vote and an unsettled contest both carry the
    /// schema's terminal `rejected` without anybody having rejected anything
    /// (web ADR 097, ADR 051).
    var outcome: String {
        // Read first: a closed sense check carries the schema's `withdrawn`
        // without anybody having withdrawn it.
        if isSenseCheck { return SenseRules.rowWord(self) }
        if isDirectChange { return "applied" }
        if state == "lapsed" { return "lapsed" }
        if state == "unsettled" { return "unsettled" }
        return status ?? ""
    }
    /// Red is for a decision the patch made; an absence keeps the muted default.
    var outcomeIsDecision: Bool { outcome == "rejected" }
    var outcomeIsOpen: Bool { outcome == "open" }
}

/// What a removal proposal does. The list says it in a word (`"remove"` or
/// `"ban"`); the proposal's own page says it whole (`{kind, interim_ban,
/// ban_days?}`, or null on any other proposal). Both are read here, so a
/// list row and a detail decode into the same thing.
struct ProposalRemoval: Decodable, Hashable {
    var kind: String
    var banDays: Int? = nil
    var interimBan: Bool? = nil
    var isBan: Bool { kind == "ban" }
    /// "Removal" or "Ban", the word the list's badge and the detail's type
    /// line wear.
    var label: String { isBan ? "Ban" : "Removal" }

    init(kind: String, banDays: Int? = nil, interimBan: Bool? = nil) {
        self.kind = kind; self.banDays = banDays; self.interimBan = interimBan
    }
    private enum CodingKeys: String, CodingKey { case kind, banDays, interimBan }
    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let word = try? single.decode(String.self) {
            kind = word
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "remove"
        banDays = try container.decodeIfPresent(Int.self, forKey: .banDays)
        interimBan = try container.decodeIfPresent(Bool.self, forKey: .interimBan)
    }

    /// The detail's sentence: what passing does to whom, that they do not
    /// vote, and, where an admin banned them meanwhile, what failing does.
    func sentence(_ name: String) -> String {
        var text: String
        if isBan {
            let days = (banDays ?? 0) > 0 ? " for \(banDays!) day\(banDays == 1 ? "" : "s")" : ""
            text = "If this passes, \(name) is banned from this patch\(days), and can’t join, follow or ask to join until the ban ends."
        } else {
            text = "If this passes, \(name) is removed from this patch, and can come back the way anyone joins it."
        }
        text += " They don’t vote on it."
        if interimBan == true { text += " An admin banned them while the vote runs. If it doesn’t pass, they are back as they were." }
        return text
    }
}

/// `sense_check` in either of its shapes. A list row and the answer to a
/// create say only whether it is one; the proposal's own page sends the
/// counts. Anything else reads as not one rather than failing the whole
/// proposal, because a proposal that will not decode is a screen of errors.
enum SenseMark: Decodable, Hashable {
    case no, row, detail(SenseCheck)
    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(), let flag = try? single.decode(Bool.self) {
            self = flag ? .row : .no
            return
        }
        if let sense = try? SenseCheck(from: decoder) {
            self = .detail(sense)
            return
        }
        self = .no
    }
}

/// The detail's `sense_check` object. Counts, never names: nothing in it
/// says who answered what, and nothing here asks.
struct SenseCheck: Decodable, Hashable {
    var open = false
    var closesAt: String? = nil
    var good = 0
    var better = 0
    var rethink = 0
    var answered = 0
    var members = 0
    /// `good`, `better`, `rethink`, or nothing.
    var myAnswer: String? = nil
    var canAnswer = false

    init(open: Bool = false, closesAt: String? = nil, good: Int = 0, better: Int = 0, rethink: Int = 0,
         answered: Int = 0, members: Int = 0, myAnswer: String? = nil, canAnswer: Bool = false) {
        self.open = open; self.closesAt = closesAt
        self.good = good; self.better = better; self.rethink = rethink
        self.answered = answered; self.members = members
        self.myAnswer = myAnswer; self.canAnswer = canAnswer
    }
    private enum CodingKeys: String, CodingKey { case open, closesAt, counts, answered, members, myAnswer, canAnswer }
    private struct Counts: Decodable { var good: Int?; var better: Int?; var rethink: Int? }
    /// Every field read on its own, so one odd value costs that value and
    /// not the proposal it rides on.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        open = ((try? container.decodeIfPresent(Bool.self, forKey: .open)) ?? nil) ?? false
        closesAt = (try? container.decodeIfPresent(String.self, forKey: .closesAt)) ?? nil
        let counts = (try? container.decodeIfPresent(Counts.self, forKey: .counts)) ?? nil
        good = counts?.good ?? 0
        better = counts?.better ?? 0
        rethink = counts?.rethink ?? 0
        answered = ((try? container.decodeIfPresent(Int.self, forKey: .answered)) ?? nil) ?? 0
        members = ((try? container.decodeIfPresent(Int.self, forKey: .members)) ?? nil) ?? 0
        myAnswer = (try? container.decodeIfPresent(String.self, forKey: .myAnswer)) ?? nil
        canAnswer = ((try? container.decodeIfPresent(Bool.self, forKey: .canAnswer)) ?? nil) ?? false
    }
}

struct ProposalPage: Decodable {
    let items: [Proposal]?
    let nextCursor: String?
    let publicGovernanceRecord: String?
    /// The open proposals on the whole patch that still wait on this
    /// reader's ballot, counted by the server from the same query the
    /// governance overview's `needs_vote` reads — never the page's rows.
    var awaitingYourVote: Int? = nil
}

/// One settled thing, assembled from whatever feature owns it (web ADR 055).
struct GovernanceRecordEntry: Decodable, Identifiable, Hashable {
    let kind: String
    let at: String?
    let title: String
    let summary: String?
    let link: String?
    let outcome: String?
    let actor: String?
    let names: [String]?
    /// On a council attestation: who the meeting took off the council.
    var stoodDown: [String]? = nil
    /// An attestation an admin struck through (web v0.36.0). It stays on the
    /// record, crossed out, because a minutes book crosses a line out rather
    /// than tearing out the page, and it counts for nothing.
    var enteredInError: Bool? = nil
    /// On a seat added or removed: how many seats the council had after it.
    var seats: Int? = nil
    /// The latest standing note on what happens next.
    var note: String? = nil
    var id: String { "\(kind)|\(at ?? "")|\(title)|\(outcome ?? "")" }
    var struck: Bool { enteredInError == true }
    /// Said under a struck entry, in words and not only by the line through
    /// it, so VoiceOver and a quick reader both hear it.
    static let struckNote = "Entered in error. This record counts for nothing."
    var kindLabel: String {
        switch kind {
        case "vote": return "Vote"
        case "direct": return "Direct change"
        case "election": return "Election"
        case "council": return "Council"
        case "seat": return "Seat"
        case "adoption": return "Adopted elsewhere"
        default: return kind.capitalized
        }
    }
    /// Drawn muted, as the web draws it: what failed, lapsed, or took someone
    /// off the council, and anything struck.
    var settled: Bool {
        !struck && !["unsettled", "failed", "lapsed", "vacated", "vacated_inactivity", "stood_down"].contains(outcome ?? "")
    }
    /// Names as a person reads them aloud: a record is prose.
    private func listOf(_ names: [String]) -> String {
        if names.count == 1 { return names[0] }
        return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
    }
    /// One sentence saying how it was settled. No tally: the outcome is
    /// stored when a vote resolves and never moves, while counts are
    /// recomputed and drift (web ADR 044).
    var outcomeLine: String {
        switch kind {
        case "vote":
            if outcome == "carried" { return "Carried by a vote." }
            if outcome == "lapsed" { return "Put to a vote. Nobody decided it either way; the proposal lapsed." }
            return "Put to a vote and did not carry."
        case "direct":
            if outcome == "declined" { return actor.map { "Declined by \($0)." } ?? "Declined by the maintainer." }
            return actor.map { "Applied by \($0)." } ?? "Applied without a vote."
        case "election":
            // Leads with the fact: "Settled nothing" read as a dispute when
            // it means nobody turned up (web F-107, ADR 106).
            guard outcome == "seated" else { return "Nobody was elected. The seats it was for are unchanged." }
            if let names, !names.isEmpty { return "The members seated \(listOf(names))." }
            return "The members seated a council."
        case "council":
            var line = "A meeting chose the council."
            if let names, !names.isEmpty { line = "Seated \(listOf(names))." }
            if let stoodDown, !stoodDown.isEmpty { return "\(line) \(listOf(stoodDown)) stood down." }
            return line
        case "seat":
            switch outcome {
            case "seat_added", "seat_removed":
                let by = actor.map { " By \($0)." } ?? ""
                guard let seats else { return by.trimmingCharacters(in: .whitespaces) }
                return "The council went to \(seats) seat\(seats == 1 ? "" : "s").\(by)"
            case "vacated_inactivity":
                return "Their seat was vacated: they had taken no part in governance here for the patch’s inactivity period."
            case "vacated":
                return "Their seat was vacated."
            case "stepped_in":
                return "Stepped in as an interim admin, under this patch’s succession policy."
            case "made_admin":
                return actor.map { "Made an admin by \($0)." } ?? "Made an admin."
            default:
                return actor.map { "Stopped being an admin. Recorded by \($0)." } ?? "Stopped being an admin."
            }
        case "adoption":
            return "A meeting adopted this text."
        default:
            return ""
        }
    }
}

struct GovernanceRecordPage: Decodable {
    let items: [GovernanceRecordEntry]?
    let publicGovernanceRecord: String?
}

/// Dates on a profile arrive as either a full timestamp or a bare calendar
/// day (`next_contest_opens`), and either may be an empty string.
enum ProfileDate {
    static func parse(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if let date = PatchworkEvent.parseDate(value) { return date }
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = .current
        day.dateFormat = "yyyy-MM-dd"
        return day.date(from: value)
    }
    static func day(_ value: String?) -> String? {
        guard let date = parse(value) else { return nil }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
    static func monthYear(_ value: String?) -> String? {
        guard let date = parse(value) else { return nil }
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMM y")
        return formatter.string(from: date)
    }
}

/// The atproto handle a `did:web` names, and nothing else (web ADR 062). The
/// handle is derived from the DID rather than the verification domain because
/// the DID is the half that travels when a patch forks.
enum AtprotoHandle {
    static func from(_ did: String?) -> String? {
        let value = (did ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.hasPrefix("did:web:") else { return nil }
        let host = value.dropFirst("did:web:".count).split(separator: ":").first.map(String.init) ?? ""
        guard !host.isEmpty else { return nil }
        return host.replacingOccurrences(of: "%3A", with: ":", options: .caseInsensitive)
    }
}

// The account half of the contract. This client holds one signed-in person at
// a time per quilt, and this is everything it knows about them.

/// The person the session cookie names (`auth/me`, and the answer to both
/// sign-in posts). `email` is served only to the account that owns it.
struct TrustedPatch: Decodable, Hashable { let slug: String; let name: String? }

struct User: Decodable, Hashable, Identifiable {
    let id: String
    let username: String
    let displayName: String?
    let bio: String?
    let avatarUrl: String?
    let role: String?
    let email: String?
    /// The rest of the person's own record, which only `auth/me` carries and
    /// only the Settings sheet reads. Optional and defaulted so a user decoded
    /// from a sign-in answer — which carries none of them — is still a user,
    /// and so the memberwise initialiser the tests use keeps its shape.
    var links: [PatchLink]? = nil
    /// Web ADR 035: open on My Quilt rather than the whole quilt. Read once
    /// per launch (see `LaunchLens`), never re-asserted.
    var startOnMyQuilt: Bool? = nil
    /// Web ADR 037: keep patches that amended the lining out of this reader's
    /// discovery surfaces. The server applies it to the tree; the client only
    /// saves it and asks again.
    var hideAmendedLinings: Bool? = nil
    /// Web ADR 2026-10-20: keep patches that declared AI work out of this
    /// reader's quilt, map and events. Applied by the server, like the above.
    var hideAiWork: Bool? = nil
    /// The quilt-wide trusted-contributor grant (web ADR 2026-09-18): a
    /// suggestion from somebody holding it joins the quilt at once rather
    /// than waiting for an admin.
    var trustedContributor: Bool? = nil
    /// The unclaimed patches a per-patch grant reaches.
    var trustedPatches: [TrustedPatch]? = nil
    /// Set while the account is suspended (web v0.43.0). `auth/me` carries
    /// it; the sign-in answers do not, which is why a sign-in reads
    /// `auth/me` before it believes anything.
    var suspendedAt: String? = nil
    var isSuspended: Bool { !(suspendedAt ?? "").isEmpty }
    /// The name to print, the way a steward's is printed: what they filled in,
    /// or the handle with its at sign so a bare word is never mistaken for a
    /// display name nobody chose.
    var title: String { (displayName?.isEmpty == false ? displayName : nil) ?? handle }
    var handle: String { "@" + username }
    var avatar: URL? { (avatarUrl?.isEmpty == false) ? URL(string: avatarUrl!) : nil }
}

/// What a 200 from `auth/magic-link/verify` turned out to be.
enum SignInOutcome: Equatable {
    case signedIn(User)
    /// The address has no account yet. The token is the quilt's proof that
    /// this address answered its code, and it is spent by `auth/signup`.
    case usernameRequired(token: String)
    /// The address has no account, and this quilt takes new accounts by
    /// invitation only (web v0.38.0, `invite_only`).
    case inviteRequired
}

/// Both sign-in posts and `auth/me` answer at the same level: either the user
/// object itself or, for the address with no account, a status and a token. So
/// one type decodes both, and the shape is read afterwards rather than guessed
/// at from which endpoint was called.
struct SignInResponse: Decodable {
    let status: String?
    let signupToken: String?
    let user: User?
    private enum CodingKeys: String, CodingKey { case status, signupToken, user }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        status = try? container.decodeIfPresent(String.self, forKey: .status)
        signupToken = try? container.decodeIfPresent(String.self, forKey: .signupToken)
        // Tolerated rather than required: a quilt that wraps the user in
        // `{"user": …}` is read the same as one that does not.
        if let nested = try? container.decode(User.self, forKey: .user) { user = nested }
        else { user = try? User(from: decoder) }
    }
    func outcome() throws -> SignInOutcome {
        if status == "invite_required" { return .inviteRequired }
        if status == "username_required" {
            guard let token = signupToken, !token.isEmpty else { throw APIError.response }
            return .usernameRequired(token: token)
        }
        guard let user else { throw APIError.response }
        return .signedIn(user)
    }
}
