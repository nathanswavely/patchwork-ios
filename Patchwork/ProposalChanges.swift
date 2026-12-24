// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// What happens to a proposal's words after it is made: its author's edits
// and their history (web `ReviseProposal`, `RevisionHistory`), the notes on
// a settled one saying what happens next (web `ProposalOutcomes`, ADR
// 2026-12-06), and a new one started from a sense check or a notice.

// MARK: - Editing an open proposal

/// One edit: the text as it was before it, and the author's word on why.
struct ProposalRevision: Decodable, Identifiable, Hashable {
    let id: String
    var revisionNumber: Int? = nil
    var title: String? = nil
    var body: String? = nil
    var proposedBody: String? = nil
    var changeNote: String? = nil
    var authorName: String? = nil
    var createdAt: String? = nil
}
private struct RevisionPage: Decodable { var items: [ProposalRevision]? = nil }

/// `POST proposals/{id}/revisions`: the note, and only what moved.
struct RevisionBody: Encodable, Equatable {
    var changeNote: String
    var title: String? = nil
    var body: String? = nil

    /// The web's three checks, in its order.
    static func make(title: String, body: String, note: String, was proposal: Proposal) -> Result<RevisionBody, Problem> {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var made = RevisionBody(changeNote: note)
        if title != proposal.title { made.title = title }
        if body != (proposal.body ?? "") { made.body = body }
        if title.isEmpty { return .failure(.untitled) }
        if made.title == nil && made.body == nil { return .failure(.unchanged) }
        if note.isEmpty { return .failure(.unexplained) }
        return .success(made)
    }
    enum Problem: Error {
        case untitled, unchanged, unexplained
        var sentence: String {
            switch self {
            case .untitled: return "A proposal needs a title."
            case .unchanged: return "Nothing has changed."
            case .unexplained: return "Say what changed."
            }
        }
    }
}

enum ProposalRevising {
    /// The author, on an open proposal that is not an election.
    static func mayRevise(_ proposal: Proposal, me: String?) -> Bool {
        guard let me, !me.isEmpty, proposal.authorId == me else { return false }
        return proposal.status == "open" && !proposal.isElection
    }
    /// What saving does to the ballots or answers already in.
    static func hint(_ proposal: Proposal) -> String {
        var line = "Shown in this proposal’s history."
        if (proposal.sense?.answered ?? 0) > 0 { line += " Answers already given are cleared." }
        if !proposal.isSenseCheck && proposal.ballots > 0 { line += " Votes already cast stay as they are." }
        return line
    }
}

struct ReviseProposalSheet: View {
    let proposal: Proposal
    let api: PatchworkAPI
    let onSaved: () async -> Void
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var text: String
    @State private var note = ""
    @State private var busy = false
    @State private var failure: String?

    init(proposal: Proposal, api: PatchworkAPI, onSaved: @escaping () async -> Void) {
        self.proposal = proposal
        self.api = api
        self.onSaved = onSaved
        _title = State(initialValue: proposal.title)
        _text = State(initialValue: proposal.body ?? "")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FormField(title: "Title", required: true) {
                        TextField("Title", text: $title, axis: .vertical).lineLimit(1...3).fieldStyle()
                            .accessibilityIdentifier("reviseTitle")
                    }
                    FormField(title: "Description") {
                        MarkdownComposer(text: $text, title: "Description", placeholder: "Markdown is supported.",
                                         base: api.base, segmentsID: "reviseWritePreview", fieldID: "reviseBody", previewID: "revisePreview")
                    }
                    FormField(title: "What changed", required: true, hint: ProposalRevising.hint(proposal)) {
                        TextField("What changed", text: $note, axis: .vertical).lineLimit(1...4).fieldStyle()
                            .accessibilityIdentifier("reviseNote")
                    }
                    if let failure {
                        Label(failure, systemImage: "exclamationmark.circle")
                            .font(Font.pw.footnote).foregroundStyle(Color.pwText)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("reviseFailure")
                    }
                }
                .padding(20)
                .disabled(busy)
            }
            .background(Color.pwGround.ignoresSafeArea())
            .navigationTitle(proposal.isSenseCheck ? "Edit sense check" : "Edit proposal").navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) } }
            .safeAreaInset(edge: .bottom) {
                SheetFootButton(title: busy ? "Saving…" : "Save changes", ready: !busy, identifier: "reviseSave", action: save)
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func save() {
        guard !busy else { return }
        failure = nil
        let body: RevisionBody
        switch RevisionBody.make(title: title, body: text, note: note, was: proposal) {
        case .success(let made): body = made
        case .failure(let problem): failure = problem.sentence; return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await api.revise(proposal: proposal.id, body)
                await onSaved()
                dismiss()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "Failed to save")
            }
        }
    }
}

