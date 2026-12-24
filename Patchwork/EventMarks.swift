// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// What an event says about itself beyond when and where, and what a reader
// may mark on one: cancelled (web ADR 2026-12-23), paid (2026-12-09), going
// (2026-12-08), and a patch's events muted (2026-12-17). With the calendar
// square a row leads with (`EventListRow.svelte`).

// MARK: - The calendar square

/// `eventDateParts`: a date in the event's own zone, in three parts. The
/// month carries the year when it is not this one, because a list row
/// outlives the year it was written in.
struct EventDateParts: Equatable {
    let weekday: String
    let day: String
    let month: String
    init(_ date: Date, zone: TimeZone, now: Date = Date()) {
        func part(_ template: String) -> String {
            let formatter = DateFormatter()
            formatter.timeZone = zone
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let calendar = EventRepeat.calendar(zone)
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        weekday = part("EEE")
        day = String(calendar.component(.day, from: date))
        month = part(sameYear ? "MMM" : "MMM y")
    }
}

/// The weekday, the day and the month in a small square, with the time
/// under it. A reader in another zone is told the zone too.
struct EventDateSquare: View {
    let event: PatchworkEvent
    @ScaledMetric(relativeTo: .caption2) private var width: CGFloat = 54
    var body: some View {
        if let date = event.date {
            let parts = EventDateParts(date, zone: event.zone)
            VStack(spacing: 4) {
                VStack(spacing: 0) {
                    // Ink, not the web's rust: the tint means "press this".
                    Text(parts.weekday).textCase(.uppercase).font(Font.pw.caption2Semibold).foregroundStyle(Color.pwText)
                    Text(parts.day).font(Font.pw.title3).foregroundStyle(Color.pwText)
                    Text(parts.month).textCase(.uppercase).font(Font.pw.caption2Semibold).foregroundStyle(Color.pwTextMuted)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.vertical, 4).padding(.horizontal, 2)
                .frame(maxWidth: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.pwBorder))
                Text(event.clockLabel(date)).font(Font.pw.caption2).foregroundStyle(Color.pwTextMuted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: width)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(event.shortDateLabel)
        }
    }
}

extension PatchworkEvent {
    /// "8:00 PM", with the zone beside it for a reader somewhere else.
    func clockLabel(_ date: Date, device: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = zone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let time = formatter.string(from: date)
        guard EventPosting.zoneDiffers(zone, from: device, at: date), let short = zone.abbreviation(for: date) else { return time }
        return "\(time) \(short)"
    }

    /// Whether the last moment of it has passed: the server takes no going
    /// mark after that.
    func over(now: Date = Date()) -> Bool {
        guard let end = endDate ?? date else { return false }
        return end < now
    }

    /// "Paid", or nothing: an event with no answer never reads as free, and
    /// a word a later release adds is not guessed at.
    var admissionLabel: String? { admission == "paid" ? "Paid" : nil }

