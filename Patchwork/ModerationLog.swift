// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// What a patch's admins did to keep order (web ADR 2026-12-08,
// `PatchModerationLog.svelte`). The room's, like the noticeboard it is
// reached from. Something taken down never says whose it was or what it
// said, and no line says a report was made.

struct ModerationEntry: Decodable, Identifiable, Hashable {
    struct Person: Decodable, Hashable {
        var name: String? = nil
        var username: String? = nil
    }
    struct Vote: Decodable, Hashable {
        let id: String
        var title: String? = nil
    }
    let id: String
    var at: String? = nil
    var kind: String = ""
    var actor: Person? = nil
    /// An instance admin with no role here, whom the server never names.
    var byInstanceAdmin: Bool? = nil
    var subject: Person? = nil
    var proposal: Vote? = nil
    var bannedUntil: String? = nil
    var ended: Bool? = nil
    var noticeId: String? = nil

    private static func name(_ person: Person?) -> String {
        [person?.name, person?.username].compactMap { $0 }.first { !$0.isEmpty } ?? "Somebody"
    }

    /// One sentence, or nil for a kind this app does not know.
    var line: String? {
        let who = byInstanceAdmin == true ? "An instance admin" : actor == nil ? "An admin" : Self.name(actor)
        let subject = Self.name(subject)
        switch kind {
        case "removed":
            return proposal != nil ? "The members voted to remove \(subject)." : "\(who) removed \(subject)."
        case "banned":
            let until = ProfileDate.day(bannedUntil).map { " until \($0)" } ?? ""
            return proposal != nil ? "The members voted to ban \(subject)\(until)." : "\(who) banned \(subject)\(until)."
        case "ban_lifted": return "\(who) lifted \(subject)’s ban."
        case "ban_ended": return "\(subject)’s ban ran out."
        case "interim_ban": return "\(who) banned \(subject) while the members vote on removing them."
        case "interim_ban_lifted": return "The vote on removing \(subject) did not carry, so their ban was lifted."
        case "notice_removed": return "\(who) took down a notice."
        case "reply_removed": return "\(who) took down a reply to a notice."
        case "replies_closed": return "\(who) closed replies on a notice."
        case "notice_labelled": return "\(who) marked a notice as made with AI."
        case "comment_removed": return "\(who) took down a comment on a proposal."
        default: return nil
        }
    }

    /// The vote's door, in the web's words.
    var voteLabel: String? {
        guard let proposal else { return nil }
        let title = (proposal.title ?? "").isEmpty ? nil : proposal.title
        return kind == "comment_removed" ? title ?? "The proposal" : "The vote: \(title ?? "the proposal")"
    }
}

struct ModerationLogPage: Decodable {
    var items: [ModerationEntry]? = nil
    var nextCursor: String? = nil
    var earliestAt: String? = nil
}

extension PatchworkAPI {
    func moderationLog(slug: String, after cursor: String?) async throws -> ModerationLogPage {
        try await get("nodes/\(slug)/moderation-log", query: Self.pageQuery(after: cursor))
    }
}

struct ModerationLogView: View {
    let quilt: Quilt
    let slug: String
    var close: (() -> Void)? = nil
    @EnvironmentObject private var session: QuiltSession
    @State private var entries: [ModerationEntry]?
    @State private var cursor = ""
    @State private var earliest: String?
    @State private var loadingMore = false
    @State private var failure: String?

    var body: some View {
        List {
            Group {
                Section {
                    Text("What this patch’s admins did to keep order, newest first. Only its admins and members can read it. Removed posts are listed without who wrote them or what they said.")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Section {
                    if let entries {
                        if entries.isEmpty {
                            Text("No removals, bans or takedowns to show.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                                .accessibilityIdentifier("moderationEmpty")
                        }
                        ForEach(entries) { entry in if let line = entry.line { row(entry, line) } }
                        if !cursor.isEmpty {
                            Button { Task { await load(more: true) } } label: {
                                Text(loadingMore ? "Loading…" : "Older entries").font(Font.pw.subheadlineMedium)
                                    .inkAction("arrow.down").tapTarget()
                            }
                            .buttonStyle(.plain)
                            .disabled(loadingMore)
                        }
                    } else if failure == nil {
                        ProgressView("Loading the moderation log…")
                    }
                    if let failure {
                        Text(failure).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        Button("Try again") { Task { await load(more: entries != nil) } }
                            .buttonStyle(.plain).font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                    }
                } footer: {
                    if let day = ProfileDate.day(earliest) {
                        Text("Earliest entry: \(day).").font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                    }
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Moderation log").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .task { if entries == nil { await load() } }
        .refreshable { await load() }
    }

    private func row(_ entry: ModerationEntry, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line).font(Font.pw.body).foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let day = ProfileDate.day(entry.at) { Text(day).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted) }
                if entry.ended == true { NoticePill(text: "ended") }
            }
            if let label = entry.voteLabel, let proposal = entry.proposal {
                NavigationLink { ProposalDetailView(quilt: quilt, initial: Proposal(id: proposal.id, title: ""), close: close) } label: {
                    Text(label).font(Font.pw.subheadlineMedium).foregroundStyle(Color.pwText)
                }
            } else if let notice = entry.noticeId, !notice.isEmpty {
                NavigationLink { NoticeDetailView(quilt: quilt, initial: Notice(id: notice), close: close) } label: {
                    Text("The notice").font(Font.pw.subheadlineMedium).foregroundStyle(Color.pwText)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("moderationRow")
    }

    private func load(more: Bool = false) async {
        guard !loadingMore else { return }
        loadingMore = more
        defer { loadingMore = false }
        do {
            let page = try await PatchworkAPI(base: quilt.url).moderationLog(slug: slug, after: more ? cursor : nil)
            entries = more ? Noticeboard.appending(page.items ?? [], to: entries ?? []) : page.items ?? []
            cursor = page.nextCursor ?? ""
            earliest = page.earliestAt
            failure = nil
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            guard !Task.isCancelled else { return }
            failure = more ? "Older entries could not be loaded." : "The moderation log could not be loaded."
        }
    }
}
