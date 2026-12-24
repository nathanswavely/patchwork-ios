// SPDX-License-Identifier: MPL-2.0

import SwiftUI

/// The door to a new proposal, in a room's bottom bar, the way "New event"
/// sits in the calendar's and "Put up a notice" in the board's. Worded as
/// the outcome: "New change" for the admin of a patch whose admins decide.
struct ProposalDoorButton: View {
    let label: String
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(Font.pw.subheadlineSemibold)
                Text(label).font(Font.pw.subheadlineSemibold)
            }
            .foregroundStyle(Color.pwText)
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("proposalDoor")
    }
}

/// Raising a proposal (web `ProposalForm.svelte`), as a sheet over the room
/// it was opened from. One page, as on the web — there is no draft to come
/// back to (ADR 048) — with the act at the foot. What the act is called, and
/// whether a window is asked for at all, follow `ProposalPosting.outcome`,
/// which is the server's own switch.
struct ProposalFormSheet: View {
    let slug: String
    /// The patch's rules as the governance overview states them, its seats
    /// and its next contest, which say whether a nomination is offered and,
    /// on an elected patch, where the way onto the council is instead.
    let rules: GovernanceRules?
    var seats: [GovernanceSeat] = []
    var nextContestOpens: String? = nil
    let isPatchAdmin: Bool
    /// The person a removal opened from their row in the members list is
    /// about: the form opens as a removal naming them.
    var removalTarget: String? = nil
    /// The quilt keeps sense checks. An older one would open a real vote
    /// for the same request, so there it is not offered.
    var asksSense = false
    /// The words this one opens with, from a notice or a sense check.
    var start: ProposalStart? = nil
    /// The proposal as the server made it.
    let onDone: (Proposal) -> Void

    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ProposalDraft
    @State private var busy = false
    @State private var failure: String?
    /// The roster a nomination picks from, read once the type is chosen.
    @State private var members: [PatchMember]?
    @State private var nudge = ScrollNudge()
    /// The title a removal last suggested, so one the reader wrote is kept.
    @State private var suggestedTitle = ""

    init(slug: String, rules: GovernanceRules?, seats: [GovernanceSeat] = [], nextContestOpens: String? = nil,
         isPatchAdmin: Bool, removalTarget: String? = nil, asksSense: Bool = false, start: ProposalStart? = nil,
         onDone: @escaping (Proposal) -> Void) {
        self.slug = slug
        self.rules = rules
        self.seats = seats
        self.nextContestOpens = nextContestOpens
        self.isPatchAdmin = isPatchAdmin
        self.removalTarget = removalTarget
        self.asksSense = asksSense
        self.start = start
        self.onDone = onDone
        var draft = ProposalDraft(durationHours: ProposalPosting.defaultDuration(rules))
        if let removalTarget, PatchAdmin.removalByVote(rules) {
            draft.kind = .removal
            draft.removalTargetID = removalTarget
        }
        if let start { draft.title = start.title; draft.body = start.body }
        _draft = State(initialValue: draft)
    }

