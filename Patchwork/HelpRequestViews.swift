// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// One request for help (web `PatchHelpRequest.svelte`), asking for one
// (`PatchHelpAsk.svelte`) and taking one down for somebody else
// (`PatchHelpRequestNew.svelte`).

struct HelpRequestView: View {
    let quilt: Quilt
    let id: String
    /// Named by whoever opened it, for the patch's name and its clock.
    let patch: Patch
    var close: (() -> Void)? = nil
    var changed: () -> Void = {}

    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var request: HelpRequest?
    @State private var missing = false
    @State private var failed = false
    @State private var busy = false
    @State private var failure: String?
    /// The people ticked, while a coordinator is choosing.
    @State private var chosen: Set<String> = []
    @State private var declining = false
    @State private var message = ""
    @State private var confirming: Confirming?

    private enum Confirming { case leave, withdraw }
    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }

    var body: some View {
        List {
            Group {
                if let request {
                    facts(request)
                    people(request)
                    acts(request)
                } else if missing {
                    Text("This request is not here, or not yours to read.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                        .accessibilityIdentifier("helpRequestMissing")
                } else if failed {
                    Section {
                        Text("This could not be loaded.").font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(.plain).font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                    }
                } else {
                    ProgressView("Loading…")
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle(request?.title ?? "Request").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .task { if request == nil { await load() } }
        .refreshable { await load() }
        .quiltSheet(isPresented: $declining) { declineSheet }
        .confirmationDialog(confirming == .withdraw ? "Withdraw this request? Anyone helping is told." : "The coordinator is told.",
                            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }), titleVisibility: .visible) {
            if confirming == .withdraw {
                Button("Withdraw", role: .destructive) { run { try await api.helpAct(id, "withdraw") } }
            } else {
                Button(request?.myHelp?.accepted == true ? "Step back" : "Decline", role: .destructive) { leave() }
            }
        }
    }

    private func facts(_ request: HelpRequest) -> some View {
        Section {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(request.title).font(Font.pw.title3).foregroundStyle(Color.pwText)
                NoticePill(text: request.stateWord).accessibilityIdentifier("helpRequestState")
            }
            if request.erased == true {
                Text("The details were removed.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
            } else {
                if let who = request.whoFor(patch: patch.name) {
                    fact("For", [who, request.recipient?.contact ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                }
                if let when = request.when(zone: session.eventZone(for: patch)) { fact("When", when) }
                fact("Area", request.areaName ?? "Not sure")
                if let address = request.address, !address.isEmpty { fact("Address", address) }
                if (request.handsWanted ?? 1) > 1 { fact("People needed", "\(request.handsWanted ?? 1)") }
                if let words = request.description, !words.isEmpty {
                    Text(words).font(Font.pw.body).foregroundStyle(Color.pwText).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let words = request.declinedMessage, !words.isEmpty { fact("Declined", words) }
            }
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
            Text(value).font(Font.pw.body).foregroundStyle(Color.pwText).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func people(_ request: HelpRequest) -> some View {
        if request.can?.assign == true {
            Section {
                if request.choices.isEmpty {
                    Text("No approved volunteers for this.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                } else {
                    ForEach(request.choices) { person in
                        let on = (request.helpers ?? []).contains { $0.userId == person.userId }
                        Toggle(isOn: Binding(get: { chosen.contains(person.userId) },
                                             set: { if $0 { chosen.insert(person.userId) } else { chosen.remove(person.userId) } })) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(person.name).font(Font.pw.body).foregroundStyle(Color.pwText)
                                if on || person.quieted == true {
                                    FlowLayout(spacing: 6) {
                                        if on { NoticePill(text: person.word) }
                                        if person.quieted == true { NoticePill(text: "Notifications off") }
                                    }
                                }
                            }
                        }
                        .tint(Color.pwAccent).disabled(busy)
                        .accessibilityIdentifier("helper-\(person.username ?? person.userId)")
                    }
                    let picked = chosen != Set((request.helpers ?? []).map(\.userId))
                    Button {
                        // In the order listed, which is the order they were put on.
                        let people = request.choices.map(\.userId).filter(chosen.contains)
                        run { try await api.setHelpers(id, people) }
                    } label: { prominent("Save who helps", ready: picked && !busy) }
                    .buttonStyle(.borderedProminent).tint(Color.pwAccent).disabled(!picked || busy)
                    .accessibilityIdentifier("helpersSave")
                }
            } header: {
                heading("Who helps · \(request.placesTaken) of \(request.handsWanted ?? 1) accepted")
            }
        } else if let helpers = request.helpers, !helpers.isEmpty {
            Section {
                ForEach(helpers) { person in
                    HStack { Text(person.name).font(Font.pw.body).foregroundStyle(Color.pwText); Spacer(); NoticePill(text: person.word) }
                }
            } header: { heading("Who helps") }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
    }

    @ViewBuilder private func acts(_ request: HelpRequest) -> some View {
        let can = request.can
        Section {
            if let failure {
                Label(failure, systemImage: "exclamationmark.circle").font(Font.pw.footnote).foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("helpRequestFailure")
            }
            if can?.review == true { primary("Open") { try await api.reviewHelp(id, open: true) } }
            if can?.accept == true { primary("Accept") { try await api.helpAct(id, "accept") } }
            if can?.markGiven == true && request.myHelp?.given != true { primary("Mark as given") { try await api.helpAct(id, "given") } }
            if can?.confirm == true { primary("It was done") { try await api.helpAct(id, "confirm") } }
            if can?.notDone == true { quiet("It was not done", "arrow.uturn.left") { run { try await api.helpAct(id, "not-done") } } }
            if can?.declineOffer == true { quiet(request.myHelp?.accepted == true ? "Step back" : "Decline", "xmark") { confirming = .leave } }
            if can?.decline == true { quiet("Decline this request", "xmark") { declining = true } }
            if can?.withdraw == true { quiet("Withdraw", "trash") { confirming = .withdraw } }
        }
    }

    private func prominent(_ title: String, ready: Bool) -> some View {
        Text(title).font(Font.pw.subheadlineSemibold).foregroundStyle(ready ? Color.pwOnAccent : Color.pwTextMuted).frame(minHeight: 30)
    }
    private func primary(_ title: String, _ act: @escaping () async throws -> Void) -> some View {
        Button { run(act) } label: { prominent(title, ready: !busy) }
            .buttonStyle(.borderedProminent).tint(Color.pwAccent).disabled(busy)
            .accessibilityIdentifier("help-\(title)")
    }
    private func quiet(_ title: String, _ symbol: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(title).font(Font.pw.subheadlineMedium).inkAction(symbol).tapTarget() }
            .buttonStyle(.plain).disabled(busy)
            .accessibilityIdentifier("help-\(title)")
    }

    private var declineSheet: some View {
        NavigationStack {
            ScrollView {
                FormField(title: "Message", hint: "Sent to whoever asked. You can leave it empty.") {
                    TextField("Message", text: $message, axis: .vertical).lineLimit(3...8).fieldStyle()
                        .accessibilityIdentifier("helpDeclineMessage")
                }
                .padding(20)
            }
            .background(Color.pwGround)
            .navigationTitle("Decline").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { declining = false } } }
            .safeAreaInset(edge: .bottom) {
                SheetFootButton(title: "Decline", ready: !busy, identifier: "helpDeclineSend") {
                    let words = message.trimmingCharacters(in: .whitespacesAndNewlines)
                    declining = false
                    run { try await api.reviewHelp(id, open: false, message: words) }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Declining an offer lets go of the request, and most of the time this
    /// reader may no longer read it, so the page goes with it.
    private func leave() {
        run(reading: false) {
            try await api.helpAct(id, "decline")
            dismiss()
        }
    }

    private func run(reading: Bool = true, _ act: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await act()
                changed()
                if reading { await load() }
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "That could not be saved.")
            }
        }
    }

    private func load() async {
        failed = false
        do {
            let read = try await api.helpRequest(id)
            request = read
            chosen = Set((read.helpers ?? []).map(\.userId))
        } catch let error as APIError where error.httpStatus == 404 {
            request = nil
            missing = true
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            if !Task.isCancelled && request == nil { failed = true }
        }
    }
}

// MARK: - The form

/// What somebody writes a request on: a member for themselves, or a
/// coordinator for a person who phoned or for the patch.
private struct HelpRequestFields: View {
    @Binding var draft: HelpRequestDraft
    let kinds: [HelpAskingKind]
    let areas: [HelpArea]
    let patchName: String
    private var kind: HelpAskingKind? { kinds.first { $0.id == draft.kindID } }

    var body: some View {
        if draft.who != .me {
            Picker("Who it is for", selection: $draft.who) {
                Text("A person").tag(HelpRequestDraft.For.person)
                Text(patchName).tag(HelpRequestDraft.For.patch)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("helpFor")
        }
        if draft.who == .person {
            FormField(title: "Name", required: true) {
                TextField("Name", text: $draft.name).fieldStyle().accessibilityIdentifier("helpName")
            }
            FormField(title: "Contact", required: true) { contact }
        }
        if kinds.count > 1 {
            FormField(title: "Help type", required: true) {
                Picker("Help type", selection: $draft.kindID) {
                    Text("Choose").tag("")
                    ForEach(kinds) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.menu).labelsHidden().tint(Color.pwText)
                .accessibilityIdentifier("helpKind")
            }
        } else if let kind {
            Text(kind.name).font(Font.pw.headline).foregroundStyle(Color.pwText)
        }
        if draft.who == .me, let kind {
            if let about = kind.description, !about.isEmpty { Text(about).font(Font.pw.body).foregroundStyle(Color.pwText) }
            if let words = kind.guidelinesAsk, !words.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Before you ask").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                    Text(words).font(Font.pw.body).foregroundStyle(Color.pwText).textSelection(.enabled)
                }
            }
        }
        if !areas.isEmpty {
            FormField(title: "Area") {
                Picker("Area", selection: $draft.areaID) {
                    Text("Not sure").tag("")
                    ForEach(areas) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.menu).labelsHidden().tint(Color.pwText)
                .accessibilityIdentifier("helpArea")
            }
        }
        FormField(title: draft.who == .me ? "What you need" : "What is needed", required: true) {
            TextField(draft.who == .me ? "What you need" : "What is needed", text: $draft.description, axis: .vertical)
                .lineLimit(3...10).fieldStyle()
                .accessibilityIdentifier("helpDescription")
        }
        FormField(title: "Address", hint: "A volunteer sees it after they accept.") {
            TextField("Address", text: $draft.address, axis: .vertical).lineLimit(1...3)
                .textContentType(.fullStreetAddress).fieldStyle()
                .accessibilityIdentifier("helpAddress")
        }
        if draft.who == .me { FormField(title: "How to reach you") { contact } }
        FormField(title: "When", hint: draft.dates.count > 1 ? "Each date is a request of its own." : nil) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(draft.dates.indices, id: \.self) { index in
                    HStack {
                        DatePicker("Date \(index + 1)", selection: date(index), displayedComponents: .date)
                            .labelsHidden().tint(Color.pwAccent)
                        Spacer()
                        Button { draft.dates.remove(at: index) } label: { Image(systemName: "xmark").tapTarget() }
                            .buttonStyle(.plain).foregroundStyle(Color.pwText)
                            .accessibilityLabel("Remove date \(index + 1)")
                    }
                }
                if draft.dates.count < HelpRequests.mostDates {
                    Button { addDate() } label: { Text("Add a date").font(Font.pw.subheadlineMedium).inkAction("plus").tapTarget() }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("helpAddDate")
                }
            }
        }
        Stepper("People needed: \(draft.hands)", value: $draft.hands, in: 1...HelpRequests.mostHands)
            .font(Font.pw.body).foregroundStyle(Color.pwText)
            .accessibilityIdentifier("helpHands")
    }

    private var contact: some View {
        TextField("Phone or email", text: $draft.contact)
            .textInputAutocapitalization(.never).autocorrectionDisabled().fieldStyle()
            .accessibilityIdentifier("helpContact")
    }
    /// A row being removed may be read once more on its way out.
    private func date(_ index: Int) -> Binding<Date> {
        Binding(get: { draft.dates.indices.contains(index) ? draft.dates[index] : Date() },
                set: { if draft.dates.indices.contains(index) { draft.dates[index] = $0 } })
    }
    /// A first date is today; another is the day after the last.
    private func addDate() {
        let next = draft.dates.last.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } ?? Date()
        draft.dates.append(next)
    }
}

