// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// "Lend a hand" (web `PatchHelpDesk.svelte` and its sections): where a
// person signs up to volunteer, where a volunteer finds what they were put
// on, and where coordinators answer both kinds of asking.

enum HelpSection: String, CaseIterable, Identifiable {
    case requests, volunteers, yours, volunteer
    var id: String { rawValue }
    var title: String {
        switch self {
        case .requests: return "Requests"
        case .volunteers: return "Volunteers"
        case .yours: return "Your help"
        case .volunteer: return "Sign up"
        }
    }
    /// A coordinator lands on who is waiting on them; everybody else has
    /// what they volunteered for, or only the way to.
    static func shown(_ volunteering: Volunteering) -> [HelpSection] {
        allCases.filter {
            switch $0 {
            case .requests, .volunteers: return volunteering.coordinates
            case .yours: return volunteering.volunteers
            case .volunteer: return true
            }
        }
    }
}

/// A list's one line for "nothing", "not yet" and "it would not load".
private struct HelpFailure: View {
    let text: String
    let again: () -> Void
    var body: some View {
        Text(text).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
            .fixedSize(horizontal: false, vertical: true)
        Button("Try again", action: again)
            .buttonStyle(.plain).font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
    }
}

private struct HelpList<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { List { Group { content }.listRows() }.groundedList() }
}

/// A request in a list: what it is, and where it stands.
struct HelpRow: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Font.pw.body).foregroundStyle(Color.pwText).multilineTextAlignment(.leading)
            if !detail.isEmpty {
                Text(detail).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted).multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct LendAHandView: View {
    let quilt: Quilt
    let patch: Patch
    /// The section a link named; the first this reader has otherwise.
    var opening: HelpSection? = nil
    var close: (() -> Void)? = nil
    /// Something here changed what the profile's glimpse says.
    var changed: () -> Void = {}

    @EnvironmentObject private var session: QuiltSession
    @State private var volunteering: Volunteering?
    @State private var section: HelpSection?
    @State private var failed = false

    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }
    private var sections: [HelpSection] { volunteering.map(HelpSection.shown) ?? [] }
    private var active: HelpSection? { section.flatMap { sections.contains($0) ? $0 : nil } ?? sections.first }

    var body: some View {
        // Each section is a list of its own, so each loads and refreshes once.
        VStack(spacing: 0) {
            if let volunteering, let active {
                if sections.count > 1 {
                    Picker("Lend a hand", selection: Binding(get: { active }, set: { section = $0 })) {
                        ForEach(sections) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .accessibilityIdentifier("helpSections")
                }
                switch active {
                case .requests: HelpRequestsList(quilt: quilt, patch: patch, close: close, changed: changed)
                case .volunteers: VolunteerQueueList(quilt: quilt, patch: patch, areas: volunteering.areas ?? [], close: close, changed: changed)
                case .yours: YourHelpList(quilt: quilt, patch: patch, close: close, changed: changed)
                case .volunteer:
                    HelpList {
                        VolunteerSections(patch: patch, volunteering: volunteering, api: api) {
                            self.volunteering = $0
                            changed()
                        }
                    }
                }
            } else {
                HelpList {
                    if failed { HelpFailure(text: "This could not be loaded.") { Task { await load() } } }
                    else { ProgressView("Loading…") }
                }
            }
        }
        .background(Color.pwGround)
        .navigationTitle("Lend a hand").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .scrollDismissesKeyboard(.interactively)
        .task {
            if section == nil { section = opening }
            if volunteering == nil { await load() }
        }
        .onChange(of: session.me?.id) { _, _ in volunteering = nil; Task { await load() } }
    }

    private func load() async {
        failed = false
        do { volunteering = try await api.volunteering(slug: patch.slug) }
        catch { if !Task.isCancelled { failed = true } }
    }
}

// MARK: - Requests, for a coordinator

