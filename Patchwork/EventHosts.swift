// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// Co-hosts (web ADRs 032, 2026-10-19 and 2026-12-22; `EventLinks.svelte`,
// `CoHostPicker.svelte` and `SeriesCoHosts.svelte`).
//
// The page names the patch that holds an event and every confirmed co-host
// as equals on one "Hosted by" line. Behind it is a two-consent handshake:
// one side asks, the other confirms. Two things stay on the website, and
// PARITY.md says so: choosing one of your own events for a link to replace,
// and naming a patch on another quilt.

/// Which side of a link the reader speaks for, worked out the way the
/// server's `userSpeaksForNode` does, so no control is drawn that it would
/// refuse. Standing attaches to the patch: the quilt's admin everywhere, a
/// patch's admins on their own, and a trusted contributor on a patch only
/// while nobody runs it.
enum EventHosts {
    static func speaks(isInstanceAdmin: Bool, standing: Standing?, unclaimed: Bool, trusted: Bool) -> Bool {
        if isInstanceAdmin || standing == .active(.admin) { return true }
        return unclaimed && trusted
    }

    /// The side that did not ask is the one that confirms.
    static func mayConfirm(_ link: EventLink, ownerSide: Bool, linkedSide: Bool) -> Bool {
        guard link.status == "pending" else { return false }
        return link.initiatedBy == "owner" ? linkedSide : ownerSide
    }

    /// A pending link, said from where the reader stands: the side being
    /// asked reads who asked, and the side that asked reads who it waits for.
    static func pendingLine(_ link: EventLink, owner: String, mayConfirm: Bool) -> String {
        if link.initiatedBy == "owner" {
            return mayConfirm ? "\(owner) asked \(link.name) to co-host this event"
                              : "Waiting for \(link.name) to confirm as a co-host"
        }
        return mayConfirm ? "\(link.name) asked to co-host this event"
                          : "Waiting for \(owner) to confirm \(link.name) as a co-host"
    }

    /// What stands before the name at `index` of `count` on the "Hosted by"
    /// line. The serial comma, because a band called "Nick Cove and The
    /// Wandering" in a list without it reads as two bands.
    static func separator(_ index: Int, of count: Int) -> String {
        if index == 0 { return "" }
        if index == count - 1 { return count == 2 ? " and " : ", and " }
        return ", "
    }
    static func sentence(_ names: [String]) -> String {
        "Hosted by " + names.enumerated().map { separator($0.offset, of: names.count) + $0.element }.joined()
    }

    /// What a save asks for, from the co-hosts an event had and the ones the
    /// form holds: dropped ones removed, new ones asked, and a changed pen
    /// written. Each is its own request, so one refusal does not cost the rest.
    enum Request: Equatable {
        case remove(nodeId: String, name: String)
        case ask(slug: String, name: String, canEdit: Bool)
        case pen(nodeId: String, name: String, canEdit: Bool)
        var name: String {
            switch self { case .remove(_, let name), .ask(_, let name, _), .pen(_, let name, _): return name }
        }
    }
    static func requests(from before: [CoHostRow], to after: [CoHostRow]) -> [Request] {
        let kept = Set(after.map(\.slug))
        let was = Dictionary(before.map { ($0.slug, $0) }, uniquingKeysWith: { first, _ in first })
        var list: [Request] = before.filter { !kept.contains($0.slug) }.map { .remove(nodeId: $0.nodeId, name: $0.name) }
        for row in after {
            if let old = was[row.slug] {
                if old.canEdit != row.canEdit { list.append(.pen(nodeId: old.nodeId, name: row.name, canEdit: row.canEdit)) }
            } else {
                list.append(.ask(slug: row.slug, name: row.name, canEdit: row.canEdit))
            }
        }
        return list
    }
    /// The one line for what did not go through.
    static func failureLine(_ failed: [String]) -> String {
        "Saved, but not every co-host change went through. \(failed.joined(separator: ". "))"
    }
}