    /// The name line of a row: the host, then two co-hosts, and a count for
    /// the rest. The event's page names them all.
    /// On a patch's own calendar (`on`) an event it hosts alone names
    /// nobody: the reader is already standing there.
    func hostsLine(on slug: String? = nil) -> (names: String, more: Int)? {
        guard let nodeName, !nodeName.isEmpty else { return nil }
        let others = coHosts ?? []
        if let slug, slug == nodeSlug, others.isEmpty { return nil }
        return (([nodeName] + others.prefix(2).map(\.name)).joined(separator: " · "), max(others.count - 2, 0))
    }
}

/// The quiet facts a row states about its event, wherever a list draws one,
/// each only when the server stated it. "Paid" is not among them: that is
/// said on the event's own page alone.
struct EventRowFacts: View {
    let event: PatchworkEvent
    var body: some View {
        if event.cancelled { CancelledPill() }
        EventTierChip(event: event)
        if event.viewerGoing == true { EventBadge(text: "Going") }
        if let repeats = event.repeats?.label { EventBadge(text: repeats) }
        if AIUse.generated(event.aiUse) || AIUse.generated(event.imageAi) { MadeWithAITag() }
    }
    /// Whether any of it would draw, so a row without facts has no gap.
    static func any(_ event: PatchworkEvent) -> Bool {
        event.cancelled || event.tierLabel != nil || event.viewerGoing == true || event.repeats?.label != nil
            || AIUse.generated(event.aiUse) || AIUse.generated(event.imageAi)
    }
}

/// "Cancelled", with its colour in the fill and its word in ink.
struct CancelledPill: View {
    var body: some View {
        Text("Cancelled").chipFace(fill: Color.pwDestructive.opacity(0.22))
            .accessibilityIdentifier("eventCancelled")
    }
}

extension Text {
    /// A called-off event's title, wherever it is drawn.
    func calledOff(_ off: Bool) -> Text { off ? strikethrough().foregroundStyle(Color.pwTextMuted) : self }
}

// MARK: - Going

enum Going {
    /// Who is offered the mark: a signed-in reader of a published event that
    /// has not ended — and anybody already holding one, so it can be let go.
    static func offered(_ event: PatchworkEvent, signedIn: Bool, now: Date = Date()) -> Bool {
        guard signedIn, event.status == "active", event.viewerGoing != nil else { return false }
        return event.viewerGoing == true || !event.over(now: now)
    }
    static func label(_ going: Bool) -> String { going ? "Going" : "I’m going" }
    static func note(_ going: Bool) -> String {
        (going ? "On" : "Adds this to") + " your My Quilt events and calendar feed. Hosts see a count, never your name."
    }
    /// The host side's count, zero included. The server sends the number to
    /// nobody else.
    static func count(_ n: Int) -> String {
        switch n {
        case 0: return "Nobody has said they are going yet."
        case 1: return "1 person says they are going."
        default: return "\(n) people say they are going."
        }
    }
    static let countNote = "Only hosts see this number. Nobody sees names."
}

extension PatchworkAPI {
    /// The reader's own mark. Both verbs answer the same whether or not it
    /// was there already.
    func setGoing(_ going: Bool, event id: String) async throws {
        if going { try await sendVoid("PUT", "events/\(id)/going", body: NoBody()) }
        else { try await deleteVoid("events/\(id)/going") }
    }
    /// The cancelled mark, made or taken back. The row stays either way.
    func setCancelled(_ cancelled: Bool, event id: String) async throws {
        try await sendVoid("PATCH", "events/\(id)", body: ["cancelled": cancelled])
    }
    /// An imported event made an ordinary one: its feed stops writing to it.
    func detachEvent(id: String) async throws { try await postVoid("events/\(id)/detach") }
}

// MARK: - Muting a patch's events

/// A patch whose events the reader left out of the whole-quilt Events list.
/// Nothing else reads a mute: not My Quilt, not the patch's own calendar.
struct MutedPatch: Decodable, Identifiable, Hashable {
    let nodeId: String
    let slug: String
    let name: String
    var mutedAt: String? = nil
    var id: String { nodeId }
}

struct MutedPage: Decodable { let items: [MutedPatch]? }

extension PatchworkAPI {
    func mutedPatches() async throws -> [MutedPatch] {
        let page: MutedPage = try await get("users/me/muted-patches")
        return page.items ?? []
    }
    func muteEvents(node id: String) async throws { try await sendVoid("PUT", "users/me/muted-patches/\(id)", body: NoBody()) }
    func unmuteEvents(node id: String) async throws { try await deleteVoid("users/me/muted-patches/\(id)") }
}

/// The foot of the whole-quilt Events list: every muted patch, each with the
/// way to take it back, where a mute has its only effect.
struct MutedPatchesSection: View {
    @EnvironmentObject private var session: QuiltSession
    @State private var failure: String?
    var body: some View {
        if let muted = session.mutedPatches, !muted.isEmpty {
            Section {
                DisclosureGroup {
                    ForEach(muted) { patch in
                        HStack {
                            Text(patch.name).font(Font.pw.body).foregroundStyle(Color.pwText)
                            Spacer()
                            Button { unmute(patch) } label: { Text("Unmute").font(Font.pw.subheadlineMedium).tapTarget() }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Unmute \(patch.name)")
                                .accessibilityIdentifier("unmuteEvents")
                        }
                    }
                    if let failure { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
                } label: {
                    Text(muted.count == 1 ? "1 muted patch" : "\(muted.count) muted patches")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                }
                .tint(Color.pwTextMuted)
                .accessibilityIdentifier("mutedPatches")
            }
        }
    }
    private func unmute(_ patch: MutedPatch) {
        failure = nil
        Task {
            do { try await session.setMuted(false, id: patch.nodeId, slug: patch.slug, name: patch.name) }
            catch { failure = ProposalDetailView.sentence(error, fallback: "Could not change this") }
        }
    }
}