private struct HelpRequestsList: View {
    let quilt: Quilt
    let patch: Patch
    let close: (() -> Void)?
    let changed: () -> Void
    @EnvironmentObject private var session: QuiltSession
    @State private var state = "received"
    @State private var items: [HelpRequest]?
    @State private var cursor = ""
    @State private var counts: HelpRequestPage.Counts?
    @State private var failed = false
    @State private var loadingMore = false
    @State private var adding = false
    @State private var stale = false

    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }
    private var zone: TimeZone { session.eventZone(for: patch) }

    var body: some View {
        HelpList { rows }
            .task(id: state) { await load() }
            .onAppear { if stale { stale = false; Task { await load() } } }
            .refreshable { await load() }
            .quiltSheet(isPresented: $adding) {
                HelpRequestSheet(quilt: quilt, patch: patch) { changed(); Task { await load() } }
            }
    }

    @ViewBuilder private var rows: some View {
        Section {
            Picker("Show", selection: $state) {
                Text("New (\(counts?.received ?? 0))").tag("received")
                Text("Open (\(counts?.open ?? 0))").tag("open")
                Text("Given (\(counts?.given ?? 0))").tag("given")
                Text("All").tag("all")
            }
            .pickerStyle(.menu).font(Font.pw.body).tint(Color.pwText)
            .accessibilityIdentifier("helpRequestsShow")
            Button { adding = true } label: { Text("Add a request").font(Font.pw.subheadlineMedium).inkAction("plus").tapTarget() }
                .buttonStyle(.plain)
                .accessibilityIdentifier("helpRequestAdd")
        }
        Section {
            if failed {
                HelpFailure(text: "This could not be loaded.") { Task { await load() } }
            } else if let items {
                if items.isEmpty { Text("None.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted) }
                ForEach(items) { item in
                    NavigationLink {
                        HelpRequestView(quilt: quilt, id: item.id, patch: patch, close: close) { stale = true; changed() }
                    } label: { HelpRow(title: title(item), detail: detail(item)) }
                    .accessibilityIdentifier("helpRequestRow")
                }
                if !cursor.isEmpty {
                    Button { Task { await more() } } label: {
                        Text(loadingMore ? "Loading…" : "More").font(Font.pw.subheadlineMedium).inkAction("arrow.down").tapTarget()
                    }
                    .buttonStyle(.plain).disabled(loadingMore)
                }
            } else {
                ProgressView("Loading…")
            }
        }
    }

    private func title(_ item: HelpRequest) -> String {
        item.whoFor(patch: patch.name).map { "\(item.title) for \($0)" } ?? item.title
    }
    private func detail(_ item: HelpRequest) -> String {
        [state == "all" ? item.stateWord : "", item.detail(zone: zone), item.state == "open" && item.unfilled == true ? "Needs people" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func load() async {
        let asked = state
        failed = false
        do {
            let page = try await api.helpRequests(slug: patch.slug, state: asked)
            guard asked == state else { return }
            items = page.items ?? []
            cursor = page.nextCursor ?? ""
            counts = page.counts
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            if !Task.isCancelled && asked == state { failed = true }
        }
    }
    private func more() async {
        guard !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        let asked = state
        guard let page = try? await api.helpRequests(slug: patch.slug, state: asked, after: cursor), asked == state else { return }
        items = (items ?? []) + (page.items ?? [])
        cursor = page.nextCursor ?? ""
    }
}

// MARK: - Your help

private struct YourHelpList: View {
    let quilt: Quilt
    let patch: Patch
    let close: (() -> Void)?
    let changed: () -> Void
    @EnvironmentObject private var session: QuiltSession
    @State private var items: [HelpRequest]?
    @State private var failed = false
    @State private var stale = false

    var body: some View {
        HelpList {
            if failed {
                HelpFailure(text: "This could not be loaded.") { Task { await load() } }
            } else if let items {
                if items.isEmpty { Text("Nothing yet.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted) }
                ForEach(items) { item in
                    NavigationLink {
                        HelpRequestView(quilt: quilt, id: item.id, patch: patch, close: close) { stale = true; changed() }
                    } label: {
                        HelpRow(title: item.title, detail: HelpRequests.line(HelpRequests.helpingWord(item), item, zone: session.eventZone(for: patch)))
                    }
                    .accessibilityIdentifier("yourHelpRow")
                }
            } else {
                ProgressView("Loading…")
            }
        }
        .task { if items == nil { await load() } }
        .onAppear { if stale { stale = false; Task { await load() } } }
        .refreshable { await load() }
    }

    private func load() async {
        failed = false
        do { items = try await PatchworkAPI(base: quilt.url).myHelpRequests(slug: patch.slug).helping ?? [] }
        catch { if !Task.isCancelled { failed = true } }
    }
}

// MARK: - Volunteers, for a coordinator

private struct VolunteerQueueList: View {
    let quilt: Quilt
    let patch: Patch
    let areas: [HelpArea]
    let close: (() -> Void)?
    let changed: () -> Void
    @EnvironmentObject private var session: QuiltSession
    @State private var status = "pending"
    @State private var items: [VolunteerQueueRow]?
    @State private var cursor = ""
    @State private var counts: VolunteerQueuePage.Counts?
    @State private var failed = false
    @State private var loadingMore = false
    @State private var busy: Set<String> = []
    @State private var failure: String?
    @State private var asking: Pending?

    private struct Pending { let row: VolunteerQueueRow; let answer: VolunteerAnswer; let prompt: String; let label: String }
    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }

    var body: some View {
        HelpList { rows }
            .task(id: status) { await load() }
            .refreshable { await load() }
            .confirmationDialog(asking?.prompt ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
                if let asking {
                    Button(asking.label, role: asking.answer == .decline ? .destructive : nil) { send(asking.row, asking.answer) }
                }
            }
    }

    @ViewBuilder private var rows: some View {
        Section {
            Picker("Volunteers", selection: $status) {
                Text("Waiting (\(counts?.waiting ?? 0))").tag("pending")
                Text("Approved (\(counts?.approved ?? 0))").tag("active")
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("volunteerStatus")
            if let failure {
                Text(failure).font(Font.pw.subheadline).foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("volunteerFailure")
            }
        }
        if failed {
            Section { HelpFailure(text: "This could not be loaded.") { Task { await load() } } }
        } else if let items {
            if items.isEmpty { Section { Text("None yet.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted) } }
            ForEach(VolunteerCard.cards(items, areas: areas)) { card in
                Section {
                    who(card.first)
                    about(card.first)
                    ForEach(card.rows) { row in area(row) }
                }
            }
            if !cursor.isEmpty {
                Section {
                    Button { Task { await more() } } label: {
                        Text(loadingMore ? "Loading…" : "More").font(Font.pw.subheadlineMedium).inkAction("arrow.down").tapTarget()
                    }
                    .buttonStyle(.plain).disabled(loadingMore)
                }
            }
        } else {
            ProgressView("Loading…")
        }
    }

    @ViewBuilder private func who(_ row: VolunteerQueueRow) -> some View {
        let name = Text(row.name).font(Font.pw.headline).foregroundStyle(Color.pwText)
        if let handle = People.door(row.username) {
            NavigationLink { PersonProfile(quilt: quilt, username: handle, close: close) } label: { name }
        } else {
            name
        }
    }

    private func about(_ row: VolunteerQueueRow) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FlowLayout(spacing: 6) {
                NoticePill(text: row.isMember == true ? "Member" : "Not a member")
                if row.paused == true { NoticePill(text: "Paused") }
                if row.kindClosed == true { NoticePill(text: "Not taking new volunteers") }
            }
            Text(row.kindName ?? "").font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
            ForEach(Array((row.answers ?? []).filter { !($0.answer ?? "").isEmpty }.enumerated()), id: \.offset) { _, answer in
                VStack(alignment: .leading, spacing: 2) {
                    Text(answer.prompt ?? "").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
                    Text(answer.answer ?? "").font(Font.pw.body).foregroundStyle(Color.pwText).textSelection(.enabled)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 4)
    }

    private func area(_ row: VolunteerQueueRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = row.areaName, !name.isEmpty { Text(name).font(Font.pw.body).foregroundStyle(Color.pwText) }
            if row.declinedBefore == true { NoticePill(text: "Declined before") }
            ActsRow(spacing: 20) {
                if row.status == "pending" {
                    act("Approve", "checkmark", row, .approve)
                    act("Decline", "xmark", row, .decline)
                } else {
                    act("End", "xmark", row, .decline)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("volunteerAreaRow")
    }

    private func act(_ title: String, _ symbol: String, _ row: VolunteerQueueRow, _ answer: VolunteerAnswer) -> some View {
        Button {
            if let ask = answer.confirmation(row) { asking = Pending(row: row, answer: answer, prompt: ask.prompt, label: ask.label) }
            else { send(row, answer) }
        } label: { Text(title).font(Font.pw.subheadlineMedium).inkAction(symbol).tapTarget() }
        .buttonStyle(.plain)
        .disabled(busy.contains(row.id))
        .accessibilityLabel([title, row.name, row.areaName ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityIdentifier("volunteer\(title)")
    }

    private func send(_ row: VolunteerQueueRow, _ answer: VolunteerAnswer) {
        guard !busy.contains(row.id) else { return }
        busy.insert(row.id)
        failure = nil
        Task {
            defer { busy.remove(row.id) }
            do {
                try await api.answerVolunteer(slug: patch.slug, area: row.id, answer)
                changed()
                // Read again whole: a yes moves the person's other rows too.
                await load()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "That could not be saved.")
            }
        }
    }

    private func load() async {
        let asked = status
        failed = false
        do {
            let page = try await api.volunteerQueue(slug: patch.slug, status: asked)
            guard asked == status else { return }
            items = page.items ?? []
            cursor = page.nextCursor ?? ""
            counts = page.counts
        } catch {
            if !Task.isCancelled && asked == status { failed = true }
        }
    }
    private func more() async {
        guard !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        let asked = status
        guard let page = try? await api.volunteerQueue(slug: patch.slug, status: asked, after: cursor), asked == status else { return }
        items = (items ?? []) + (page.items ?? [])
        cursor = page.nextCursor ?? ""
    }
}

// MARK: - Signing up

private struct VolunteerSections: View {
    let patch: Patch
    let volunteering: Volunteering
    let api: PatchworkAPI
    let took: (Volunteering) -> Void

    private var moved: Bool { !(patch.movedTo ?? "").isEmpty }
    private var member: Bool { volunteering.viewer?.member == true }
    private var kinds: [VolunteerKind] { volunteering.kinds ?? [] }
    private func mine(_ kind: String) -> VolunteerAsk? { (volunteering.mine ?? []).first { $0.kindId == kind } }

    var body: some View {
        if volunteering.viewer?.banned == true {
            line("You’re banned from this patch, so you can’t volunteer here.")
        } else if moved {
            line("This patch has moved.")
            ForEach(volunteering.mine ?? []) { ask in card(named(ask), ask, frozen: true) }
        } else if kinds.isEmpty && volunteering.closedAsks.isEmpty {
            line("Nothing here yet.")
        } else {
            if !member && !kinds.isEmpty { line("Once approved, you’re a member of \(patch.name).") }
            ForEach(kinds) { kind in card(kind, mine(kind.id), frozen: false) }
            ForEach(volunteering.closedAsks) { ask in card(named(ask), ask, frozen: true) }
        }
    }

    private func line(_ text: String) -> some View {
        Section { Text(text).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted).fixedSize(horizontal: false, vertical: true) }
    }
    private func named(_ ask: VolunteerAsk) -> VolunteerKind {
        kinds.first { $0.id == ask.kindId } ?? VolunteerKind(id: ask.kindId, name: ask.kindName ?? "")
    }
    private func card(_ kind: VolunteerKind, _ ask: VolunteerAsk?, frozen: Bool) -> some View {
        VolunteerKindCard(patch: patch, kind: kind, areas: volunteering.areas ?? [], mine: ask, member: member, frozen: frozen,
                          closed: frozen && !moved, api: api) { took(volunteering.with($0, for: kind.id)) }
    }
}

/// One kind of help, for the person looking at it: what it is, its questions
/// and areas, and where each area stands once they have asked.
private struct VolunteerKindCard: View {
    let patch: Patch
    let kind: VolunteerKind
    let areas: [HelpArea]
    let mine: VolunteerAsk?
    let member: Bool
    /// A closed kind, or a patch that has moved: pause or leave, no more.
    let frozen: Bool
    let closed: Bool
    let api: PatchworkAPI
    let saved: (VolunteerAsk?) -> Void

    @EnvironmentObject private var session: QuiltSession
    @State private var draft: VolunteerDraft
    @State private var listed: Bool
    @State private var busy = false
    @State private var failure: String?
    @State private var note: String?
    @State private var leaving = false

    init(patch: Patch, kind: VolunteerKind, areas: [HelpArea], mine: VolunteerAsk?, member: Bool, frozen: Bool, closed: Bool,
         api: PatchworkAPI, saved: @escaping (VolunteerAsk?) -> Void) {
        self.patch = patch
        self.kind = kind
        self.areas = areas
        self.mine = mine
        self.member = member
        self.frozen = frozen
        self.closed = closed
        self.api = api
        self.saved = saved
        _draft = State(initialValue: VolunteerDraft(kind: kind, mine: mine))
        _listed = State(initialValue: mine?.visible != false)
    }

    private var standing: [VolunteerStanding] { VolunteerStanding.rows(mine, areas: areas) }
    /// Under a form that lists the areas, only what has no line of its own.
    private var loose: [VolunteerStanding] {
        let names = Set(areas.map(\.name))
        return frozen || areas.isEmpty ? standing : standing.filter { !names.contains($0.name) }
    }
    private var changed: Bool {
        guard let mine else { return true }
        return draft.body(kind, areas: areas) != VolunteerDraft(kind: kind, mine: mine).body(kind, areas: areas)
            || (!member && (mine.visible != false) != listed)
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(kind.name).font(Font.pw.headline).foregroundStyle(Color.pwText)
                    if mine?.paused == true { NoticePill(text: "Paused") }
                }
                if !frozen {
                    if let about = kind.description, !about.isEmpty { Text(about).font(Font.pw.body).foregroundStyle(Color.pwText) }
                    if let words = kind.guidelinesVolunteer, !words.isEmpty {
                        Text("Before you lend a hand").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                        Text(words).font(Font.pw.body).foregroundStyle(Color.pwText).textSelection(.enabled)
                    }
                }
                ForEach(loose) { row in
                    Text([row.name, row.status].filter { !$0.isEmpty }.joined(separator: ": "))
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                }
                if closed { Text("Not taking volunteers now.").font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            if !frozen { form }
            if let failure {
                Label(failure, systemImage: "exclamationmark.circle").font(Font.pw.footnote).foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("volunteerProblem")
            } else if let note {
                Text(note).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
            }
            // On the one row: a section hands a modifier to every row it has.
            acts
                .confirmationDialog("Step back from \(kind.name)?", isPresented: $leaving, titleVisibility: .visible) {
                    Button("Step back", role: .destructive) { stepBack() }
                }
        }
    }

    @ViewBuilder private var form: some View {
        ForEach(areas) { area in
            let stands = standing.first { $0.name == area.name }
            if let stands, stands.again != nil {
                areaName(area.name, stands.status)
            } else {
                Toggle(isOn: Binding(get: { draft.areaIDs.contains(area.id) },
                                     set: { if $0 { draft.areaIDs.insert(area.id) } else { draft.areaIDs.remove(area.id) } })) {
                    areaName(area.name, stands?.status)
                }
                .tint(Color.pwAccent)
                .accessibilityIdentifier("volunteerArea-\(area.name)")
            }
        }
        ForEach(kind.questions ?? []) { question in
            FormField(title: question.prompt, required: question.required == true) {
                TextField(question.prompt, text: Binding(get: { draft.answers[question.id] ?? "" }, set: { draft.answers[question.id] = $0 }), axis: .vertical)
                    .lineLimit(2...6).fieldStyle()
                    .accessibilityIdentifier("volunteerAnswer")
            }
            .padding(.vertical, 4)
        }
        if !member {
            Toggle(isOn: $listed) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("List me publicly as a member").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                    Text("\(PatchInvitation.listingNote(patch.publicMemberList)) Its admins and members see you either way.")
                        .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                }
            }
            .tint(Color.pwAccent)
        }
    }

    private func areaName(_ name: String, _ status: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Font.pw.body).foregroundStyle(Color.pwText)
            if let status { Text(status).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted) }
        }
    }

    private var acts: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !frozen {
                Button { send() } label: {
                    Text(busy ? "Sending…" : mine == nil ? "Lend a hand" : "Save").font(Font.pw.subheadlineSemibold)
                        .foregroundStyle(busy || !changed ? Color.pwTextMuted : Color.pwOnAccent).frame(minHeight: 30)
                }
                .buttonStyle(.borderedProminent).tint(Color.pwAccent)
                .disabled(busy || !changed)
                .accessibilityIdentifier("volunteerSend")
            }
            if let mine {
                ActsRow(spacing: 20) {
                    if !frozen && VolunteerStanding.offersAskAgain(mine, areas: areas) {
                        quiet("Ask again", "arrow.clockwise") { put(askAgain: true) }
                    }
                    quiet(mine.paused == true ? "Resume" : "Pause", mine.paused == true ? "play" : "pause") { pause(mine.paused != true) }
                    quiet("Step back", "xmark") { leaving = true }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func quiet(_ title: String, _ symbol: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).font(Font.pw.subheadlineMedium).inkAction(symbol).tapTarget() }
            .buttonStyle(.plain).disabled(busy)
            .accessibilityIdentifier("volunteer-\(title)")
    }

    private func send() {
        if let problem = draft.problem(kind, areas: areas, mine: mine) { failure = problem; return }
        put(askAgain: false)
    }
    private func put(askAgain: Bool) {
        let asking = mine == nil || askAgain
        run(asking ? "Sent." : "Saved.") {
            let ask = try await api.volunteer(slug: patch.slug, kind: kind.id,
                                              draft.body(kind, areas: areas, visible: member ? nil : listed, askAgain: askAgain))
            draft = VolunteerDraft(kind: kind, mine: ask)
            saved(ask)
        }
    }
    private func pause(_ paused: Bool) {
        run(paused ? "Paused." : "Resumed.") { saved(try await api.pauseVolunteering(slug: patch.slug, kind: kind.id, paused)) }
    }
    private func stepBack() {
        run("You’ve stepped back.") {
            try await api.stepBack(slug: patch.slug, kind: kind.id)
            draft = VolunteerDraft(kind: kind, mine: nil)
            saved(nil)
        }
    }
    private func run(_ done: String, _ act: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        failure = nil
        note = nil
        Task {
            defer { busy = false }
            do { try await act(); note = done }
            catch APIError.unauthenticated { session.signedOut() }
            catch { failure = ProposalDetailView.sentence(error, fallback: "That could not be saved.") }
        }
    }
}