/// One co-host on the form: a plan until the form is saved.
struct CoHostRow: Identifiable, Equatable {
    var nodeId: String
    var slug: String
    var name: String
    var canEdit = false
    /// `pending`, `confirmed`, or nil for one not asked yet.
    var status: String?
    var initiatedBy: String?
    var id: String { slug }
    var note: String? {
        guard status == "pending" else { return nil }
        return initiatedBy == "linked" ? "Asked to co-host. Confirm on the event page." : "Waiting for them to confirm"
    }
    static func rows(_ links: [EventLink]?) -> [CoHostRow] {
        (links ?? []).compactMap { link in
            guard let nodeId = link.nodeId, let slug = link.nodeSlug else { return nil }
            return CoHostRow(nodeId: nodeId, slug: slug, name: link.name, canEdit: link.canEdit == true,
                             status: link.status, initiatedBy: link.initiatedBy)
        }
    }
    static func rows(_ links: [SeriesLink]) -> [CoHostRow] {
        // The owner's side of a series is the only one that edits it here.
        links.filter { $0.viewerSide != "linked" }.map {
            CoHostRow(nodeId: $0.nodeId, slug: $0.nodeSlug, name: $0.name, canEdit: $0.canEdit == true,
                      status: $0.status, initiatedBy: "owner")
        }
    }
}

/// A co-host of every date of a repeating event, as its two sides read it.
struct SeriesLink: Decodable, Identifiable, Hashable {
    let id: String
    let nodeId: String
    let nodeName: String?
    let nodeSlug: String
    let status: String?
    let canEdit: Bool?
    /// `owner`, `linked`, or `both`.
    let viewerSide: String?
    var name: String { nodeName ?? nodeSlug }
}
struct SeriesLinkPage: Decodable { let links: [SeriesLink]? }

/// Where a set of links lives: the two take the same requests.
enum LinkHome: Equatable {
    case event(String), series(String)
    var path: String {
        switch self {
        case .event(let id): return "events/\(id)/links"
        case .series(let id): return "event-series/\(id)/links"
        }
    }
}

private struct LinkAsk: Encodable { let target: String; var canEdit: Bool? = nil }

extension PatchworkAPI {
    func askCoHost(_ home: LinkHome, slug: String, canEdit: Bool? = nil) async throws {
        try await sendVoid("POST", home.path, body: LinkAsk(target: slug, canEdit: canEdit))
    }
    func confirmCoHost(_ home: LinkHome, node id: String) async throws { try await postVoid("\(home.path)/\(id)/confirm") }
    func removeCoHost(_ home: LinkHome, node id: String) async throws { try await deleteVoid("\(home.path)/\(id)") }
    func setCoHostEdits(_ home: LinkHome, node id: String, _ canEdit: Bool) async throws {
        try await sendVoid("PATCH", "\(home.path)/\(id)", body: ["can_edit": canEdit])
    }
    func seriesCoHosts(_ id: String) async throws -> [SeriesLink] {
        let page: SeriesLinkPage = try await get("event-series/\(id)/links")
        return page.links ?? []
    }

    /// Runs a save's requests in turn; the answer is what failed, in words.
    func applyCoHosts(_ home: LinkHome, _ requests: [EventHosts.Request]) async -> [String] {
        var failed: [String] = []
        for request in requests {
            do {
                switch request {
                case .remove(let id, _): try await removeCoHost(home, node: id)
                case .ask(let slug, _, let canEdit): try await askCoHost(home, slug: slug, canEdit: canEdit)
                case .pen(let id, _, let canEdit): try await setCoHostEdits(home, node: id, canEdit)
                }
            } catch {
                // Co-hosts of a whole series are newer than repeating events.
                let missing: Bool = { if case .series = home { return [404, 405].contains((error as? APIError)?.httpStatus) }; return false }()
                failed.append("\(request.name): " + (missing
                    ? "This quilt can’t add co-hosts to every date yet"
                    : ProposalDetailView.sentence(error, fallback: "Try again")))
            }
        }
        return failed
    }
}

extension QuiltSession {
    /// Whether the reader speaks for a patch in a link. `trusted` is the
    /// event's own answer for its own patch, where there is one.
    func speaks(for slug: String?, unclaimed: Bool, trusted: Bool = false) -> Bool {
        guard let me, let slug else { return false }
        return EventHosts.speaks(
            isInstanceAdmin: me.role == "admin", standing: standing(for: slug), unclaimed: unclaimed,
            trusted: trusted || me.trustedContributor == true || me.trustedPatches?.contains { $0.slug == slug } == true)
    }
    /// The patches the reader could offer as a co-host of somebody else's
    /// event: the ones they speak for.
    var spokenFor: [Patch] { wholeQuilt.filter { speaks(for: $0.slug, unclaimed: $0.communityListing) } }
}

// MARK: - The event page