/// Saying what went wrong, over the form's own act.
private struct HelpFormFailure: View {
    let text: String?
    var body: some View {
        if let text {
            Label(text, systemImage: "exclamationmark.circle").font(Font.pw.footnote).foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("helpFormFailure")
        }
    }
}

// MARK: - Asking for a hand

struct AskForAHandView: View {
    let quilt: Quilt
    let patch: Patch
    var close: (() -> Void)? = nil
    var changed: () -> Void = {}

    @EnvironmentObject private var session: QuiltSession
    @State private var asking: HelpAsking?
    @State private var asked: [HelpRequest] = []
    @State private var draft = HelpRequestDraft(who: .me)
    @State private var refused = false
    @State private var failed = false
    @State private var busy = false
    @State private var failure: String?
    @State private var sent: String?
    @State private var opened: Opened?
    @State private var stale = false

    private struct Opened: Hashable, Identifiable { let id: String }
    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }
    private var kinds: [HelpAskingKind] { asking?.kinds ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if refused {
                    muted("This is for members of the patch.")
                } else if failed {
                    muted("This could not be loaded.")
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(.plain).font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                } else if asking == nil {
                    ProgressView("Loading…").frame(maxWidth: .infinity)
                } else {
                    if let sent { muted(sent).accessibilityIdentifier("helpSent") }
                    if kinds.isEmpty { muted("Nothing to ask for right now.") } else {
                        HelpRequestFields(draft: $draft, kinds: kinds, areas: asking?.areas ?? [], patchName: patch.name)
                        HelpFormFailure(text: failure)
                    }
                    if !asked.isEmpty { requests }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.pwGround)
        .navigationTitle("Ask for a hand").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .safeAreaInset(edge: .bottom) {
            if !kinds.isEmpty && !refused {
                SheetFootButton(title: busy ? "Sending…" : "Ask", ready: !busy, identifier: "helpAsk", action: send)
            }
        }
        .navigationDestination(item: $opened) { opened in
            HelpRequestView(quilt: quilt, id: opened.id, patch: patch, close: close) { stale = true; changed() }
        }
        .task { if asking == nil { await load() } }
        .onAppear { if stale { stale = false; Task { await readAsked() } } }
    }

    private func muted(_ text: String) -> some View {
        Text(text).font(Font.pw.body).foregroundStyle(Color.pwTextMuted).fixedSize(horizontal: false, vertical: true)
    }

    private var requests: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("Your requests").font(Font.pw.headline).foregroundStyle(Color.pwText)
            ForEach(asked) { item in
                Button { opened = Opened(id: item.id) } label: {
                    HelpRow(title: item.title, detail: HelpRequests.line(item.stateWord, item, zone: session.eventZone(for: patch)))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("askedRow")
            }
        }
    }

    private func load() async {
        failed = false
        refused = false
        do {
            let read = try await api.helpAsking(slug: patch.slug)
            asking = read
            if read.kinds?.count == 1 { draft.kindID = read.kinds?.first?.id ?? "" }
            await readAsked()
        } catch let error as APIError where [401, 403, 404].contains(error.httpStatus ?? 0) {
            refused = true
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }
    /// The form still works without the list under it.
    private func readAsked() async {
        if let mine = try? await api.myHelpRequests(slug: patch.slug) { asked = mine.asked ?? [] }
    }

    private func send() {
        if let problem = draft.problem { failure = problem; return }
        guard !busy else { return }
        busy = true
        failure = nil
        sent = nil
        Task {
            defer { busy = false }
            do {
                let made = try await api.requestHelp(slug: patch.slug, draft.body)
                draft = HelpRequestDraft(who: .me, kindID: kinds.count == 1 ? kinds[0].id : "")
                changed()
                await readAsked()
                if made.ids.count == 1 { opened = Opened(id: made.ids[0]) } else { sent = "Sent. \(made.ids.count) requests, one for each date." }
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "That did not send. Try again.")
            }
        }
    }
}

