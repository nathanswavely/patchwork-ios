// SPDX-License-Identifier: MPL-2.0

import MapKit
import SwiftUI

/// The quilt's calendar: flat, soonest first, the way the web reads it. No
/// day headers — a gathering is one row among the next ones, and grouping
/// by day made a quiet week look like a wall of empty headings.
struct EventList: View {
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dynamicTypeSize) private var textSize
    let quilt: Quilt
    /// Set when this list is one patch's own calendar, which is also where
    /// the standing subscriptions belong.
    var slug: String? = nil
    var close: (() -> Void)? = nil
    @State private var events: [PatchworkEvent] = []
    @State private var cursor: String?
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var dates = EventDateFilter()
    @State private var pickingRange = false

    /// The quilt's own zone decides what "today" means. A reader on tour
    /// asking for tonight is asking about the quilt's night, not theirs.
    private var zone: TimeZone { TimeZone(identifier: session.instance?.geography.timezone ?? "") ?? .current }
    /// The tag chips and the search chip narrow the calendar through the
    /// host patch, as they do on the web: an event has no tags of its own.
    /// The host is looked up in the whole quilt even in My Quilt, because the
    /// server's scope already chose the events, and a followed patch's
    /// confirmed link brings in nights hosted by a patch the reader does not
    /// hold (web ADR 032) — its tags still have to answer the filter.
    private var visiblePatchIDs: Set<String> {
        Set(session.wholeQuilt.filter { QuiltLayout.matches($0, query: session.query, tags: session.tags) }.map(\.id))
    }
    private var visiblePatchSlugs: Set<String> {
        let ids = visiblePatchIDs
        return Set(session.wholeQuilt.filter { ids.contains($0.id) }.map(\.slug))
    }
    private var filtered: [PatchworkEvent] {
        guard session.activeFilterCount > 0 else { return events }
        let ids = visiblePatchIDs, slugs = visiblePatchSlugs
        return events.filter { event in
            if let nodeId = event.nodeId { return ids.contains(nodeId) }
            if let nodeSlug = event.nodeSlug { return slugs.contains(nodeSlug) }
            return false
        }
    }
    private var forRange: String { dates.isActive ? " for this date range" : "" }
    /// The quilt's lens, where it applies: the quilt-wide calendar reads
    /// through it, and a patch's own calendar never does — it is already one
    /// patch, and narrowing it to the reader's own could only empty it.
    private var scope: QuiltScope { slug == nil ? session.scope : .whole }

    var body: some View {
        List {
            // One Group so the rows take the card surface (see GroundedList).
            Group {
            Section {
                dateControl
            } footer: {
                Text("Times are shown in each event’s local time zone.")
            }
            Section {
                ForEach(filtered) { event in
                    NavigationLink { EventDetail(quilt: quilt, initial: event, close: close) } label: {
                        EventRow(event: event, on: slug)
                    }.accessibilityIdentifier("eventRow")
                }
            } header: { Text("Coming up") }
            if let cursor, !cursor.isEmpty {
                Button("Load more events") { Task { await load(after: cursor) } }.disabled(loading)
            }
            if loading { ProgressView("Loading events…") }
            // Where a mute has its only effect, so where each can be lifted.
            if slug == nil && scope == .whole { MutedPatchesSection() }
            if let error {
                Section {
                    Text(error).foregroundStyle(Color.pwTextMuted)
                    Button("Try again") { Task { await load(after: events.isEmpty ? nil : cursor) } }
                }
            }
            }.listRows()
        }
        .groundedList()
        .navigationTitle("Events")
        .toolbar {
            if let slug { ToolbarItem(placement: .topBarTrailing) { SubscribeMenu(api: PatchworkAPI(base: quilt.url), slug: slug) } }
            if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
        }
        .overlay { emptyState }
        .quiltSheet(isPresented: $pickingRange) { CustomRangeSheet(filter: $dates, timeZone: zone) }
        .task { if !loaded { await load() } }
        .onChange(of: dates) { _, _ in Task { await load() } }
        .onChange(of: session.scope) { _, _ in if slug == nil { Task { await load() } } }
        // An event edited or deleted from its page behind this list.
        .onChange(of: session.eventRevision) { _, _ in Task { await load() } }
        .refreshable { await load() }
    }

    /// One control, worded as the web words it, opened as a native menu: the
    /// presets with a checkmark on the live one, and the custom range behind
    /// its own step because two dates are not a menu item.
    private var dateControl: some View {
        Menu {
            Picker("Date", selection: presetBinding) {
                ForEach(EventDatePreset.offered) { Text($0.label).tag($0) }
            }
            Divider()
            Button("Custom range…") { pickingRange = true }
        } label: {
            // A menu is a control, and its label is still words: ink, with
            // the control's own glyph doing what the colour did. At the
            // accessibility sizes the menu squeezed "Date" until it broke
            // mid-word, so there the calendar glyph stands for the word.
            HStack {
                if textSize.isAccessibilitySize {
                    Image(systemName: "calendar").font(Font.pw.subheadlineMedium).foregroundStyle(Color.pwText)
                } else {
                    Label("Date", systemImage: "calendar").font(Font.pw.subheadlineMedium).foregroundStyle(Color.pwText)
                }
                Spacer()
                Text(dates.label(timeZone: zone)).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                Image(systemName: "chevron.up.chevron.down").font(Font.pw.caption2).foregroundStyle(Color.pwTextMuted)
            }
        }
        .accessibilityIdentifier("dateFilter")
        .accessibilityLabel("Date filter")
        .accessibilityValue(dates.label(timeZone: zone))
    }
    private var presetBinding: Binding<EventDatePreset> {
        Binding(get: { dates.preset }, set: { dates = EventDateFilter(preset: $0) })
    }

    /// Two different silences. A filter that empties the list is standing
    /// state and says so, with the way out beside it; an empty calendar is
    /// nobody's mistake.
    @ViewBuilder private var emptyState: some View {
        if loaded && !loading && error == nil && filtered.isEmpty {
            // In My Quilt both silences name the lens, and both offer the
            // whole quilt back beside whatever else would clear them.
            if scope == .my && session.activeFilterCount > 0 {
                ContentUnavailableView {
                    Label("No events match your filter in My Quilt", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Nothing from the patches you follow or join matches what you picked\(forRange).")
                } actions: {
                    Button("Clear filter") { session.clearFilters() }
                        .font(Font.pw.headline).buttonStyle(.borderedProminent).foregroundStyle(Color.pwOnAccent)
                    Button("Show the whole quilt") { session.scope = .whole }
                        .font(Font.pw.subheadlineMedium).accessibilityIdentifier("showWholeQuilt")
                }
                .accessibilityIdentifier("eventsMyFilteredEmpty")
            } else if scope == .my {
                ContentUnavailableView {
                    Label("No events in My Quilt", systemImage: "calendar")
                } description: {
                    Text(dates.isActive ? "Nothing from the patches you follow or join in this range." : "The patches you follow or join have nothing coming up.")
                } actions: {
                    Button("Show the whole quilt") { session.scope = .whole }
                        .font(Font.pw.subheadlineMedium).accessibilityIdentifier("showWholeQuilt")
                }
                .accessibilityIdentifier("eventsMyEmpty")
            } else if session.activeFilterCount > 0 {
                ContentUnavailableView {
                    Label("No events match your filter", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Nothing on this quilt matches what you picked\(forRange).")
                } actions: {
                    Button("Clear filter") { session.clearFilters() }
                        .font(Font.pw.headline).buttonStyle(.borderedProminent).foregroundStyle(Color.pwOnAccent)
                }
                .accessibilityIdentifier("eventsFilteredEmpty")
            } else {
                ContentUnavailableView(
                    dates.isActive ? "No events in this range" : "No upcoming events",
                    systemImage: "calendar",
                    description: Text(dates.isActive ? "Try a wider date range." : "Check back for the next gathering.")
                )
                .accessibilityIdentifier("eventsEmpty")
            }
        }
    }

    private func load(after: String? = nil) async {
        guard !loading else { return }
        loading = true; error = nil
        defer { loading = false; loaded = true }
        let bounds = EventDateBounds.resolve(dates, timeZone: zone)
        let asked = scope
        do {
            let page = try await PatchworkAPI(base: quilt.url)
                .events(slug: slug, after: after, fromInstant: bounds.from, toInstant: bounds.to, scope: asked.value)
            // The lens moved while this was in flight: its answer belongs to
            // the other scope, so it is not drawn, and the list asks again
            // once this load has let go of `loading`.
            guard asked == scope else { Task { await load() }; return }
            if after == nil { events = page.items ?? [] }
            else {
                let ids = Set(events.map(\.id))
                events += (page.items ?? []).filter { !ids.contains($0.id) }
            }
            cursor = page.nextCursor
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

/// A row leads with a calendar square and states the facts a person scans
/// for — when, what, where, and whose — with whatever else the event says
/// about itself as quiet words under the title (web `EventListRow.svelte`).
struct EventRow: View {
    let event: PatchworkEvent
    /// The patch whose own calendar this row is on.
    var on: String? = nil
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dynamicTypeSize) private var textSize
    /// The host, from the whole tree rather than the scoped one, so a lens on
    /// the quilt never strips a row of its mark.
    private var host: Patch? {
        guard let slug = event.nodeSlug else { return nil }
        return session.wholeQuilt.first { $0.slug == slug } ?? session.patches.first { $0.slug == slug }
    }
    var body: some View {
        // At the accessibility sizes a square beside the words would leave
        // the words a sliver, so the date is a line of its own there.
        if textSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 5) {
                Text(event.shortDateLabel).font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                facts
            }
            .padding(.vertical, 5)
        } else {
            HStack(alignment: .top, spacing: 12) {
                EventDateSquare(event: event)
                facts
            }
            .padding(.vertical, 5)
        }
    }
    private var facts: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(event.title).font(Font.pw.headline).calledOff(event.cancelled)
            if EventRowFacts.any(event) { FlowLayout(spacing: 6) { EventRowFacts(event: event) } }
            if let location = event.location, !location.isEmpty {
                Text(location).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted).lineLimit(2)
            }
            if let hosts = event.hostsLine(on: on) {
                HStack(spacing: 6) {
                    // The host's own mark — its identity colour and motif,
                    // the disc its card and tile wear — so a row says whose
                    // night it is at a glance. A host the tree does not hold
                    // goes by its name alone rather than a stand-in glyph.
                    if let host {
                        MotifDisc(patch: host, tagMotifs: session.tagMotifs, side: 16, colorMode: session.colorMode)
                    }
                    Text(hosts.names).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted).lineLimit(1)
                    if hosts.more > 0 {
                        Text("+\(hosts.more)").font(Font.pw.captionSemibold).foregroundStyle(Color.pwTextMuted)
                            .accessibilityLabel("and \(hosts.more) more")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What an event's visibility says, wherever an event is drawn. A public
/// event wears nothing: a chip on every row says nothing at all. Words, not
/// a glyph — "who can see this" is not something an icon says unambiguously.
struct EventTierChip: View {
    let event: PatchworkEvent
    var body: some View {
        if let label = event.tierLabel { EventBadge(text: label) }
    }
}

/// A quiet outlined pill. Status never wears a colour here; it wears words.
struct EventBadge: View {
    let text: String
    var body: some View {
        Text(text)
            .font(Font.pw.caption2Semibold)
            .foregroundStyle(Color.pwTextMuted)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(Color.pwBorder))
    }
}

/// Two dates and an Apply, in the system's own pickers.
struct CustomRangeSheet: View {
    @Binding var filter: EventDateFilter
    let timeZone: TimeZone
    @Environment(\.dismiss) private var dismiss
    @State private var from = Date()
    @State private var to = Date()
    @State private var hasEnd = true
    var body: some View {
        NavigationStack {
            Form {
                DatePicker("From", selection: $from, displayedComponents: .date)
                Toggle("Set an end date", isOn: $hasEnd)
                if hasEnd { DatePicker("To", selection: $to, in: from..., displayedComponents: .date) }
            }
            .navigationTitle("Custom range").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        filter = EventDateFilter(preset: .custom, customFrom: from, customTo: hasEnd ? to : nil)
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            from = filter.customFrom ?? Date()
            to = filter.customTo ?? max(from, Date())
            hasEnd = filter.customTo != nil
        }
        .presentationDetents([.medium])
    }
}

/// A patch's standing calendar, for a reader who wants every night rather
/// than one. `webcal:` hands the subscription to Calendar; the RSS feed is
/// for everybody else's reader.
struct SubscribeMenu: View {
    let api: PatchworkAPI
    let slug: String
    @Environment(\.openURL) private var openURL
    var body: some View {
        Menu {
            if let webcal = api.subscriptionURL(slug: slug) {
                Button { openURL(webcal) } label: { Label("Subscribe in Calendar", systemImage: "calendar.badge.plus") }
            }
            ShareLink(item: api.feedURL(slug: slug)) { Label("RSS feed", systemImage: "dot.radiowaves.up.forward") }
        } label: {
            Label("Subscribe", systemImage: "square.and.arrow.down")
        }
        .accessibilityIdentifier("subscribeMenu")
    }
}

// MARK: - Detail

/// One event, and — for whoever may — the two acts over it: Edit, and
/// Delete (or Withdraw, for a suggestion still waiting). The right to either
/// is worked out here from the detail's `created_by` and the reader's
/// standing (see `EventEditing`), so the acts wait for the detail rather
/// than trust whatever a list row carried.
struct EventDetail: View {
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    let quilt: Quilt
    let initial: PatchworkEvent
    var close: (() -> Void)? = nil
    @State private var detail: PatchworkEvent?
    @State private var error: String?
    @State private var openingHost = false
    @State private var editing: EventEditPlan?
    @State private var choosingEdit = false
    @State private var confirmingDelete = false
    @State private var confirmingCancel = false
    @State private var confirmingDetach = false
    @State private var confirmingEnd = false
    @State private var seriesHosts: [SeriesLink] = []
    /// The date this page moved on to, when a change to a whole series took
    /// the one it was opened on off the calendar.
    @State private var replacement: String?
    @State private var reporting: ReportTarget?
    @State private var acting = false
    @State private var actFailure: String?
    /// The last act's own sentence, in place of the web's toast.
    @State private var status: String?
    private var event: PatchworkEvent { detail ?? initial }
    /// Only on the quilt the reader is signed in to, and only once the
    /// detail has said who made the event.
    private var answered: Bool { detail != nil && quilt.url == session.quilt.url }
    private var editDoor: EventEditing.Door { answered ? session.editDoor(for: event) : .none }
    private var mayDelete: Bool { answered && session.mayDelete(event) }
    private var editsSeries: Bool { answered && session.mayEditSeries(event) }
    private var inSeries: Bool { event.seriesId != nil }
    /// Whoever edits this one event directly may mark it cancelled, on a
    /// quilt that knows the mark. A suggester's edit goes back to review, and
    /// the server refuses the mark from there.
    private var mayCancel: Bool { event.$cancelledAt && event.status == "active" && editDoor.marks }
    private var mayDetach: Bool {
        answered && event.imported && EventEditing.managesFeeds(isInstanceAdmin: session.me?.role == "admin", standing: event.nodeSlug.flatMap(session.standing(for:)))
    }
    private var offersGoing: Bool { quilt.url == session.quilt.url && Going.offered(event, signedIn: session.me != nil) }
    /// Anybody signed in may report an event, as on the web.
    private var mayReport: Bool { answered && session.me != nil }
    /// The patch's ceiling on the tier, where the quilt has said it.
    private var followersAllowed: Bool {
        let host = (session.patches + session.wholeQuilt).first { $0.slug == event.nodeSlug }
        return host?.followerPermissions?.events != false
    }
    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }
    private var permalink: URL { api.webURL("events/\(event.id)") }
    private var coordinate: CLLocationCoordinate2D? {
        guard let latitude = event.latitude, let longitude = event.longitude else { return nil }
        guard latitude != 0 || longitude != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    // The page, its questions and its sheet, apart: one chain of all three
    // is more than the compiler will type-check at once.
    private var page: some View {
        List {
            // One Group so the rows take the card surface (see GroundedList).
            Group {
            if let status {
                Section {
                    Label(status, systemImage: "checkmark.circle")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("eventStatus")
                        .id(StatusLine.id)
                }
            }
            if event.awaitingReview {
                Section {
                    Label("Awaiting review", systemImage: "clock.badge.questionmark").font(Font.pw.headline)
                    Text("The \(event.communitySubmitted ? "quilt admins" : "patch admins") will look at this event before it appears on the calendar.")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                }
            }
            Section {
                if event.cancelled { CancelledPill() }
                Text(event.title).font(Font.pw.largeTitle).calledOff(event.cancelled).fixedSize(horizontal: false, vertical: true)
                hostRow
            }
            Section {
                Label(event.rangeLabel(), systemImage: "calendar")
                if let timezone = event.timezone {
                    Text(timezone.replacingOccurrences(of: "_", with: " ")).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                }
                if let rule = event.repeat {
                    Label(EventRepeat.sentence(rule, start: event.date, zone: event.zone), systemImage: "arrow.triangle.2.circlepath")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("eventRepeat")
                }
                if let note = event.recurrenceNote {
                    Label(note, systemImage: "arrow.triangle.2.circlepath").font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                }
                if let location = event.location, !location.isEmpty { Label(location, systemImage: "mappin.and.ellipse") }
                if let admission = event.admissionLabel {
                    Label(admission, systemImage: "ticket").accessibilityIdentifier("eventAdmission")
                }
            }
            going
            if let coordinate { placeSection(coordinate) }
            if let flyer = event.flyerURL { flyerSection(flyer) }
            if let description = event.description, !description.isEmpty {
                Section("About this event") { Text(description).textSelection(.enabled) }
            }
            acts
            if answered { CoHostsSection(event: event, series: seriesHosts) { Task { await load() } } }
            Section {
                // Nothing to add while a submission is still in the queue:
                // the endpoint 404s and there is no night to keep.
                if !event.awaitingReview { AddToCalendarMenu(event: event, permalink: permalink, api: api) }
                // The face named here, as every other line on this page
                // names its own, rather than left to the app's root.
                if let url = event.externalURL {
                    Link(destination: url) {
                        Label("Tickets & details on \(url.host()?.replacingOccurrences(of: "www.", with: "") ?? "the web")", systemImage: "arrow.up.right.square")
                            .font(Font.pw.body)
                    }.exitLink()
                }
                Link(destination: permalink) { Text("Open on quilt website").font(Font.pw.body) }.exitLink()
            }
            if let error {
                Section {
                    Text(error).foregroundStyle(Color.pwTextMuted)
                    Button("Reload event") { Task { await load() } }
                }
            }
            }.listRows()
        }
        .groundedList()
        .scrollsToStatus(status)
        .navigationTitle("Event").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { ShareLink(item: permalink) }
            if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
        }
    }
    private var asked: some View {
        page
        .confirmationDialog(EventEditing.deleteQuestion(pending: event.awaitingReview),
                            isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button(EventEditing.deleteLabel(pending: event.awaitingReview, ofSeries: inSeries), role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(EventEditing.deleteMessage(pending: event.awaitingReview))
        }
    }
    var body: some View {
        asked
        // The calendar app's own question about a repeating event.
        .confirmationDialog("This is a repeating event", isPresented: $choosingEdit, titleVisibility: .visible) {
            Button("Edit this date") { editing = .date }
            Button("Edit this date and later ones") { editSeries(.fromHere) }
            Button("Edit every date") { editSeries(.all) }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Mark this event cancelled?", isPresented: $confirmingCancel, titleVisibility: .visible) {
            Button("Mark cancelled", role: .destructive) { setCancelled(true) }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("It stays on the calendar and says it is cancelled. Nobody is notified.")
        }
        .confirmationDialog("Stop repeating?", isPresented: $confirmingEnd, titleVisibility: .visible) {
            Button("Remove the upcoming dates", role: .destructive) { endSeries() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every upcoming date comes off the calendar. Dates that already happened stay.")
        }
        .confirmationDialog("Detach this event from its calendar?", isPresented: $confirmingDetach, titleVisibility: .visible) {
            Button("Detach") { detach() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It becomes an ordinary event that you can edit here, and stops updating with the source calendar.")
        }
        .quiltSheet(item: $reporting) { ReportSheet(target: $0, api: api) }
        .quiltSheet(item: $editing) { plan in
            switch plan {
            case .date:
                EventFormSheet(editing: event, door: editDoor, followersAllowed: followersAllowed) { updated in
                    // Back in review says so on the form's own card, and then
                    // in the banner here; anything else is the web's toast.
                    status = updated.awaitingReview ? nil : "Event updated"
                    session.eventsChanged()
                    Task { await load() }
                }
            case .series(let series, let scope, let hosts):
                EventFormSheet(series: series, scope: scope, date: event, coHosts: hosts, followersAllowed: followersAllowed) { saved in
                    status = scope == .fromHere ? "This date and later ones updated" : "Every upcoming date updated"
                    session.eventsChanged()
                    Task { await load(or: saved.nextEventId) }
                }
            }
        }
        .task { await load() }
    }

    // MARK: The acts

    /// The house's act rows (as on a notice): ink, with a glyph, under what
    /// they act on. Delete is worded the web's way — Withdraw while the
    /// event is a suggestion still waiting — and confirmed before it goes.
    @ViewBuilder private var acts: some View {
        if editDoor != .none || mayDelete || mayDetach || editsSeries || mayReport {
            Section {
                if mayDetach {
                    Text("This event comes from one of this patch’s calendar feeds and updates with it. To change it, edit the source calendar, or detach it to make it an ordinary event.")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if editDoor != .none {
                    act(inSeries && !editsSeries ? "Edit this date" : "Edit", symbol: "pencil", id: "eventEdit") {
                        if editsSeries { choosingEdit = true } else { editing = .date }
                    }
                }
                if mayCancel {
                    if event.cancelled {
                        act("Undo cancelled", symbol: "arrow.uturn.backward", id: "eventUncancel") { setCancelled(false) }
                    } else {
                        act("Mark cancelled", symbol: "calendar.badge.exclamationmark", id: "eventCancel") { confirmingCancel = true }
                    }
                }
                if editsSeries {
                    act("Stop repeating", symbol: "stop.circle", id: "eventStopRepeating") { confirmingEnd = true }
                }
                if mayDetach {
                    act("Detach", symbol: "personalhotspot.slash", id: "eventDetach") { confirmingDetach = true }
                }
                if mayDelete {
                    act(EventEditing.deleteLabel(pending: event.awaitingReview, ofSeries: inSeries), symbol: "trash", id: "eventDelete") {
                        confirmingDelete = true
                    }
                }
                if mayReport {
                    act("Report", symbol: "flag", id: "eventReport") {
                        reporting = ReportTarget(kind: .event, id: event.id, subject: event.title)
                    }
                }
                if let actFailure {
                    Label { Text(actFailure).font(Font.pw.footnote) } icon: {
                        Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
                    }
                    .foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("eventActFailure")
                }
            }
            .disabled(acting)
        }
    }

    private func act(_ title: String, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Font.pw.subheadlineMedium).inkAction(symbol)
                .frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    /// One act over the event, then the page read again with its line.
    private func run(_ fallback: String, done: String?, _ work: @escaping () async throws -> Void) {
        guard !acting else { return }
        acting = true
        actFailure = nil
        Task {
            defer { acting = false }
            do {
                try await work()
                status = done
                session.eventsChanged()
                await load()
                if let done { AccessibilityNotification.Announcement(done).post() }
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                actFailure = ProposalDetailView.sentence(error, fallback: fallback)
            }
        }
    }
    private func setCancelled(_ cancelled: Bool) {
        run("Something went wrong. Please try again.", done: cancelled ? "Marked cancelled" : "No longer cancelled") {
            try await api.setCancelled(cancelled, event: event.id)
        }
    }
    private func detach() {
        run("Failed to detach event", done: "Detached. This is an ordinary event now.") { try await api.detachEvent(id: event.id) }
    }
    /// Read again rather than flipped here: a host who marks themselves
    /// moves their own count, and the server is the one that says how.
    private func toggleGoing() {
        let next = event.viewerGoing != true
        run("Could not save that", done: nil) { try await api.setGoing(next, event: event.id) }
    }
    /// The rule and its co-hosts are read before the form opens, because it
    /// is filled from them. A quilt that cannot list the co-hosts is not
    /// offered the field, and the save then asks for nothing it was not shown.
    private func editSeries(_ scope: SeriesScope) {
        guard !acting, let id = event.seriesId else { return }
        acting = true
        actFailure = nil
        Task {
            defer { acting = false }
            do {
                let series = try await api.eventSeries(id: id)
                let hosts = (try? await api.seriesCoHosts(id)).map(CoHostRow.rows)
                editing = .series(series, scope, hosts)
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                actFailure = ProposalDetailView.sentence(error, fallback: "Failed to load event")
            }
        }
    }
    private func endSeries() {
        guard !acting, let id = event.seriesId else { return }
        acting = true
        actFailure = nil
        Task {
            defer { acting = false }
            do {
                let ended = try await api.endEventSeries(id: id)
                session.eventsChanged()
                AccessibilityNotification.Announcement(ended.line).post()
                dismiss()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                actFailure = ProposalDetailView.sentence(error, fallback: "Failed to end the repeating event")
            }
        }
    }

    /// The reader's own mark, and the hosts' count. Nobody is ever sent a
    /// name, so there is nothing here that could draw a list.
    @ViewBuilder private var going: some View {
        let marked = event.viewerGoing == true
        if offersGoing || event.goingCount != nil {
            Section {
                if offersGoing {
                    VStack(alignment: .leading, spacing: 6) {
                        Button(action: toggleGoing) {
                            HStack(spacing: 6) {
                                if marked { Image(systemName: "checkmark").font(Font.pw.subheadlineSemibold) }
                                Text(Going.label(marked)).font(Font.pw.headline)
                            }
                            .foregroundStyle(marked ? Color.pwOnAccent : Color.pwText)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(marked ? Color.pwAccent : Color.clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(marked ? Color.clear : Color.pwBorder, lineWidth: 1.5))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(acting)
                        .accessibilityAddTraits(marked ? .isSelected : [])
                        .accessibilityIdentifier("eventGoing")
                        Text(Going.note(marked)).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                }
                if let count = event.goingCount {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Going.count(count)).font(Font.pw.subheadlineMedium).foregroundStyle(Color.pwText)
                        Text(Going.countNote).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("eventGoingCount")
                }
            }
        }
    }

    /// `DELETE events/{id}`, then away from a page about nothing. Every list
    /// that drew the event is told, and VoiceOver hears the web's toast.
    private func delete() {
        guard !acting else { return }
        acting = true
        actFailure = nil
        let line = EventEditing.deletedLine(pending: event.awaitingReview)
        Task {
            defer { acting = false }
            do {
                try await api.deleteEvent(id: event.id)
                session.eventsChanged()
                AccessibilityNotification.Announcement(line).post()
                dismiss()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                actFailure = ProposalDetailView.sentence(error, fallback: "Failed to delete event")
            }
        }
    }

    /// "Hosted by X" is a door, not a caption: it opens the patch's own
    /// docked profile over whatever surface this event was reached from.
    @ViewBuilder private var hostRow: some View {
        if let name = event.nodeName {
            VStack(alignment: .leading, spacing: 6) {
                // Several hosts are equals in one sentence, each name its own
                // door (web ADR 2026-10-19); one is a row that opens it.
                if !event.confirmedLinks.isEmpty || !(event.mentions ?? []).isEmpty {
                    HostedByLine(event: event) { slug in Task { await open(slug: slug) } }
                } else {
                Button { Task { await openHost() } } label: {
                    HStack(spacing: 4) {
                        Text("Hosted by \(name)").font(Font.pw.headline)
                        if openingHost { ProgressView().controlSize(.mini) }
                        else { Image(systemName: "chevron.right").font(Font.pw.footnoteSemibold).foregroundStyle(Color(.tertiaryLabel)) }
                    }
                }
                .disabled(event.nodeSlug == nil || openingHost)
                .accessibilityIdentifier("eventHost")
                .accessibilityHint("Opens this patch’s profile")
                }
                HStack(spacing: 6) {
                    if event.communitySubmitted { EventBadge(text: "Community-submitted") }
                    EventTierChip(event: event)
                    if AIUse.generated(event.aiUse) { MadeWithAITag() }
                    if AIUse.generated(event.imageAi) { MadeWithAITag(image: true) }
                }
            }
        }
    }

    /// The flyer, held wherever the patch keeps it; nothing here proxies the
    /// bytes. `alt` is required where the flyer is set, so a host that stops
    /// serving the file leaves something to read rather than a blank card.
    @ViewBuilder private func flyerSection(_ flyer: URL) -> some View {
        Section {
            AsyncImage(url: flyer) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().aspectRatio(contentMode: .fit)
                        .accessibilityLabel(event.imageAlt ?? "Event flyer")
                case .empty:
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
                default:
                    Label(event.imageAlt ?? "A flyer for this event, which its host is no longer serving.",
                          systemImage: "photo")
                        .font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                        .padding(.vertical, 10)
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        }
    }

    /// Where it is, on a map that does not move: a still picture of the
    /// place, and the two things a person actually wants from it handed to
    /// Maps, which knows how to get them there.
    private func placeSection(_ coordinate: CLLocationCoordinate2D) -> some View {
        Section("Where") {
            Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 500, longitudinalMeters: 500)), interactionModes: []) {
                Marker(event.title, coordinate: coordinate)
            }
            .frame(height: 150)
            .listRowInsets(EdgeInsets())
            .accessibilityLabel("Map of \(event.location ?? event.title)")
            // Worded acts in ink, as every other on this page: the tint's
            // rust as words sat at the edge of AA on the card.
            Button { mapItem(coordinate).openInMaps() } label: {
                Text("Open in Maps").font(Font.pw.body).inkAction("map")
            }
            .buttonStyle(.plain)
            Button {
                mapItem(coordinate).openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
            } label: {
                Text("Directions").font(Font.pw.body).inkAction("arrow.triangle.turn.up.right.diamond")
            }
            .buttonStyle(.plain)
        }
    }
    private func mapItem(_ coordinate: CLLocationCoordinate2D) -> MKMapItem {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        item.name = event.location?.isEmpty == false ? event.location : event.title
        return item
    }

    private func openHost() async {
        guard let slug = event.nodeSlug else { return }
        await open(slug: slug)
    }
    /// The patch the quilt already knows opens straight away; one it does
    /// not — a private patch, or a quilt whose tree this surface never
    /// loaded — is fetched by slug first, and then it is the same door.
    private func open(slug: String) async {
        if let known = session.patches.first(where: { $0.slug == slug }) {
            session.open(known)
            return
        }
        openingHost = true
        defer { openingHost = false }
        if let response: PatchResponse = try? await api.get("nodes/\(slug)") {
            session.open(response.node)
        } else {
            error = "That patch could not be opened from here."
        }
    }

    /// `next` is the date to move on to when this one is gone, which a change
    /// to a series' days can do.
    private func load(or next: String? = nil) async {
        error = nil
        do {
            let read: PatchworkEvent
            do { read = try await api.get("events/\(replacement ?? initial.id)") }
            catch {
                guard let next, (error as? APIError)?.httpStatus == 404 else { throw error }
                read = try await api.get("events/\(next)")
                replacement = next
            }
            detail = read
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        await loadSeriesHosts()
    }
    /// Asked only by somebody who speaks for some patch: the server sends a
    /// link to the two patches it concerns and to nobody else.
    private func loadSeriesHosts() async {
        guard answered, let id = event.seriesId, !session.spokenFor.isEmpty else { seriesHosts = []; return }
        seriesHosts = (try? await api.seriesCoHosts(id)) ?? []
    }
}

/// What the edit sheet opens on: this date, or the series it follows with
/// its co-hosts (nil where the quilt cannot list them).
enum EventEditPlan: Identifiable {
    case date
    case series(EventSeries, SeriesScope, [CoHostRow]?)
    var id: String {
        switch self {
        case .date: return "date"
        case .series(let series, let scope, _): return "\(series.id)-\(scope)"
        }
    }
}
