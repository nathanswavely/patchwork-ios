// SPDX-License-Identifier: MPL-2.0

import Foundation

// Help requests and volunteering (web v0.45.0, `helpRequests.js`,
// `helpVolunteer.js`; ADRs 2026-12-16 and 2026-11-11): what the server sends,
// what this app says about it, and what it sends back.
//
// The server decides how much of a request each reader holds (`view`) and
// which acts will work (`can`). Nothing here widens that: a field a view does
// not carry is absent, and the screens draw nothing for it.

// MARK: - A request

struct HelpArea: Decodable, Identifiable, Hashable {
    let id: String
    var name: String = ""
}

struct HelpPerson: Decodable, Identifiable, Hashable {
    let userId: String
    var username: String? = nil
    var displayName: String? = nil
    var accepted: Bool? = nil
    var given: Bool? = nil
    /// Set this patch to "nothing", so being asked does not ring them. Sent
    /// to a coordinator only.
    var quieted: Bool? = nil
    var id: String { userId }
    var name: String { [displayName, username].compactMap { $0 }.first { !$0.isEmpty } ?? "Somebody" }
    /// What their row says about them, once they are on the request.
    var word: String { given == true ? "Gave it" : accepted == true ? "Accepted" : "Asked" }
}

struct HelpRequest: Decodable, Identifiable, Hashable {
    struct Recipient: Decodable, Hashable {
        var name: String? = nil
        var contact: String? = nil
        var username: String? = nil
    }
    struct Mine: Decodable, Hashable {
        var accepted: Bool? = nil
        var given: Bool? = nil
    }
    /// The acts that will work now, as the server worked them out.
    struct Can: Decodable, Hashable {
        var review: Bool? = nil
        var decline: Bool? = nil
        var assign: Bool? = nil
        var accept: Bool? = nil
        var declineOffer: Bool? = nil
        var markGiven: Bool? = nil
        var confirm: Bool? = nil
        var notDone: Bool? = nil
        var withdraw: Bool? = nil
    }
    let id: String
    /// own, offered, helping, helped or coordinating.
    var view: String? = nil
    var kindName: String? = nil
    var areaName: String? = nil
    var state: String? = nil
    var description: String? = nil
    var wantedAt: String? = nil
    var wantedUntil: String? = nil
    var handsWanted: Int? = nil
    var erased: Bool? = nil
    var forPatch: Bool? = nil
    var unfilled: Bool? = nil
    var can: Can? = nil
    var address: String? = nil
    var declinedMessage: String? = nil
    var helpers: [HelpPerson]? = nil
    var recipient: Recipient? = nil
    var candidates: [HelpPerson]? = nil
    var myHelp: Mine? = nil

    var title: String { kindName ?? "Request" }
    var stateWord: String { HelpRequests.word(state) }
    var placesTaken: Int { (helpers ?? []).filter { $0.accepted == true }.count }

    /// Who it is for, as this reader may know it: a name, the patch for its
    /// own request, or nothing in a view that carries no recipient.
    func whoFor(patch: String) -> String? {
        let name = forPatch == true ? patch : recipient?.name ?? ""
        return name.isEmpty ? nil : name
    }

    /// When it is wanted, in the patch's zone. A bare date stays a date: it
    /// names a day, not an instant.
    func when(zone: TimeZone) -> String? {
        guard let from = HelpRequests.when(wantedAt, zone: zone) else { return nil }
        guard let until = HelpRequests.when(wantedUntil, zone: zone) else { return from }
        return "\(from) to \(until)"
    }

