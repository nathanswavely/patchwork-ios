// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// Blocking a person (web PR #494, ADR "a block is the reader's, not the
// room's"). A block is the reader's own: it folds away what the blocked
// person writes on noticeboards and under proposals, for this reader only,
// and keeps it out of their notifications. The server does the hiding — it
// sends the row with its id, author and place and no words, marked
// `hidden_by_block` — and this client draws one muted line where the words
// would be. Proposals, votes, elections and public pages are never hidden.
//
// Here: the person on the blocked list, the three calls, the words, the
// sheet that asks first, the line that stands in, and Settings' own page.

// MARK: - The list's row

/// One person on the reader's blocked list (`GET users/me/blocked`).
struct BlockedPerson: Decodable, Identifiable, Hashable {
    var userId: String
    var username: String = ""
    var displayName: String = ""
    var avatarUrl: String = ""
    var blockedAt: String = ""
    var id: String { userId }

    init(userId: String, username: String = "", displayName: String = "", avatarUrl: String = "", blockedAt: String = "") {
        self.userId = userId; self.username = username; self.displayName = displayName
        self.avatarUrl = avatarUrl; self.blockedAt = blockedAt
    }

    private enum CodingKeys: String, CodingKey { case userId, username, displayName, avatarUrl, blockedAt }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String { ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "" }
        userId = text(.userId); username = text(.username); displayName = text(.displayName)
        avatarUrl = text(.avatarUrl); blockedAt = text(.blockedAt)
    }

    /// The web's `display_name || username`.
    var name: String {
        let display = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return display.isEmpty ? username : display
    }
    var initial: String { String((name.isEmpty ? "?" : name).prefix(1)).uppercased() }
    var avatar: URL? {
        guard let url = URL(string: avatarUrl.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
        return url
    }
    /// "@imani · blocked Dec 4, 2026", or the handle alone where the date
    /// will not read.
    var metaLine: String { Blocking.meta(username: username, blockedAt: blockedAt) }
}

/// The whole list, unpaged: it is one reader's own, a few rows in any real use.
struct BlockedPage: Decodable {
    var items: [BlockedPerson] = []
    private enum CodingKeys: String, CodingKey { case items }
    init(items: [BlockedPerson]) { self.items = items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = ((try? c.decodeIfPresent([BlockedPerson].self, forKey: .items)) ?? nil) ?? []
    }
}

// MARK: - The calls

extension PatchworkAPI {
    /// `PUT users/me/blocked/{id}`. Idempotent; yourself is a 400, and an
    /// unknown or deleted account a 404.
    func block(_ id: String) async throws { try await sendVoid("PUT", "users/me/blocked/\(id)", body: NoBody()) }
    /// `DELETE users/me/blocked/{id}`. Idempotent.
    func unblock(_ id: String) async throws { try await deleteVoid("users/me/blocked/\(id)") }
    /// `GET users/me/blocked`, newest first.
    func blockedPeople() async throws -> [BlockedPerson] {
        let page: BlockedPage = try await get("users/me/blocked")
        return page.items
    }
}

// MARK: - The words

enum Blocking {
    static func trigger(_ name: String) -> String { "Block \(name)" }
    static func question(_ name: String) -> String { "Block \(name)?" }
    /// What a block does, in the web's sheet's words.
    static func whatItDoes(_ name: String) -> String {
        "You won’t see what \(name) writes on noticeboards or under proposals, and it won’t reach your notifications. \(name) won’t see your contact card. \(name) isn’t told."
    }
    /// And what it does not.
    static func whatItLeaves(_ name: String) -> String {
        "Proposals, votes and elections still show in full. If you share a patch, \(name) is still in it: leaving the patch is how you stop sharing a room."
    }
    static func alsoReport(_ name: String) -> String { "Also report \(name) to this quilt’s stewards" }
    static func done(_ name: String) -> String { "You blocked \(name)." }
    static func undone(_ name: String) -> String { "You unblocked \(name)." }
    /// The line that stands where their words would be. Where the name is a
    /// door it follows `hiddenLead` on its own; elsewhere it is one sentence.
    static let hiddenLead = "Hidden. You blocked"
    static func hiddenLine(_ name: String) -> String { "\(hiddenLead) \(name)." }

    static let settingsTitle = "Blocked people"
    static let settingsDetail = "People whose writing is hidden"
    static let settingsIntro = "Blocking hides what a person writes on noticeboards and under proposals, and keeps it out of your notifications. It doesn’t hide proposals, votes or elections, and it doesn’t hide public pages."
    static let empty = "You haven’t blocked anyone."
    static let blockFallback = "Could not block."
    static let unblockFallback = "Could not unblock."