/// "Hosted by A, B, and C", each name a door to its patch.
struct HostedByLine: View {
    let event: PatchworkEvent
    let open: (String) -> Void
    var body: some View {
        // One flowing sentence, so the names wrap as words do. Each is a
        // link with a private address that this view alone answers.
        Text(sentence)
            .font(Font.pw.headline)
            .tint(Color.pwText)
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                if url.scheme == Self.scheme, let slug = url.host(percentEncoded: false) { open(slug); return .handled }
                return .systemAction
            })
            .accessibilityHint("Opens a patch’s profile")
            .accessibilityIdentifier("eventHost")
    }
    static let scheme = "patchwork-host"
    private struct Host { let name: String; let url: URL?; var aside: String? }
    private var hosts: [Host] {
        var list: [Host] = []
        if let name = event.nodeName { list.append(Host(name: name, url: door(event.nodeSlug))) }
        list += event.confirmedLinks.map { Host(name: $0.name, url: door($0.nodeSlug)) }
        list += (event.mentions ?? []).map { Host(name: $0.title, url: $0.url, aside: $0.host) }
        return list
    }
    private func door(_ slug: String?) -> URL? { slug.flatMap { URL(string: "\(Self.scheme)://\($0)") } }
    private var sentence: AttributedString {
        var line = AttributedString("Hosted by ")
        line.foregroundColor = Color.pwTextMuted
        for (index, host) in hosts.enumerated() {
            var gap = AttributedString(EventHosts.separator(index, of: hosts.count))
            gap.foregroundColor = Color.pwTextMuted
            line += gap
            var name = AttributedString(host.name)
            name.foregroundColor = Color.pwText
            if let url = host.url { name.link = url; name.underlineStyle = Text.LineStyle.single }
            line += name
            if let aside = host.aside {
                var place = AttributedString(" (\(aside))")
                place.foregroundColor = Color.pwTextMuted
                line += place
            }
        }
        return line
    }
}

/// The handshake, for whoever has a side in it: what is waiting, who may end
/// it, and the way to ask another patch. Draws nothing for anybody else.
struct CoHostsSection: View {
    @EnvironmentObject private var session: QuiltSession
    let event: PatchworkEvent
    /// The co-hosts of every date, read by the page: only a link's two sides
    /// are sent any.
    let series: [SeriesLink]
    let changed: () -> Void
    @State private var busy = false
    @State private var failure: String?
    @State private var asking = false

    private var ownerSide: Bool {
        session.speaks(for: event.nodeSlug, unclaimed: event.communitySubmitted, trusted: event.viewerTrusted == true)
    }
    private func linkedSide(_ link: EventLink) -> Bool { session.speaks(for: link.nodeSlug, unclaimed: link.nodeStatus == "unclaimed") }
    /// Every link the reader may do something about.
    private var mine: [EventLink] { (event.links ?? []).filter { ownerSide || linkedSide($0) } }
    /// Co-hosting is for public events: a link never widens who may read one.
    private var mayAsk: Bool {
        event.status == "active" && (event.visibility ?? "public") == "public" && !offered.isEmpty
    }
    private var offered: [Patch] {
        let pool = ownerSide ? session.wholeQuilt : session.spokenFor
        let taken = Set((event.links ?? []).compactMap(\.nodeSlug) + [event.nodeSlug ?? ""])
        return pool.filter { !taken.contains($0.slug) }
    }
    private var seriesHome: LinkHome? { event.seriesId.map(LinkHome.series) }

    var body: some View {
        Group {
            if !mine.isEmpty || !series.isEmpty || mayAsk {
                Section {
                    ForEach(mine) { row($0) }
                    ForEach(series) { row($0) }
                    if mayAsk {
                        Button { asking = true } label: {
                            Text("Add a co-host").font(Font.pw.subheadlineMedium).inkAction("link").tapTarget()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("addCoHost")
                    }
                    if let failure {
                        Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText)
                            .accessibilityIdentifier("coHostFailure")
                    }
                } header: { Text("Co-hosts") }
                .disabled(busy)
            }
        }
        .quiltSheet(isPresented: $asking) {
            PatchPickerSheet(title: "Add a co-host", patches: offered) { patch in
                act("Failed to request link") { try await session.api.askCoHost(.event(event.id), slug: patch.slug) }
            }
        }
    }

