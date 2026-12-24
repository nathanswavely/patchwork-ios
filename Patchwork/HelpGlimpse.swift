// SPDX-License-Identifier: MPL-2.0

import SwiftUI

/// "Lend a hand" on a patch's profile, for its members and admins (web
/// `PatchGlimpseHelp.svelte`). What is theirs to answer or wait on comes
/// first; under it a coordinator sees who is asking, and everybody else
/// where their own volunteering stands. With nothing to say it is not drawn.
struct HelpGlimpse: Equatable {
    struct Line: Identifiable, Equatable {
        let id: String
        let title: String
        let detail: String
        /// The request it opens, or else the section.
        var request: String? = nil
        var section: HelpSection = .volunteer
    }
    var lines: [Line] = []
    /// What waits on a coordinator, or the way to sign up.
    var act: String?
    var section: HelpSection?
    /// What the patch takes volunteers for, where nothing else is said.
    var kinds = ""

    static func make(_ data: Volunteering, mine: MyHelpRequests?, review: HelpRequestPage?, waiting: VolunteerQueuePage?,
                     patch: String, zone: TimeZone) -> HelpGlimpse? {
        let asks = data.mine ?? []
        let kinds = data.kinds ?? []
        let theirs = mine.map { HelpRequests.glimpse($0, zone: zone) } ?? []
        let toReview = review?.counts?.received ?? 0
        let asking = waiting?.counts?.waiting ?? 0
        guard !kinds.isEmpty || !theirs.isEmpty || toReview > 0 else { return nil }
        var made = HelpGlimpse()
        made.lines = theirs.map { Line(id: $0.id, title: $0.request.title, detail: $0.detail, request: $0.id) }
        if toReview > 0 {
            let shown = Set(made.lines.map(\.id))
            made.lines += (review?.items ?? []).filter { !shown.contains($0.id) }.prefix(2).map { item in
                Line(id: item.id, title: item.whoFor(patch: patch).map { "\(item.title) for \($0)" } ?? item.title,
                     detail: item.detail(zone: zone), request: item.id)
            }
        } else if asking > 0 {
            made.lines += VolunteerCard.cards(waiting?.items ?? [], areas: data.areas ?? []).prefix(2).map { card in
                let areas = card.rows.compactMap(\.areaName).filter { !$0.isEmpty }.joined(separator: ", ")
                return Line(id: card.id, title: card.first.name,
                            detail: [card.first.kindName ?? "", areas].filter { !$0.isEmpty }.joined(separator: " · "), section: .volunteers)
            }
        } else if !asks.isEmpty {
            made.lines += asks.map { ask in
                let stands = VolunteerStanding.rows(ask, areas: data.areas ?? [])
                    .map { $0.name.isEmpty ? $0.word : "\($0.name), \($0.word.lowercased())" }.joined(separator: " · ")
                return Line(id: "ask-\(ask.kindId)", title: ask.kindName ?? "", detail: stands)
            }
        } else if theirs.isEmpty {
            made.kinds = kinds.map(\.name).joined(separator: ", ")
        }
        if toReview > 0 { made.act = "\(toReview) asking for a hand"; made.section = .requests }
        else if asking > 0 { made.act = "\(asking) asking to volunteer"; made.section = .volunteers }
        else if !kinds.isEmpty && asks.isEmpty { made.act = "Sign up"; made.section = .volunteer }
        return made
    }

    /// A room that would not open is not announced on the patch's page.
    static func load(api: PatchworkAPI, patch: Patch, asks: Bool, zone: TimeZone) async -> HelpGlimpse? {
        guard let data = try? await api.volunteering(slug: patch.slug) else { return nil }
        // Only a volunteer is put on a request, and only a patch whose
        // members may ask has asks of theirs to show.
        async let mine = asks || !(data.mine ?? []).isEmpty ? try? api.myHelpRequests(slug: patch.slug) : nil
        async let review = data.coordinates ? try? api.helpRequests(slug: patch.slug, state: "received", limit: 2) : nil
        async let waiting = data.coordinates && !(data.kinds ?? []).isEmpty
            ? try? api.volunteerQueue(slug: patch.slug, status: "pending", limit: 6) : nil
        return make(data, mine: await mine, review: await review, waiting: await waiting, patch: patch.name, zone: zone)
    }
}

struct HelpGlimpseSection: View {
    let quilt: Quilt
    let patch: Patch
    let glimpse: HelpGlimpse
    let close: () -> Void
    let changed: () -> Void

    private func desk(_ section: HelpSection?) -> some View {
        LendAHandView(quilt: quilt, patch: patch, opening: section, close: close, changed: changed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            GlimpseHeading(title: "Lend a hand") { desk(nil) }
            ForEach(glimpse.lines) { line in
                if let request = line.request {
                    NavigationLink { HelpRequestView(quilt: quilt, id: request, patch: patch, close: close, changed: changed) } label: {
                        HelpRow(title: line.title, detail: line.detail)
                    }
                    .accessibilityIdentifier("helpChip")
                } else {
                    NavigationLink { desk(line.section) } label: { HelpRow(title: line.title, detail: line.detail) }
                        .accessibilityIdentifier("helpChip")
                }
            }
            if !glimpse.kinds.isEmpty { Text(glimpse.kinds).foregroundStyle(Color.pwTextMuted) }
            if let act = glimpse.act {
                NavigationLink { desk(glimpse.section) } label: { Text(act).font(Font.pw.subheadlineMedium).inkAction("chevron.right").tapTarget() }
                    .accessibilityIdentifier("helpGlimpseAct")
            }
        }
    }
}