// MARK: - Taking one down

/// A request a coordinator writes for somebody who needs no account, or for
/// the patch itself. It opens at once: whoever writes it would review it.
struct HelpRequestSheet: View {
    let quilt: Quilt
    let patch: Patch
    let added: () -> Void
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var setup: HelpAsking?
    @State private var draft = HelpRequestDraft(who: .person)
    @State private var failed = false
    @State private var busy = false
    @State private var failure: String?

    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }
    private var kinds: [HelpAskingKind] { (setup?.kinds ?? []).filter { $0.active != false } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if failed {
                        Text("This could not be loaded.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(.plain).font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                    } else if setup == nil {
                        ProgressView("Loading…").frame(maxWidth: .infinity)
                    } else if kinds.isEmpty {
                        Text("No help types are on.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                    } else {
                        HelpRequestFields(draft: $draft, kinds: kinds, areas: setup?.areas ?? [], patchName: patch.name)
                        HelpFormFailure(text: failure)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.pwGround)
            .navigationTitle("Add a request").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                SheetFootButton(title: busy ? "Adding…" : "Add", ready: !busy && !kinds.isEmpty, identifier: "helpAdd", action: add)
            }
            .task { if setup == nil { await load() } }
        }
        .interactiveDismissDisabled(busy)
    }

    private func load() async {
        failed = false
        do {
            setup = try await api.helpSetup(slug: patch.slug)
            if kinds.count == 1 { draft.kindID = kinds[0].id }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    private func add() {
        if let problem = draft.problem { failure = problem; return }
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                _ = try await api.requestHelp(slug: patch.slug, draft.body)
                added()
                dismiss()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "That could not be saved.")
            }
        }
    }
}