    /// The line a row carries under its title.
    func detail(zone: TimeZone) -> String {
        [areaName, when(zone: zone)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Those on it first, in the order they were put on, then those who
    /// could be: one list for a coordinator to tick.
    var choices: [HelpPerson] {
        let on = helpers ?? []
        let taken = Set(on.map(\.userId))
        return on + (candidates ?? []).filter { !taken.contains($0.userId) }
    }
}

enum HelpRequests {
    static let longestDescription = 2000
    static let longestAddress = 300
    static let longestName = 100
    static let longestContact = 200
    static let mostHands = 20
    static let mostDates = 31

    static func word(_ state: String?) -> String {
        switch state {
        case "received": return "New"
        case "open": return "Open"
        case "given": return "Given"
        case "confirmed": return "Done"
        case "declined": return "Declined"
        case "withdrawn": return "Withdrawn"
        default: return ""
        }
    }

    static func when(_ value: String?, zone: TimeZone) -> String? {
        guard let value, !value.isEmpty else { return nil }
        if value.count == 10 { return ProfileDate.day(value) }
        guard let date = PatchworkEvent.parseDate(value) else { return nil }
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// Where a volunteer stands on a request they were put on.
    static func helpingWord(_ request: HelpRequest) -> String {
        if request.state != "open" { return request.stateWord }
        if request.myHelp?.given == true { return "Given" }
        return request.myHelp?.accepted == true ? "Accepted" : "Waiting for your answer"
    }

    static func line(_ word: String, _ request: HelpRequest, zone: TimeZone) -> String {
        [word, request.detail(zone: zone)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    struct Glimpse: Identifiable, Equatable {
        let request: HelpRequest
        let detail: String
        var id: String { request.id }
    }

    /// The few a patch's profile shows a member: what waits on their answer,
    /// then what they are helping with, then what they asked for. Each only
    /// while it is not finished.
    static func glimpse(_ mine: MyHelpRequests, zone: TimeZone) -> [Glimpse] {
        var rows: [(rank: Int, row: Glimpse)] = []
        for request in mine.helping ?? [] where request.state == "open" && request.myHelp?.given != true {
            let accepted = request.myHelp?.accepted == true
            rows.append((accepted ? 1 : 0, Glimpse(request: request, detail: line(accepted ? "You are helping" : "Waiting for your answer", request, zone: zone))))
        }
        for request in mine.asked ?? [] where ["received", "open", "given"].contains(request.state ?? "") {
            let given = request.state == "given"
            rows.append((given ? 0 : 2, Glimpse(request: request, detail: line(given ? "Given, was it done?" : "You asked · \(request.stateWord)", request, zone: zone))))
        }
        // Stable, so two of one rank keep the server's order.
        return (0...2).flatMap { rank in rows.filter { $0.rank == rank }.map(\.row) }.prefix(3).map { $0 }
    }
}

struct HelpRequestPage: Decodable {
    var items: [HelpRequest]? = nil
    var nextCursor: String? = nil
    var counts: Counts? = nil
    struct Counts: Decodable, Equatable {
        var received: Int? = nil
        var open: Int? = nil
        var given: Int? = nil
    }
}
struct MyHelpRequests: Decodable {
    var asked: [HelpRequest]? = nil
    var helping: [HelpRequest]? = nil
}

/// A kind of help as somebody about to ask for it, or to take a request
/// down, reads it.
struct HelpAskingKind: Decodable, Identifiable, Hashable {
    let id: String
    var name: String = ""
    var description: String? = nil
    var guidelinesAsk: String? = nil
    var active: Bool? = nil
}
struct HelpAsking: Decodable {
    var kinds: [HelpAskingKind]? = nil
    var areas: [HelpArea]? = nil
}

// MARK: - Writing a request down

struct HelpRequestDraft: Equatable {
    /// Oneself, somebody who phoned, or the patch.
    enum For: Hashable { case me, person, patch }
    var who: For
    var name = ""
    var contact = ""
    var kindID = ""
    var areaID = ""
    var description = ""
    var address = ""
    var dates: [Date] = []
    var hands = 1

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The days asked for, as the server takes them, in the order entered.
    var days: [String] {
        dates.map { date in
            let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
    }

    var problem: String? {
        if kindID.isEmpty { return "Choose a help type." }
        if who == .person && Self.trimmed(name).isEmpty { return "Say who it is for." }
        if who == .person && Self.trimmed(contact).isEmpty { return "Say how to reach them." }
        if Self.trimmed(description).isEmpty { return who == .me ? "Say what you need." : "Say what is needed." }
        for (text, limit, field) in [(description, HelpRequests.longestDescription, "The description"), (address, HelpRequests.longestAddress, "The address"),
                                     (name, HelpRequests.longestName, "The name"), (contact, HelpRequests.longestContact, "The contact")]
        where Self.trimmed(text).unicodeScalars.count > limit {
            return "\(field) can be up to \(limit) characters."
        }
        if Set(days).count != days.count { return "A date is listed twice." }
        return nil
    }

    var body: HelpRequestBody {
        var body = HelpRequestBody(kindId: kindID, areaId: areaID.isEmpty ? nil : areaID, description: Self.trimmed(description),
                                   address: Self.trimmed(address), handsWanted: hands)
        let contact = Self.trimmed(contact)
        switch who {
        case .patch: body.forPatch = true
        // Left out, what they said last time stands.
        case .me: body.contact = contact.isEmpty ? nil : contact
        case .person: body.for = .init(name: Self.trimmed(name), contact: contact)
        }
        // One day is the request's own; several make a request each.
        if days.count > 1 { body.dates = days } else { body.wantedAt = days.first }
        return body
    }
}

struct HelpRequestBody: Encodable, Equatable {
    struct Person: Encodable, Equatable { let name: String; let contact: String }
    var kindId: String
    var areaId: String?
    var description: String
    var address: String
    var handsWanted: Int
    var contact: String? = nil
    var `for`: Person? = nil
    var forPatch: Bool? = nil
    var wantedAt: String? = nil
    var dates: [String]? = nil
}

/// One request, or one per day asked for.
struct HelpRequestMade: Decodable {
    var id: String? = nil
    var requests: [HelpRequest]? = nil
    var ids: [String] { requests?.map(\.id) ?? id.map { [$0] } ?? [] }
}

// MARK: - Volunteering

struct HelpQuestion: Decodable, Identifiable, Hashable {
    let id: String
    var prompt: String = ""
    var required: Bool? = nil
}

struct VolunteerKind: Decodable, Identifiable, Hashable {
    let id: String
    var name: String = ""
    var description: String? = nil
    var guidelinesVolunteer: String? = nil
    var questions: [HelpQuestion]? = nil
}

/// Somebody's own ask to volunteer for one kind of help.
struct VolunteerAsk: Decodable, Hashable, Identifiable {
    struct Area: Decodable, Hashable {
        /// Nil where the patch kept no areas when they asked.
        var areaId: String? = nil
        var areaName: String? = nil
        var status: String? = nil
        /// On a declined area, when it may be asked for again.
        var askAgainAfter: String? = nil
        var declined: Bool { status == "declined" }
    }
    struct Answer: Decodable, Hashable {
        var questionId: String? = nil
        var prompt: String? = nil
        var answer: String? = nil
    }
    let kindId: String
    var kindName: String? = nil
    /// The kind stopped taking asks: this one can only be paused or left.
    var closed: Bool? = nil
    var paused: Bool? = nil
    /// The listing choice for the membership a yes makes; nil if never said.
    var visible: Bool? = nil
    var areas: [Area]? = nil
    var answers: [Answer]? = nil
    var id: String { kindId }
}

struct Volunteering: Decodable {
    struct Viewer: Decodable, Hashable {
        var signedIn: Bool? = nil
        var member: Bool? = nil
        var banned: Bool? = nil
        var coordinates: Bool? = nil
    }
    var kinds: [VolunteerKind]? = nil
    var areas: [HelpArea]? = nil
    var mine: [VolunteerAsk]? = nil
    var viewer: Viewer? = nil

    var coordinates: Bool { viewer?.coordinates == true }
    /// Approved for something: the only people put on a request.
    var volunteers: Bool {
        viewer?.member == true && (mine ?? []).contains { ($0.areas ?? []).contains { $0.status == "active" } }
    }
    /// Asks for kinds no longer offered, each still its asker's to leave.
    var closedAsks: [VolunteerAsk] {
        let offered = Set((kinds ?? []).map(\.id))
        return (mine ?? []).filter { $0.closed == true || !offered.contains($0.kindId) }
    }
    func with(_ ask: VolunteerAsk?, for kind: String) -> Volunteering {
        var copy = self
        copy.mine = (mine ?? []).filter { $0.kindId != kind } + (ask.map { [$0] } ?? [])
        return copy
    }
}

struct VolunteerDraft: Equatable {
    static let longestAnswer = 1000
    var areaIDs: Set<String> = []
    var answers: [String: String] = [:]

    /// A declined area starts unticked: naming it again, once its wait is
    /// over, puts it back in front of a coordinator.
    init(kind: VolunteerKind, mine: VolunteerAsk?) {
        areaIDs = Set((mine?.areas ?? []).filter { !$0.declined }.compactMap(\.areaId))
        for question in kind.questions ?? [] {
            answers[question.id] = (mine?.answers ?? []).first { $0.questionId == question.id }?.answer ?? ""
        }
    }

    /// The whole ask, every time.
    func body(_ kind: VolunteerKind, areas: [HelpArea], visible: Bool? = nil, askAgain: Bool = false) -> VolunteerBody {
        VolunteerBody(areaIds: areas.filter { areaIDs.contains($0.id) }.map(\.id),
                      answers: (kind.questions ?? []).map {
                          .init(questionId: $0.id, answer: (answers[$0.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
                      }, visible: visible, askAgain: askAgain)
    }

    func problem(_ kind: VolunteerKind, areas: [HelpArea], mine: VolunteerAsk?) -> String? {
        let body = body(kind, areas: areas)
        // The server keeps a declined area, and an approval from before the
        // patch had areas, whatever is sent.
        let kept = (mine?.areas ?? []).contains { $0.declined || VolunteerStanding.beforeAreas($0, areas) }
        if !areas.isEmpty && body.areaIds.isEmpty && !kept { return "Choose at least one area." }
        for (question, answer) in zip(kind.questions ?? [], body.answers) {
            if question.required == true && answer.answer.isEmpty { return "Answer the required questions." }
            if answer.answer.unicodeScalars.count > Self.longestAnswer { return "Answers can be up to \(Self.longestAnswer) characters." }
        }
        return nil
    }
}

struct VolunteerBody: Encodable, Equatable {
    struct Answer: Encodable, Equatable { let questionId: String; let answer: String }
    var areaIds: [String]
    var answers: [Answer]
    /// Nil is left out, and keeps what is stored.
    var visible: Bool?
    var askAgain: Bool
}

/// Where an ask stands, a line for each area.
struct VolunteerStanding: Equatable, Identifiable {
    let name: String
    let word: String
    /// The day a declined area may be asked for again.
    var again: String? = nil
    var id: String { name + "|" + word }
    var status: String { again.map { "\(word), ask again after \($0)" } ?? word }

    /// An approval given before the patch kept areas, for no one area.
    static func beforeAreas(_ row: VolunteerAsk.Area, _ areas: [HelpArea]) -> Bool {
        !areas.isEmpty && row.areaId == nil && row.status == "active"
    }

    /// In the patch's order, then areas the page does not list, then the
    /// one with no area.
    static func rows(_ ask: VolunteerAsk?, areas: [HelpArea]) -> [VolunteerStanding] {
        let rows = ask?.areas ?? []
        func line(_ name: String, _ row: VolunteerAsk.Area) -> VolunteerStanding {
            let word = beforeAreas(row, areas) ? "Approved before areas, not for any one area"
                : row.status == "active" ? "Approved" : row.declined ? "Declined" : "Waiting"
            return VolunteerStanding(name: name, word: word, again: row.declined ? ProfileDate.day(row.askAgainAfter) : nil)
        }
        let listed = areas.compactMap { area in rows.first { $0.areaId == area.id }.map { line(area.name, $0) } }
        let known = Set(areas.map(\.id))
        let elsewhere = rows.filter { row in row.areaId.map { !known.contains($0) } ?? false && !(row.areaName ?? "").isEmpty }
            .map { line($0.areaName ?? "", $0) }
        return listed + elsewhere + rows.filter { $0.areaId == nil }.map { line("", $0) }
    }

    /// A patch with no areas has one row, asked for again only by saying so.
    static func offersAskAgain(_ ask: VolunteerAsk?, areas: [HelpArea]) -> Bool {
        guard areas.isEmpty, let row = (ask?.areas ?? []).first(where: { $0.areaId == nil }) else { return false }
        return row.declined && (row.askAgainAfter ?? "").isEmpty
    }
}

// MARK: - The coordinators' side

/// One area somebody asked to volunteer in.
struct VolunteerQueueRow: Decodable, Identifiable, Hashable {
    let id: String
    var kindId: String? = nil
    var kindName: String? = nil
    var areaId: String? = nil
    var areaName: String? = nil
    var status: String? = nil
    var userId: String? = nil
    var username: String? = nil
    var displayName: String? = nil
    var isMember: Bool? = nil
    var paused: Bool? = nil
    var kindClosed: Bool? = nil
    var declinedBefore: Bool? = nil
    var answers: [VolunteerAsk.Answer]? = nil
    var name: String { [displayName, username].compactMap { $0 }.first { !$0.isEmpty } ?? "Somebody" }
}

struct VolunteerQueuePage: Decodable {
    struct Counts: Decodable {
        var pending: Int? = nil
        var active: Int? = nil
        var pendingPeople: Int? = nil
        var activePeople: Int? = nil
        var waiting: Int { pendingPeople ?? pending ?? 0 }
        var approved: Int { activePeople ?? active ?? 0 }
    }
    var items: [VolunteerQueueRow]? = nil
    var nextCursor: String? = nil
    var counts: Counts? = nil
}

/// One person's ask for one kind: who they are and what they answered said
/// once, with a row to answer for each area.
struct VolunteerCard: Identifiable, Equatable {
    let id: String
    var rows: [VolunteerQueueRow]
    var first: VolunteerQueueRow { rows[0] }

    static func cards(_ items: [VolunteerQueueRow], areas: [HelpArea]) -> [VolunteerCard] {
        var cards: [VolunteerCard] = []
        for item in items {
            let key = "\(item.userId ?? "")|\(item.kindId ?? "")"
            if let at = cards.firstIndex(where: { $0.id == key }) { cards[at].rows.append(item) }
            else { cards.append(VolunteerCard(id: key, rows: [item])) }
        }
        let place = Dictionary(areas.enumerated().map { ($0.element.id, $0.offset) }) { first, _ in first }
        func at(_ row: VolunteerQueueRow) -> Int { row.areaId.flatMap { place[$0] } ?? areas.count }
        return cards.map { card in
            var card = card
            card.rows = card.rows.enumerated().sorted { (at($0.element), $0.offset) < (at($1.element), $1.offset) }.map(\.element)
            return card
        }
    }
}

enum VolunteerAnswer: String {
    case approve, decline

    /// What is asked before it is sent, or nil to send at once: a yes makes
    /// somebody a member, and a no to somebody approved ends what they do.
    func confirmation(_ row: VolunteerQueueRow) -> (prompt: String, label: String)? {
        switch self {
        case .approve where row.isMember != true: return ("This makes them a member.", "Make them a member")
        case .decline where row.status == "active":
            return (row.isMember == true ? "They stay a member." : "This ends their approval.", "End their volunteering")
        default: return nil
        }
    }
}

// MARK: - The calls

private struct HelpReviewBody: Encodable { let action: String; var message: String? = nil }
private struct HelpersBody: Encodable { let userIds: [String] }
private struct PauseBody: Encodable { let paused: Bool }
private struct VolunteerAnswerBody: Encodable { let answer: String }

extension PatchworkAPI {
    func volunteering(slug: String) async throws -> Volunteering { try await get("nodes/\(slug)/help/volunteering") }
    func volunteer(slug: String, kind: String, _ body: VolunteerBody) async throws -> VolunteerAsk {
        try await put("nodes/\(slug)/help/kinds/\(kind)/volunteer", body: body)
    }
    func pauseVolunteering(slug: String, kind: String, _ paused: Bool) async throws -> VolunteerAsk {
        try await post("nodes/\(slug)/help/kinds/\(kind)/volunteer/pause", body: PauseBody(paused: paused))
    }
    func stepBack(slug: String, kind: String) async throws { try await deleteVoid("nodes/\(slug)/help/kinds/\(kind)/volunteer") }

    func volunteerQueue(slug: String, status: String, limit: Int = 50, after: String? = nil) async throws -> VolunteerQueuePage {
        try await get("nodes/\(slug)/help/volunteers", query: Self.helpQuery("status", status, limit: limit, after: after))
    }
    func answerVolunteer(slug: String, area: String, _ answer: VolunteerAnswer) async throws {
        try await postVoid("nodes/\(slug)/help/volunteer-areas/\(area)/answer", body: VolunteerAnswerBody(answer: answer.rawValue))
    }

    func helpAsking(slug: String) async throws -> HelpAsking { try await get("nodes/\(slug)/help/asking") }
    /// The setup, which only a coordinator or an admin is answered.
    func helpSetup(slug: String) async throws -> HelpAsking { try await get("nodes/\(slug)/help") }
    func requestHelp(slug: String, _ body: HelpRequestBody) async throws -> HelpRequestMade {
        try await post("nodes/\(slug)/help/requests", body: body)
    }
    func helpRequests(slug: String, state: String, limit: Int = 50, after: String? = nil) async throws -> HelpRequestPage {
        try await get("nodes/\(slug)/help/requests", query: Self.helpQuery("state", state, limit: limit, after: after))
    }
    func myHelpRequests(slug: String) async throws -> MyHelpRequests { try await get("nodes/\(slug)/help/requests/mine") }
    func helpRequest(_ id: String) async throws -> HelpRequest { try await get("help/requests/\(id)") }

    func reviewHelp(_ id: String, open: Bool, message: String? = nil) async throws {
        try await postVoid("help/requests/\(id)/review", body: HelpReviewBody(action: open ? "open" : "decline", message: message))
    }
    func setHelpers(_ id: String, _ people: [String]) async throws {
        try await sendVoid("PUT", "help/requests/\(id)/helpers", body: HelpersBody(userIds: people))
    }
    /// accept, decline, given, confirm, not-done or withdraw.
    func helpAct(_ id: String, _ act: String) async throws { try await postVoid("help/requests/\(id)/\(act)") }

    private static func helpQuery(_ name: String, _ value: String, limit: Int, after: String?) -> [URLQueryItem] {
        var query = [URLQueryItem(name: name, value: value), URLQueryItem(name: "limit", value: String(limit))]
        if let after, !after.isEmpty { query.append(URLQueryItem(name: "after", value: after)) }
        return query
    }
}