    /// "@imani · blocked Dec 4, 2026" (web `formatDay`).
    static func meta(username: String, blockedAt: String) -> String {
        let handle = "@" + username
        guard let day = ProfileDate.day(blockedAt) else { return handle }
        return "\(handle) · blocked \(day)"
    }

    /// Whether a Block is offered on something somebody wrote: signed in,
    /// somebody else's, still shown, and by an account there is (a deleted
    /// one is named with a blank username and the server would answer 404).
    static func canBlock(authorId: String, username: String, hidden: Bool, me: String?) -> Bool {
        guard !hidden, let me, !me.isEmpty, !authorId.isEmpty, authorId != me else { return false }
        return People.door(username) != nil
    }

    /// Said aloud once the sheet has gone, after the screen behind it has
    /// taken VoiceOver's focus back, so the sentence is not cut off by it.
    @MainActor static func announce(_ line: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            UIAccessibility.post(notification: .announcement, argument: line)
        }
    }
}

/// Who is about to be blocked: the account, the name the sheet says, and
/// the handle the report after it is about.
struct BlockTarget: Identifiable, Hashable {
    let userId: String
    let name: String
    let username: String
    var id: String { userId }
}

// MARK: - The sheet

/// The web's block dialog as a sheet: what a block does and does not do, the
/// report it can bring with it (off by default), and Block. Cancel is the
/// toolbar's. A refusal stays on the sheet; a block closes it.
struct BlockSheet: View {
    let target: BlockTarget
    let api: PatchworkAPI
    /// The block was made. Whether a report was asked for with it.
    var blocked: (_ alsoReport: Bool) -> Void = { _ in }

    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var alsoReport = false
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(Blocking.whatItDoes(target.name))
                        Text(Blocking.whatItLeaves(target.name))
                    }
                    .font(Font.pw.body).foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("blockBody")
                    Toggle(isOn: $alsoReport) {
                        Text(Blocking.alsoReport(target.name)).font(Font.pw.body)
                    }
                    .tint(Color.pwAccent)
                    .fieldStyle()
                    .disabled(busy)
                    .accessibilityIdentifier("blockAlsoReport")
                    if let failure {
                        Label { Text(failure).font(Font.pw.footnote) } icon: {
                            Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
                        }
                        .foregroundStyle(Color.pwText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("blockFailure")
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.pwGround.ignoresSafeArea())
            .navigationTitle(Blocking.question(target.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The title in the house face, and findable by name.
                ToolbarItem(placement: .principal) {
                    Text(Blocking.question(target.name))
                        .font(Font.pw.headline).foregroundStyle(Color.pwText)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("blockHeading")
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(busy).accessibilityIdentifier("blockCancel")
                }
            }
            .safeAreaInset(edge: .bottom) { foot }
        }
        .interactiveDismissDisabled(busy)
    }

    private var foot: some View {
        Button(role: .destructive, action: block) {
            Group {
                if busy { ProgressView().tint(Color.pwOnAccent) } else { Text("Block").font(Font.pw.headline) }
            }
            .frame(maxWidth: .infinity, minHeight: 28)
            .foregroundStyle(busy ? Color.pwTextMuted : Color.pwOnAccent)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.pwDestructive)
        .controlSize(.large)
        .disabled(busy)
        .accessibilityIdentifier("blockConfirm")
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func block() {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await api.block(target.userId)
                blocked(alsoReport)
                dismiss()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                Blocking.announce(Blocking.done(target.name))
                session.blocksChanged()
            } catch APIError.unauthenticated {
                session.signedOut()
                dismiss()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: Blocking.blockFallback)
            }
        }
    }
}

extension View {
    /// The block sheet, hung once on the screen that offers Block. A report
    /// asked for with the block opens from the sheet's own dismissal, through
    /// the screen's existing report sheet, so the two are never up at once.
    func blockSheet(_ target: Binding<BlockTarget?>, reporting: Binding<ReportTarget?>, api: PatchworkAPI) -> some View {
        modifier(BlockFlow(target: target, reporting: reporting, api: api))
    }
}

private struct BlockFlow: ViewModifier {
    @Binding var target: BlockTarget?
    @Binding var reporting: ReportTarget?
    let api: PatchworkAPI
    @State private var reportNext: ReportTarget?

    func body(content: Content) -> some View {
        content.quiltSheet(item: $target, onDismiss: {
            guard let next = reportNext else { return }
            reportNext = nil
            reporting = next
        }) { target in
            BlockSheet(target: target, api: api) { alsoReport in
                reportNext = alsoReport ? ReportTarget(kind: .user, id: target.userId, subject: target.name) : nil
            }
            .presentationDetents([.large])
        }
    }
}