/// The edits, oldest first, each opening to what it changed. Drawn only
/// where there has been one.
struct RevisionHistorySection: View {
    let proposal: Proposal
    let revisions: [ProposalRevision]
    @State private var open: Set<String> = []

    /// Revision `index` turned its own text into the next one's, or into
    /// what the proposal says now.
    static func after(_ index: Int, in revisions: [ProposalRevision], now proposal: Proposal) -> (title: String, body: String, proposed: String) {
        guard index + 1 < revisions.count else { return (proposal.title, proposal.body ?? "", proposal.proposedBody ?? "") }
        let next = revisions[index + 1]
        return (next.title ?? "", next.body ?? "", next.proposedBody ?? "")
    }

    var body: some View {
        if !revisions.isEmpty {
            Section {
                ForEach(Array(revisions.enumerated()), id: \.element.id) { index, revision in row(revision, at: index) }
            } header: {
                Text("Revision history").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
                    .accessibilityIdentifier("revisionHistory")
            }
        }
    }

    private func row(_ revision: ProposalRevision, at index: Int) -> some View {
        let shown = open.contains(revision.id)
        return VStack(alignment: .leading, spacing: 4) {
            Text((revision.changeNote ?? "").isEmpty ? "Revision \(revision.revisionNumber ?? index + 1)" : revision.changeNote!)
                .font(Font.pw.body).foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
            Text([revision.authorName.map { "by \($0)" }, NotificationTime.ago(revision.createdAt)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
            Button {
                if shown { open.remove(revision.id) } else { open.insert(revision.id) }
            } label: {
                Text(shown ? "Hide what changed" : "What changed").font(Font.pw.subheadlineMedium)
                    .inkAction(shown ? "chevron.up" : "chevron.down").tapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("revisionChanges")
            if shown { changes(revision, at: index) }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private func changes(_ revision: ProposalRevision, at index: Int) -> some View {
        let after = Self.after(index, in: revisions, now: proposal)
        let titled = (revision.title ?? "") != after.title, worded = (revision.body ?? "") != after.body
        if titled {
            Text("Title was: \(revision.title ?? "")").font(Font.pw.subheadline).foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
        }
        if worded { LineDiffList(lines: LineDiff.lines(old: revision.body ?? "", new: after.body)) }
        if (revision.proposedBody ?? "") != after.proposed {
            Text("The proposed document text changed.").font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
        } else if !titled && !worded {
            Text("No change to the text.").font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
        }
    }
}

// MARK: - What happens next

/// A note on a settled proposal. Never edited: a correction is a new note,
/// and a withdrawn one stays as a line saying so.
struct OutcomeNote: Decodable, Identifiable, Hashable {
    let id: String
    var body: String? = nil
    var reviewOn: String? = nil
    var createdAt: String? = nil
    var authorName: String? = nil
    var struck: Bool? = nil
    var struckByAuthor: Bool? = nil
    var struckAt: String? = nil
    var struckByName: String? = nil
    var canStrike: Bool? = nil

    static let longest = 2000

    var withdrawnLine: String {
        let author = authorName ?? "Somebody", on = ProfileDate.day(struckAt).map { " on \($0)" } ?? ""
        return struckByAuthor == true ? "\(author) withdrew a note\(on)."
            : "\(struckByName ?? "An admin") withdrew a note by \(author)\(on)."
    }
    var byline: String {
        [authorName, ProfileDate.day(createdAt), ProfileDate.day(reviewOn).map { "Review on \($0)" }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// On a settled proposal that is no election or removal, once there is a
    /// note to read or this reader may write one.
    static func shows(on proposal: Proposal) -> Bool {
        let settled = ["approved", "rejected"].contains(proposal.status ?? "") || (proposal.isSenseCheck && proposal.state == "sounded")
        return settled && !proposal.isElection && proposal.removal == nil
            && (proposal.outcomes?.isEmpty == false || proposal.canAddOutcome == true)
    }
    /// The calendar day a review is asked for, as the server reads it.
    static func day(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
}

private struct OutcomeBody: Encodable { let body: String; let reviewOn: String? }

struct ProposalOutcomesSection: View {
    let proposal: Proposal
    let api: PatchworkAPI
    let reload: () async -> Void
    @EnvironmentObject private var session: QuiltSession
    @State private var draft = ""
    @State private var reviews = false
    @State private var reviewOn = Date()
    @State private var busy = false
    @State private var failure: String?
    @State private var reading: Set<String> = []
    @State private var withdrawing: OutcomeNote?

    private var notes: [OutcomeNote] { proposal.outcomes ?? [] }

    var body: some View {
        Section {
            ForEach(notes) { note in
                if note.struck == true { struck(note) } else { live(note) }
            }
            if proposal.canAddOutcome == true { composer }
            if let failure {
                Label(failure, systemImage: "exclamationmark.circle").font(Font.pw.footnote).foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("outcomeFailure")
            }
        } header: {
            Text("What happens next").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
                .accessibilityIdentifier("outcomesSection")
        }
        .confirmationDialog("Withdraw this note?", isPresented: Binding(get: { withdrawing != nil }, set: { if !$0 { withdrawing = nil } }),
                            titleVisibility: .visible, presenting: withdrawing) { note in
            Button("Withdraw", role: .destructive) { run("Failed to withdraw the note") { try await api.strikeOutcome(proposal: proposal.id, id: note.id) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func live(_ note: OutcomeNote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MarkdownText(source: note.body ?? "", base: api.base, hardBreaks: true).foregroundStyle(Color.pwText)
            Text(note.byline).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
            if note.canStrike == true {
                Button { withdrawing = note } label: {
                    Text("Withdraw this note").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwText).tapTarget()
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("outcomeWithdraw")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("outcomeNote")
    }

    private func struck(_ note: OutcomeNote) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note.withdrawnLine).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                .fixedSize(horizontal: false, vertical: true)
            // Sent only to the room, and only where an admin withdrew it.
            if let body = note.body, !body.isEmpty {
                let shown = reading.contains(note.id)
                Button { if shown { reading.remove(note.id) } else { reading.insert(note.id) } } label: {
                    Text(shown ? "Hide the note" : "Show the note").font(Font.pw.subheadlineMedium)
                        .inkAction(shown ? "chevron.up" : "chevron.down").tapTarget()
                }
                .buttonStyle(.plain)
                if shown { MarkdownText(source: body, base: api.base, hardBreaks: true).foregroundStyle(Color.pwTextMuted) }
            }
        }
        .padding(.vertical, 4)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(notes.contains { $0.struck != true } ? "Add an update" : "Write what happens next", text: $draft, axis: .vertical)
                .lineLimit(2...8).fieldStyle()
                .accessibilityIdentifier("outcomeField")
            Toggle(isOn: $reviews) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review on a date").font(Font.pw.subheadline).foregroundStyle(Color.pwText)
                    Text("One reminder is sent on that day.").font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                }
            }
            .tint(Color.pwAccent)
            .accessibilityIdentifier("outcomeReviews")
            if reviews {
                DatePicker("Review on", selection: $reviewOn, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    .font(Font.pw.subheadline).tint(Color.pwAccent)
            }
            HStack {
                Spacer(minLength: 0)
                Button(action: add) {
                    Text(busy ? "Adding…" : "Add note").font(Font.pw.subheadlineSemibold)
                        .foregroundStyle(ready ? Color.pwOnAccent : Color.pwTextMuted).frame(minHeight: 30)
                }
                .buttonStyle(.borderedProminent).tint(Color.pwAccent)
                .disabled(!ready)
                .accessibilityIdentifier("outcomeAdd")
            }
        }
        .padding(.vertical, 4)
    }

    private var ready: Bool { !busy && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func add() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.unicodeScalars.count <= OutcomeNote.longest else {
            failure = "A note is at most \(OutcomeNote.longest) characters."
            return
        }
        let day = reviews ? OutcomeNote.day(reviewOn) : nil
        run("Failed to add the note") {
            try await api.addOutcome(proposal: proposal.id, text, reviewOn: day)
            draft = ""
            reviews = false
        }
    }

    private func run(_ fallback: String, _ act: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await act()
                await reload()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: fallback)
            }
        }
    }
}

// MARK: - A proposal started from something else

/// The words a new proposal opens with. Nothing links the two afterwards.
struct ProposalStart: Identifiable, Hashable {
    enum Origin { case notice, senseCheck }
    let slug: String
    let title: String
    let body: String
    let origin: Origin
    var id: String { slug + title }
    var note: String {
        switch origin {
        case .notice: return "Started from a notice. The notice stays on the noticeboard for members; a proposal may be readable more widely."
        case .senseCheck: return "Started from a sense check. This is a new proposal."
        }
    }
}

/// The proposal form, opened from outside the Governance room: the patch's
/// rules are read first, because they decide what the form is.
private struct StartedProposalSheet: View {
    let start: ProposalStart
    let onDone: (Proposal) -> Void
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var overview: GovernanceOverview?
    @State private var failed = false
    var body: some View {
        if let overview {
            ProposalFormSheet(slug: start.slug, rules: overview.rules, seats: overview.seats ?? [], nextContestOpens: overview.nextContestOpens,
                              isPatchAdmin: session.standing(for: start.slug) == .active(.admin),
                              asksSense: overview.openSenseChecks != nil && start.origin != .senseCheck, start: start, onDone: onDone)
        } else {
            NavigationStack {
                Group {
                    if failed {
                        ContentUnavailableView {
                            Label("The form could not be opened.", systemImage: "exclamationmark.circle")
                        } actions: { Button("Try again") { failed = false; Task { await load() } } }
                    } else { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.pwGround.ignoresSafeArea())
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
            .task { await load() }
        }
    }
    private func load() async {
        do { overview = try await session.api.get("nodes/\(start.slug)/governance/overview") }
        catch { if !Task.isCancelled { failed = true } }
    }
}

private struct StartsProposal: ViewModifier {
    @Binding var start: ProposalStart?
    let quilt: Quilt
    let close: (() -> Void)?
    @State private var made: Proposal?
    @State private var opened: Proposal?
    func body(content: Content) -> some View {
        content
            .quiltSheet(item: $start, onDismiss: { if let made { opened = made; self.made = nil } }) { start in
                StartedProposalSheet(start: start) { made = $0 }
            }
            .navigationDestination(item: $opened) { ProposalDetailView(quilt: quilt, initial: $0, close: close) }
    }
}

extension View {
    /// Opens the proposal form on `start`, and then the proposal it makes.
    func startsProposal(_ start: Binding<ProposalStart?>, quilt: Quilt, close: (() -> Void)?) -> some View {
        modifier(StartsProposal(start: start, quilt: quilt, close: close))
    }
}

// MARK: - The calls

extension PatchworkAPI {
    func revise(proposal id: String, _ body: RevisionBody) async throws { try await sendVoid("POST", "proposals/\(id)/revisions", body: body) }
    func revisions(proposal id: String) async throws -> [ProposalRevision] {
        let page: RevisionPage = try await get("proposals/\(id)/revisions")
        return page.items ?? []
    }
    func addOutcome(proposal id: String, _ text: String, reviewOn: String?) async throws {
        try await sendVoid("POST", "proposals/\(id)/outcomes", body: OutcomeBody(body: text, reviewOn: reviewOn))
    }
    func strikeOutcome(proposal id: String, id note: String) async throws { try await postVoid("proposals/\(id)/outcomes/\(note)/strike") }
}