    private var chooses: Bool { ProposalPosting.adminChooses(rules, isPatchAdmin: isPatchAdmin) }
    private var outcome: ProposalPosting.Outcome {
        ProposalPosting.outcome(rules: rules, isPatchAdmin: isPatchAdmin, putToVote: chooses && draft.putToVote)
    }
    private var heading: String { chooses ? "New change" : "New proposal" }
    private var mayNominate: Bool { ProposalPosting.mayNominate(rules: rules, seats: seats, isPatchAdmin: isPatchAdmin) }
    /// Any member or admin may propose a removal where the members vote on
    /// one; the form is only ever opened by a member or an admin.
    private var mayRemove: Bool { PatchAdmin.removalByVote(rules) }
    /// A ban an admin places at once runs a vote of the server's own length,
    /// so there is no window to choose and no sentence about choosing one.
    private var interim: Bool { draft.kind == .removal && draft.interimBan && isPatchAdmin }
    private var ready: Bool { !busy && ProposalPosting.problem(draft) == nil }
    private var ai: AIDisclosure { session.aiDisclosure }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(heading)
                                .font(Font.pw.displayTitle2).foregroundStyle(Color.pwText)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("proposalFormHeading")
                            if let start {
                                Text(start.note)
                                    .font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("proposalStartNote")
                            }
                            if !interim, !draft.senseCheck, let note = ProposalPosting.outcomeNote(outcome) {
                                Text(note)
                                    .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("proposalFormNote")
                            }
                        }
                        if asksSense { purposeField }
                        field("Title") {
                            TextField(draft.senseCheck ? "What are you asking?" : "What should happen?", text: $draft.title, axis: .vertical)
                                .lineLimit(1...3)
                                .textInputAutocapitalization(.sentences)
                                .fieldStyle()
                                .accessibilityIdentifier("proposalTitle")
                        }
                        field("Description") {
                            MarkdownComposer(text: $draft.body, title: "Description",
                                             placeholder: draft.senseCheck
                                                ? "What you are asking and why. Use **bold**, *italic*, and - lists."
                                                : "Explain it and why it matters. Use **bold**, *italic*, and - lists.",
                                             base: session.quilt.url, segmentsID: "proposalWritePreview",
                                             fieldID: "proposalBody", previewID: "proposalPreview")
                        }
                        if !draft.senseCheck { proposalFields }
                        if draft.senseCheck || (ProposalPosting.asksDuration(outcome) && !interim) { durationField }
                        if !draft.senseCheck {
                            WebsiteOnlyNote(text: ProposalPosting.documentsNote)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if ai.asks {
                            field(AIUseQuestion.title, required: ai == .required) {
                                AIUseQuestion(mode: ai, answer: $draft.aiUse)
                            }
                            .id("aiUse")
                        }
                        if let failure {
                            Label { Text(failure).font(Font.pw.footnote) } icon: {
                                Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
                            }
                            .foregroundStyle(Color.pwText)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("proposalFormError")
                        }
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .disabled(busy)
                }
                .follows(nudge, in: proxy)
                .clearsMissingAnswer($failure, answers: [draft.aiUse])
            }
            .background(Color.pwGround.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
            }
            // The act rides the foot of the sheet, where a keyboard cannot
            // cover it and a long description cannot push it out of reach.
            .safeAreaInset(edge: .bottom) { foot }
        }
        .interactiveDismissDisabled(busy)
        // Signed out from under the form, there is nobody left to propose as.
        .onChange(of: session.me == nil) { _, gone in if gone { dismiss() } }
    }

    // MARK: The fields

    /// A proposal, or a question that decides nothing (web ADR 2026-12-07).
    /// Its own choice over the types, since none of them applies to it.
    private var purposeField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Proposal or sense check", selection: $draft.senseCheck) {
                Text("Proposal").tag(false)
                Text("Sense check").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("proposalPurpose")
            if draft.senseCheck {
                Text("Ask what people think. Nothing is decided.")
                    .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    .accessibilityIdentifier("proposalSenseNote")
            }
        }
    }

    /// What a proposal is, who it is about, and how it is decided.
    @ViewBuilder private var proposalFields: some View {
        typeField
        if draft.kind == .membership && mayNominate { nomineeField }
        if draft.kind == .removal && mayRemove { removalField }
        if let note = ProposalPosting.councilNote(rules: rules, seats: seats, isPatchAdmin: isPatchAdmin, nextContestOpens: nextContestOpens) {
            Text(note).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("proposalCouncilNote")
        }
        if chooses { decisionField }
    }

    private var typeField: some View {
        field("Type") {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Type", selection: $draft.kind) {
                    ForEach(ProposalPosting.kinds(mayNominate: mayNominate, mayRemove: mayRemove)) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("proposalType")
                Text(draft.kind.detail)
                    .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The member a nomination is about, from the patch's roster: plain
    /// members only, every page of them.
    private var nomineeField: some View {
        field("Nominate for admin", hint: members?.isEmpty == false ? ProposalPosting.nomineeHint(rules) : nil) {
            Group {
                if let members {
                    let people = ProposalPosting.nominatable(members)
                    if people.isEmpty {
                        Text(ProposalPosting.nobodyToNominate)
                            .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                            .accessibilityIdentifier("nobodyToNominate")
                    } else {
                        HStack {
                            Picker("Nominate for admin", selection: $draft.nomineeID) {
                                Text("Choose a member").tag("")
                                ForEach(people, id: \.id) { Text($0.name).tag($0.userId ?? "") }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .tint(Color.pwText)
                            .accessibilityIdentifier("nomineePicker")
                            Spacer(minLength: 0)
                        }
                        .fieldStyle()
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .task { await loadMembers() }
        }
    }

    private func loadMembers() async {
        guard members == nil else { return }
        members = (try? await session.api.electionMembers(slug: slug)) ?? []
    }

    /// A removal: who, remove or ban, for how long, and — for an admin —
    /// whether to ban them now while the members vote.
    private var removalField: some View {
        VStack(alignment: .leading, spacing: 14) {
            field("Who", required: true) {
                Group {
                    if let members {
                        HStack {
                            Picker("Who", selection: $draft.removalTargetID) {
                                Text("Choose a member").tag("")
                                ForEach(ProposalPosting.removable(members, me: session.me?.id), id: \.id) { Text($0.name).tag($0.id) }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .tint(Color.pwText)
                            .accessibilityIdentifier("removalTarget")
                            Spacer(minLength: 0)
                        }
                        .fieldStyle()
                    } else {
                        ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .task { await loadMembers() }
            }
            Picker("Remove or ban", selection: $draft.removalKind) {
                ForEach(ProposalPosting.RemovalKind.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Remove or ban")
            .accessibilityIdentifier("removalKind")
            if draft.removalKind == .ban && !interim {
                field("Days") {
                    TextField("No end", text: $draft.banDays)
                        .keyboardType(.numberPad)
                        .fieldStyle()
                        .accessibilityIdentifier("removalBanDays")
                }
            }
            Text(ProposalPosting.removalHint(draft.removalKind))
                .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("removalHint")
            if isPatchAdmin {
                Toggle(isOn: $draft.interimBan) {
                    Text(ProposalPosting.interimLabel).font(Font.pw.body).foregroundStyle(Color.pwText)
                }
                .tint(Color.pwAccent)
                .accessibilityIdentifier("removalInterim")
                if draft.interimBan {
                    Text(ProposalPosting.interimNote)
                        .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("removalInterimNote")
                }
            }
        }
        .onChange(of: draft.removalTargetID) { _, _ in suggestTitle() }
        .onChange(of: draft.removalKind) { _, _ in suggestTitle() }
        .onChange(of: members) { _, _ in suggestTitle() }
        .onAppear { suggestTitle() }
    }

    /// "Remove Hana Sato", once a person is chosen, while the title is empty
    /// or still the one suggested last (the web's rule).
    private func suggestTitle() {
        guard draft.kind == .removal,
              let person = members?.first(where: { $0.userId == draft.removalTargetID && !draft.removalTargetID.isEmpty }) else { return }
        let suggested = ProposalPosting.removalTitle(draft.removalKind, name: person.name)
        guard draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.title == suggestedTitle else { return }
        draft.title = suggested
        suggestedTitle = suggested
    }

    private var decisionField: some View {
        field("How this gets decided") {
            DecisionChoices(choices: ProposalPosting.choices(rules), putToVote: $draft.putToVote)
        }
    }

    private var durationField: some View {
        field(draft.senseCheck ? "How long to ask" : ProposalPosting.durationLabel(outcome), hint: ProposalPosting.durationHint(rules)) {
            VoteWindowPicker(outcome: outcome, rules: rules, hours: $draft.durationHours)
        }
    }

    private func field<Content: View>(_ title: String, required: Bool = false, hint: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldTitle(title: title, required: required, header: false)
            content()
            if let hint {
                Text(hint).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var foot: some View {
        Button(action: submit) {
            Text(ProposalPosting.submitLabel(outcome, busy: busy, senseCheck: draft.senseCheck)).font(Font.pw.headline)
                .frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(ready ? Color.pwOnAccent : Color.pwTextMuted)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.pwAccent)
        .controlSize(.large)
        .disabled(!ready)
        .accessibilityIdentifier("proposalFormSubmit")
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func submit() {
        guard !busy else { return }
        failure = nil
        if let problem = ProposalPosting.problem(draft, ai: ai) {
            failure = EventPosting.sentenceCased(problem)
            if problem == AIDisclosure.missingLine { nudge.to("aiUse") }
            return
        }
        busy = true
        let body = ProposalBody(draft, rules: rules, isPatchAdmin: isPatchAdmin, ai: ai)
        Task {
            defer { busy = false }
            do {
                let made = try await session.api.propose(slug: slug, body: body)
                // A ban placed while the vote runs changes who is banned.
                if body.interimBan == true { session.adminChanged() }
                onDone(made)
                dismiss()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "Failed to create proposal")
            }
        }
    }
}

/// The admin's two ways, as rows that tick: each needs its sentence beside
/// it, which a segmented control has no room for. Shared by every form that
/// raises a proposal, because the choice is the same on each door.
struct DecisionChoices: View {
    let choices: [ProposalPosting.Choice]
    @Binding var putToVote: Bool
    var body: some View {
        VStack(spacing: 8) {
            ForEach(choices, id: \.identifier) { choice in
                let on = putToVote == choice.putToVote
                Button { putToVote = choice.putToVote } label: {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(choice.label).font(Font.pw.headline).foregroundStyle(Color.pwText)
                            Text(choice.detail).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(on ? Color.pwAccent : Color.pwTextMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .fieldStyle()
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(choice.identifier)
            }
        }
    }
}

/// The vote's window, as a menu of the web's five and the patch's own.
struct VoteWindowPicker: View {
    let outcome: ProposalPosting.Outcome
    let rules: GovernanceRules?
    @Binding var hours: Int
    var body: some View {
        HStack {
            Picker(ProposalPosting.durationLabel(outcome), selection: $hours) {
                ForEach(ProposalPosting.durationChoices(rules), id: \.hours) { Text($0.label).tag($0.hours) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .tint(Color.pwText)
            .accessibilityIdentifier("proposalDuration")
            Spacer(minLength: 0)
        }
        .fieldStyle()
    }
}

/// A form field: its name over it, and a hint under it where one is owed.
struct FormField<Content: View>: View {
    let title: String
    var required = false
    var hint: String? = nil
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldTitle(title: title, required: required, header: false)
            content
            if let hint {
                Text(hint).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A field's name, and its asterisk where the field is owed. One element
/// that says the word the asterisk stands for: a child labelled "required"
/// over a one-glyph frame read to the audit as clipped text.
///
/// The patch form marks every field's name as a heading; the authoring
/// sheets have always left an optional field's name plain text, and keep it
/// so (`header: false`) — only an owed field takes the heading's shape.
struct FieldTitle: View {
    let title: String
    var required = false
    var header = true
    var body: some View {
        if required || header {
            HStack(spacing: 2) {
                Text(title).font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
                if required { Text("*").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(required ? "\(title), required" : title)
            .accessibilityAddTraits(.isHeader)
        } else {
            Text(title).font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
        }
    }
}

/// The act at the foot of an authoring sheet, where a keyboard cannot cover
/// it and a long text cannot push it out of reach.
struct SheetFootButton: View {
    let title: String
    let ready: Bool
    let identifier: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(Font.pw.headline)
                .frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(ready ? Color.pwOnAccent : Color.pwTextMuted)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.pwAccent)
        .controlSize(.large)
        .disabled(!ready)
        .accessibilityIdentifier(identifier)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