    private func row(_ link: EventLink) -> some View {
        let confirms = EventHosts.mayConfirm(link, ownerSide: ownerSide, linkedSide: linkedSide(link))
        let words = link.status == "pending"
            ? EventHosts.pendingLine(link, owner: event.nodeName ?? "This patch", mayConfirm: confirms)
            : (event.seriesId == nil ? "\(link.name) is a co-host" : "\(link.name) co-hosts this date")
        return acts(words, confirm: confirms ? {
            act("Failed to confirm link") { try await session.api.confirmCoHost(.event(event.id), node: link.nodeId ?? "") }
        } : nil, remove: "Remove") {
            act("Failed to remove link") { try await session.api.removeCoHost(.event(event.id), node: link.nodeId ?? "") }
        }
    }
    private func row(_ link: SeriesLink) -> some View {
        let pending = link.status == "pending", owner = event.nodeName ?? "This patch"
        let words = !pending ? "\(link.name) co-hosts every date"
            : link.viewerSide == "owner" ? "Waiting for \(link.name) to confirm for every date"
            : "\(owner) asked \(link.name) to co-host every date"
        return acts(words, confirm: pending && link.viewerSide != "owner" ? {
            guard let seriesHome else { return }
            act("Failed to confirm link") { try await session.api.confirmCoHost(seriesHome, node: link.nodeId) }
        } : nil, remove: pending ? "Remove" : "Remove from every date") {
            guard let seriesHome else { return }
            act("Failed to remove link") { try await session.api.removeCoHost(seriesHome, node: link.nodeId) }
        }
    }
    private func acts(_ words: String, confirm: (() -> Void)?, remove: String, removing: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(words).font(Font.pw.subheadline).foregroundStyle(Color.pwText).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 20) {
                if let confirm {
                    Button(action: confirm) { Text("Confirm").font(Font.pw.subheadlineSemibold).tapTarget() }
                        .accessibilityIdentifier("confirmCoHost")
                }
                Button(action: removing) { Text(remove).font(Font.pw.subheadlineMedium).tapTarget() }
                    .foregroundStyle(Color.pwText)
                    .accessibilityIdentifier("removeCoHost")
            }
            // Two buttons in one row are pressed apart only when borderless.
            .buttonStyle(.borderless)
        }
    }

    private func act(_ fallback: String, _ work: @escaping () async throws -> Void) {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await work()
                session.eventsChanged()
                changed()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: fallback)
            }
        }
    }
}

// MARK: - Choosing a patch

/// A searchable list of the quilt's patches, for picking one.
struct PatchPickerSheet: View {
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    let title: String
    let patches: [Patch]
    let choose: (Patch) -> Void
    @State private var query = ""
    private var shown: [Patch] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = term.isEmpty ? patches : patches.filter { $0.name.localizedStandardContains(term) || $0.slug.localizedStandardContains(term) }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    var body: some View {
        NavigationStack {
            List {
                Group {
                    ForEach(shown) { patch in
                        Button { choose(patch); dismiss() } label: {
                            HStack(spacing: 10) {
                                MotifDisc(patch: patch, tagMotifs: session.tagMotifs, side: 24, colorMode: session.colorMode)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(patch.name).font(Font.pw.body).foregroundStyle(Color.pwText)
                                    if patch.communityListing { Text("Unclaimed").font(Font.pw.caption).foregroundStyle(Color.pwTextMuted) }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pickPatch")
                    }
                }
                .listRows()
            }
            .groundedList()
            .overlay { if shown.isEmpty { ContentUnavailableView.search(text: query) } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a patch")
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

// MARK: - The form's field

/// The co-hosts an event will be saved with. Choosing writes nothing.
struct CoHostsField: View {
    @EnvironmentObject private var session: QuiltSession
    @Binding var rows: [CoHostRow]
    let hostSlug: String?
    let everyDate: Bool
    @State private var picking = false
    private var offered: [Patch] {
        let taken = Set(rows.map(\.slug) + [hostSlug ?? ""])
        return session.wholeQuilt.filter { !taken.contains($0.slug) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach($rows) { $row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.name).font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                        Spacer(minLength: 8)
                        Button { rows.removeAll { $0.slug == row.slug } } label: {
                            Image(systemName: "xmark").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(row.name)")
                    }
                    if let note = row.note { Text(note).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted) }
                    Toggle(isOn: $row.canEdit) { Text("Can edit").font(Font.pw.subheadline).foregroundStyle(Color.pwText) }
                        .tint(Color.pwAccent)
                        .accessibilityLabel("\(row.name) can edit")
                }
                .fieldStyle()
            }
            Button { picking = true } label: {
                Text("Add a patch").font(Font.pw.subheadlineMedium).inkAction("plus.circle").tapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("formAddCoHost")
        }
        .quiltSheet(isPresented: $picking) {
            PatchPickerSheet(title: "Add a co-host", patches: offered) { patch in
                rows.append(CoHostRow(nodeId: patch.id, slug: patch.slug, name: patch.name))
            }
        }
    }
    static func hint(everyDate: Bool) -> String {
        everyDate
            ? "Co-hosts appear on every date once confirmed."
            : "A patch you don’t run confirms before the event shows on its calendar. Can edit lets that patch’s admins change everything here except who can see it."
    }
}