// MARK: - The line that stands in

/// One muted line where a blocked person's notice, reply or comment would
/// be: "Hidden. You blocked Imani Osei." The name opens their profile where
/// there is a username and somewhere to open it — the one tap on the line,
/// since Unblock is on the profile. On a board row the row itself is the
/// notice's door, so the name there is words.
struct HiddenByBlockLine: View {
    let name: String
    let username: String
    /// Nil where the row that holds the line carries the identifier: a
    /// container inside a container of its own shape is folded into it.
    let id: String?
    var open: ((String) -> Void)? = nil

    var body: some View {
        if let id { line.accessibilityElement(children: .contain).accessibilityIdentifier(id) } else { line }
    }

    private var line: some View {
        Group {
            if let open, People.door(username) != nil {
                // The name wears the house's text door, whose chevron ends
                // the line; a full stop after the chevron would sit alone.
                // At the largest sizes the name goes under the words rather
                // than splitting.
                let door = PersonName(name: name, username: username, font: Font.pw.subheadline, id: "hiddenAuthor", open: open)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        lead
                        Text(" ")
                        door
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        lead
                        door
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    glyph
                    Text(Blocking.hiddenLine(name)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
    }

    private var glyph: some View { Image(systemName: "eye.slash").accessibilityHidden(true) }
    private var lead: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            glyph
            Text(Blocking.hiddenLead)
        }
    }
}

// MARK: - Settings → Blocked people

/// The reader's own list (web `BlockedSettings`): who, since when, and
/// Unblock, which acts at once. The rest of a row opens the person.
struct BlockedPeopleSettings: View {
    @EnvironmentObject private var session: QuiltSession
    @State private var people: [BlockedPerson]?
    @State private var error: String?
    /// The row an unblock was refused for, and the refusal.
    @State private var failure: (id: String, text: String)?
    @State private var busy: String?
    @State private var person: String?

    var body: some View {
        List {
            Group {
                Section {
                    Text(Blocking.settingsIntro)
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("blockedIntro")
                }
                if let people {
                    Section {
                        if people.isEmpty {
                            Text(Blocking.empty).font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                                .accessibilityIdentifier("blockedEmpty")
                        }
                        ForEach(people) { row($0) }
                    }
                } else if error == nil {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
                if let error {
                    Section {
                        Text(error).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(.plain)
                            .font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                    }
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle(Blocking.settingsTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $person) { PersonProfile(quilt: session.quilt, username: $0) }
        .task { await load() }
        .refreshable { await load() }
        // A block or an unblock made from a profile pushed over this page.
        .onChange(of: session.blockEpoch) { _, _ in Task { await load() } }
    }

    private func row(_ row: BlockedPerson) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                Button {
                    if let handle = People.door(row.username) { person = handle }
                } label: {
                    HStack(spacing: 12) {
                        AvatarMark(initial: row.initial, avatar: row.avatar, side: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name).font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                            Text(row.metaLine).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(People.door(row.username) == nil)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens their profile")
                .accessibilityIdentifier("blockedRow-\(row.username)")
                Button { unblock(row) } label: {
                    Text("Unblock").font(Font.pw.subheadlineSemibold)
                }
                .buttonStyle(.bordered)
                .tint(Color.pwAccent)
                .disabled(busy != nil)
                .accessibilityLabel("Unblock \(row.name)")
                .accessibilityIdentifier("blockedUnblock-\(row.username)")
            }
            if let failure, failure.id == row.id {
                Label { Text(failure.text).font(Font.pw.footnote) } icon: {
                    Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
                }
                .foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("blockedFailure")
            }
        }
        .padding(.vertical, 2)
    }

    /// The row goes at once and comes back, with the refusal under it, if
    /// the server says no.
    private func unblock(_ row: BlockedPerson) {
        guard busy == nil, let index = people?.firstIndex(of: row) else { return }
        busy = row.id
        failure = nil
        _ = withAnimation { people?.remove(at: index) }
        Task {
            defer { busy = nil }
            do {
                try await session.api.unblock(row.userId)
                Blocking.announce(Blocking.undone(row.name))
                session.blocksChanged()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                withAnimation {
                    if var rows = people, !rows.contains(row) {
                        rows.insert(row, at: min(index, rows.count))
                        people = rows
                    }
                    failure = (row.id, ProposalDetailView.sentence(error, fallback: Blocking.unblockFallback))
                }
            }
        }
    }

    private func load() async {
        do {
            let rows = try await session.api.blockedPeople()
            withAnimation { people = rows }
            error = nil
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            guard !Task.isCancelled else { return }
            if people == nil { self.error = "Your blocked people could not be loaded." }
        }
    }
}
