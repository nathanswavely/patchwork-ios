// SPDX-License-Identifier: MPL-2.0
import SwiftUI

/// The docked profile: the patch's own profile, over the surface that opened
/// it. At rest the sheet shows the head and a cut of the first glimpse;
/// pulled up it shows everything, and the pull is what fetches the rooms.
///
/// The glimpses are the web's, in the web's order — About, Events, Members,
/// Governance (ADR 042) — and each heading is itself the door into that room.
/// The noticeboard follows them for a reader who is in the room (ADR 081):
/// the web keeps it as a workspace tab only members are shown, and here the
/// profile is the workspace, so its door is a glimpse nobody else sees.
/// There is no door named for a container: no "Manage", no "Governance" pill
/// over a section that is already called Governance. About is the one heading
/// that names identity rather than a room, so it stays inert.
struct PatchSheet: View {
    @EnvironmentObject private var session: QuiltSession
    let initial: Patch
    @State private var envelope: PatchResponse?
    @State private var events: [PatchworkEvent]?
    @State private var roster: MemberRoster?
    @State private var documents: [GovernanceDocument]?
    @State private var documentsPublishedOnly = false
    @State private var proposals: [Proposal]?
    @State private var recordWithheld = false
    /// The newest few notices, read only for a member or an admin.
    @State private var noticeGlimpse: [Notice]?
    /// What "Lend a hand" has for this reader, where it has anything.
    @State private var help: HelpGlimpse?
    @State private var glimpsesAsked = false
    @State private var roomsAnswered = false
    @State private var error: String?
    @State private var rest: CGFloat = 320
    @State private var detent = PresentationDetent.height(320)
    @State private var headBottom: CGFloat = 0
    @State private var sheetTop: CGFloat = 0
    /// What the last act on the cover came back with, printed under the
    /// cover where a sentence can be read rather than over the cloth.
    @State private var feedback: RelationshipFeedback?
    /// The events glimpse's door: the form, the sign-in sheet in its place,
    /// and a post waiting for the form to leave before it is opened.
    @State private var composing = false
    @State private var signingIn = false
    @State private var posted: PatchworkEvent?
    @State private var opened: PatchworkEvent?
    /// The reader holds an open claim on this listing (`claims/mine`).
    @State private var claimInProgress = false
    /// The admin's edit of this patch, from the cover's ⋯.
    @State private var editing = false
    @State private var reporting: ReportTarget?
    /// How much of the first glimpse shows under the head at rest: enough for
    /// its rule, its title and a line of it, cut off. The cut is the invitation.
    private let peek: CGFloat = 96
    private var patch: Patch { envelope?.patch ?? initial }
    private var api: PatchworkAPI { session.api }
    /// The envelope's word, with the tree row's as the first frame's answer.
    private var isUnclaimed: Bool { envelope?.isUnclaimed ?? patch.communityListing }
    /// Whether this patch's lining is its own writing (web ADR 037).
    private var liningDiverged: Bool { envelope?.liningStatus == "diverged" }
    private var moved: MovedElsewhere? { MovedElsewhere(patch.movedTo) }
    private var atprotoHandle: String? { AtprotoHandle.from(patch.did) }
    private var patchLinks: [PatchLink] { patch.links ?? [] }
    private var hasAbout: Bool {
        !(patch.website ?? "").isEmpty || !patchLinks.isEmpty || patch.places.contains { !($0.address ?? "").isEmpty || !($0.label ?? "").isEmpty } || atprotoHandle != nil
    }
    /// A withheld roster collapses the glimpse rather than showing an empty
    /// one (web ADR 095): the door it would be is the members screen, and
    /// that screen is the place that says why.
    /// A room this quilt would not answer about is left out rather than
    /// reported empty: "no members" is a claim, and a failed request is not
    /// entitled to make it.
    private var showsMembers: Bool {
        !isUnclaimed && roster?.withheld != true && !(roomsAnswered && roster == nil)
    }
    /// An unclaimed patch carries no governance at all (web ADR 039):
    /// absence, not an empty room.
    private var showsGovernance: Bool {
        !isUnclaimed && !(roomsAnswered && documents == nil && proposals == nil)
    }
    /// The noticeboard is its members' and admins' (web ADR 081). Everybody
    /// else is shown no door rather than a locked one: the server will not
    /// even say whether there is a board, so neither does the profile.
    private var showsNoticeboard: Bool {
        !isUnclaimed && session.me != nil && Noticeboard.inRoom(session.standing(for: patch.slug) ?? envelope?.standing)
    }
    private var standing: Standing? { session.standing(for: patch.slug) ?? envelope?.standing }
    /// "Lend a hand" for whoever is not in the patch yet: a yes there makes
    /// them a member. Its people have the glimpse instead.
    private var lendAHandDoor: Bool {
        envelope?.takesVolunteers == true && !isUnclaimed && envelope?.banned != true && (patch.movedTo ?? "").isEmpty && !Noticeboard.inRoom(standing)
    }
    /// "Ask for a hand" is for the patch's own people, who may ask.
    private var askForAHandDoor: Bool {
        envelope?.takesRequests == true && !isUnclaimed && envelope?.banned != true && session.me != nil && Noticeboard.inRoom(standing)
    }
    private func close() { session.docked = nil }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head.background(GeometryReader { proxy in Color.clear.preference(key: HeadBottomKey.self, value: proxy.frame(in: .global).maxY) })
                    glimpses
                }
            }
            .background(Color.pwGround)
            .accessibilityIdentifier("patchProfile")
            // No bar: the cover runs to the top of the sheet and says what
            // this is, and the two acts a bar would hold ride the cover
            // instead. The rooms pushed from here keep their own bars.
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $opened) { EventDetail(quilt: session.quilt, initial: $0, close: close) }
        }
        .quiltSheet(isPresented: $composing, onDismiss: { if let posted { opened = posted; self.posted = nil } }) {
            if case .form(let right) = eventDoor {
                EventFormSheet(patch: patch, right: right, unclaimed: isUnclaimed, trusted: envelope?.viewerTrusted == true, zone: session.eventZone(for: patch),
                               followersAllowed: patch.followerPermissions?.events != false) { event in
                    posted = event
                    // The glimpse and the head's count are the quilt's again.
                    Task { await load(); await loadGlimpses() }
                }
            }
        }
        .signInGate($signingIn)
        .quiltSheet(item: $reporting) { ReportSheet(target: $0, api: api) }
        .quiltSheet(isPresented: $editing) {
            EditPatchSheet(slug: patch.slug) {
                feedback = RelationshipFeedback(text: PatchEditing.saved, refused: false)
                Task { await load() }
            }
        }
        .background(GeometryReader { proxy in Color.clear.preference(key: SheetTopKey.self, value: proxy.frame(in: .global).minY) })
        .onPreferenceChange(HeadBottomKey.self) { headBottom = $0; measure() }
        .onPreferenceChange(SheetTopKey.self) { sheetTop = $0; measure() }
        .presentationDetents([.height(rest), .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onChange(of: detent) { _, now in if now == .large && !glimpsesAsked { Task { await loadGlimpses() } } }
        // Joining opens the room while the profile is up; leaving shuts it.
        .onChange(of: showsNoticeboard) { _, shown in
            if !shown { noticeGlimpse = nil; help = nil } else if glimpsesAsked { Task { await loadNoticeGlimpse(); await loadHelp() } }
        }
        .task { await load() }
        // Arriving from a sheet that made or set up this patch: what that
        // sheet would have said is said here, where the reader has landed.
        .onAppear {
            if let arrival = session.arrival, arrival.slug == initial.slug {
                feedback = RelationshipFeedback(text: arrival.text, refused: false)
                session.arrival = nil
            }
        }
        // An event edited or deleted from its page: the glimpse reads its
        // three again, if it had read them at all.
        // A block or an unblock folds a notice in the glimpse away, or back.
        .onChange(of: session.blockEpoch) { _, _ in
            if glimpsesAsked { Task { await loadNoticeGlimpse() } }
        }
        .onChange(of: session.eventRevision) { _, _ in
            guard glimpsesAsked else { return }
            Task { events = (try? await api.events(slug: patch.slug, limit: 3, from: Date()))?.items ?? [] }
        }
    }
    /// The rest height is measured from the sheet's top edge to the foot of the
    /// head, not from the head's own height, so the bar above it is counted.
    private func measure() {
        guard detent != .large, headBottom > sheetTop else { return }
        let height = min((headBottom - sheetTop + peek).rounded(), UIScreen.main.bounds.height * 0.8)
        guard abs(height - rest) > 1 else { return }
        rest = height
        detent = .height(height)
    }
    /// The head is the web's profile head, laid out as the sheet's own face
    /// the way a place card is in Maps: the patch's design as a cover band,
    /// edge to edge, with a scrim rising from its foot; the name and counts
    /// in white on the scrim; the acts riding the cover in Liquid Glass —
    /// the overflow at the top corner, Follow and Join at the foot opposite
    /// the name; and under the band, on the surface, everything that is
    /// read rather than pressed. The sheet's rounded top is its only corner
    /// and a hairline marks where the glimpses begin.
    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            coverBand
            VStack(alignment: .leading, spacing: 8) {
                if let feedback {
                    Label {
                        Text(feedback.text).font(Font.pw.footnote).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: feedback.refused ? "exclamationmark.circle" : "checkmark.circle").font(Font.pw.footnote)
                    }
                    .foregroundStyle(feedback.refused ? Color.pwText : Color.pwTextMuted)
                    .accessibilityIdentifier("relationshipNote")
                }
                if let tags = patch.tags, !tags.isEmpty { Text(tags.joined(separator: " · ")).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted) }
                notices
                if let description = patch.description, !description.isEmpty {
                    Text(description).foregroundStyle(Color.pwText).textSelection(.enabled)
                    if AIUse.generated(patch.aiUse) { MadeWithAITag() }
                }
            // The glimpses under the head keep a 20pt margin; the head's
            // text sits on the same line so the name and "About" align.
            }.padding(.horizontal, 20).padding(.vertical, 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pwSurface)
        .overlay(alignment: .bottom) { Color.pwBorder.frame(height: PatchworkCard.hairline) }
    }
    /// The web's `.profile-cover`: the design cropped the way the card's
    /// strip crops it, and the name set on it. It grows with a long name
    /// rather than clipping the title it exists to show.
    ///
    /// The cloth stays the patch's own: the only darkening is a band behind
    /// the name and the counts, rising from clear over the 40pt above the
    /// name to 55% black under the words and falling away again under the
    /// counts. The numbers are for the palest cloth there is, white: 55%
    /// black over it composites to sRGB 0.45, relative luminance 0.17,
    /// so white text on it measures (1.05 / 0.22) 4.7:1, past the 4.5:1 the
    /// counts' small type needs; the name, large type, needs 3:1 and gets
    /// the same 4.7. Every real cloth is darker than white, so it only does
    /// better. Above the name and round the acts the cloth is untouched:
    /// the acts ride smoked glass, which carries its own contrast. (The web
    /// darkens the whole band, 75% to 30% to nothing; a first pass here
    /// darkened it 60% to 80% under everything, which turned a red cloth
    /// maroon.)
    private static let scrim: Double = 0.55
    private var coverBand: some View {
        VStack(alignment: .leading, spacing: 4) {
            VStack(alignment: .leading, spacing: 4) {
                Text(patch.name).font(Font.pw.displayTitle).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                Text(patch.countsLabel).font(Font.pw.subheadline).foregroundStyle(.white)
            }
            .background {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black.opacity(Self.scrim)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 40)
                    Color.black.opacity(Self.scrim)
                    LinearGradient(colors: [.black.opacity(Self.scrim), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 12)
                }
                // Edge to edge, and past the words above and below.
                .padding(.horizontal, -20).padding(.top, -40).padding(.bottom, -12)
            }
            // The acts on their own line under the counts they change, never
            // beside the name: a name gets the whole width, and a button
            // never wraps mid-word to make room for one.
            RelationshipControl(patch: patch, banned: envelope?.banned ?? false, known: envelope?.standing, placement: .cover, feedback: $feedback) { await load() }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.top, 8)
        }
        // Room above the name for the close and overflow discs and the
        // sheet's own handle, since the band now starts at the sheet's top.
        .padding(.horizontal, 20).padding(.top, 64).padding(.bottom, 16)
        .frame(maxWidth: .infinity, minHeight: 160, alignment: .bottomLeading)
        .background {
            TileMiniature(patch: patch, tagMotifs: session.tagMotifs, fit: .cover, side: 420)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(UIColor(hex: QuiltTheme.palette(for: patch).bg) ?? .black))
        // Each disc is drawn at 34pt inside a 44pt target, so the 5pt of
        // target round it comes off the inset that places it.
        .overlay(alignment: .topLeading) { closeDisc.padding(.leading, 7).padding(.top, 13) }
        .overlay(alignment: .topTrailing) { coverActs.padding(.trailing, 7).padding(.top, 13) }
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("patchCover")
    }
    /// The way out, at the top-left where a sheet's close belongs, as a glass
    /// disc on the cover rather than a word in a bar.
    private var closeDisc: some View {
        Button(action: close) {
            Image(systemName: "xmark")
                .font(Font.pw.subheadlineSemibold)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .modifier(GlassDisc())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .accessibilityLabel("Close")
        .accessibilityIdentifier("closePatch")
    }
    /// The acts that ride the cover's top corner, as the web's do: one glass
    /// button holding the exits — the website, and sharing this page — and,
    /// for the patch's own admin, editing it, which is where the web's
    /// Settings button sits.
    private var coverActs: some View {
        Menu {
            if !isUnclaimed && PatchAdmin.runs(session.standing(for: patch.slug)) {
                Button { editing = true } label: { Label("Edit patch", systemImage: "pencil") }
                    .accessibilityIdentifier("editPatch")
            }
            Link(destination: api.webURL("patches/\(patch.slug)")) { Label("Visit patch website", systemImage: "safari") }
            ShareLink(item: api.webURL("patches/\(patch.slug)")) { Label("Share", systemImage: "square.and.arrow.up") }
            // The reader's own Events list and nothing else (web ADR
            // 2026-12-17); offered once the quilt has said what is muted.
            if session.me != nil, session.mutedPatches != nil {
                let muted = session.isMuted(patch.id)
                Button { toggleMute(muted) } label: {
                    Label(muted ? "Unmute events" : "Mute events", systemImage: muted ? "bell" : "bell.slash")
                }
                .accessibilityIdentifier("muteEvents")
            }
            // Signed in, and not to a patch's own admin, as on the web.
            if session.me != nil && !PatchAdmin.runs(session.standing(for: patch.slug)) {
                Button { reporting = ReportTarget(kind: .patch, id: patch.id, subject: patch.name) } label: { Label("Report", systemImage: "flag") }
                    .accessibilityIdentifier("patchReport")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(Font.pw.subheadlineSemibold)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .modifier(GlassDisc())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .accessibilityLabel("More")
        .accessibilityIdentifier("profileOverflow")
    }
    private func toggleMute(_ muted: Bool) {
        Task {
            do {
                try await session.setMuted(!muted, id: patch.id, slug: patch.slug, name: patch.name)
                feedback = RelationshipFeedback(text: muted ? "Events unmuted" : "Events muted in the Events list. They stay on this page and in My Quilt.", refused: false)
            } catch {
                feedback = RelationshipFeedback(text: ProposalDetailView.sentence(error, fallback: "Could not change this"), refused: true)
            }
        }
    }
    /// State is worn in the head, never disguised as an action. Each of these
    /// is a fact about the patch; the one door among them is claiming a
    /// listing nobody runs, which follows the fact it answers.
    @ViewBuilder private var notices: some View {
        if patch.nonprofit == true {
            Text("Nonprofit").chipFace()
                .accessibilityHint(isUnclaimed ? "Whoever added this listing says it is a nonprofit organization."
                                               : "This patch’s admins say it is a nonprofit organization.")
                .accessibilityIdentifier("nonprofit")
        }
        if patch.aiWork == true { AIWorkChip() }
        if let moved {
            VStack(alignment: .leading, spacing: 6) {
                Label("This patch has moved to \(moved.host).", systemImage: "arrow.uturn.right")
                    .font(Font.pw.subheadline).fixedSize(horizontal: false, vertical: true)
                NavigationLink { RemotePatchView(host: moved.host, slug: moved.slug, close: close) } label: {
                    Text("See it on \(moved.host)").inkRow()
                }.accessibilityIdentifier("movedTo")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
        } else if let raw = patch.movedTo, let url = URL(string: raw), url.scheme == "https" {
            Link(destination: url) { Label("This patch has moved to \(url.host() ?? raw).", systemImage: "arrow.uturn.right") }.exitLink()
                .font(Font.pw.subheadline)
        }
        if isUnclaimed {
            // The fact first, then the one door it implies — worn in the
            // head, as the web's state notice is, never as a button standing
            // in for the state.
            VStack(alignment: .leading, spacing: 6) {
                Text("No one runs this patch yet. The community added it.")
                    .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("unclaimedNotice")
                claimDoor
            }
        } else if liningDiverged {
            // Public by design (web ADR 037): this patch amended the shared
            // baseline, and the divergence is worn, not whispered.
            Label("Amended lining", systemImage: "seal")
                .font(Font.pw.captionSemibold)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color(.secondarySystemFill), in: Capsule())
                .accessibilityIdentifier("amendedLining")
                .accessibilityHint("This patch changed the shared community standards every patch starts with. Its version is in Governance.")
        }
    }
    /// Where a claim starts: the quilt's own admins review claims on the
    /// website; anybody else claims here, or picks up the claim they hold;
    /// signed out, the same words open the sign-in sheet.
    @ViewBuilder private var claimDoor: some View {
        if session.me?.role == "admin" {
            Link(destination: api.webURL("admin/review/claims")) { Text("Review claims").font(Font.pw.subheadline) }
                .exitLink(fills: false)
        } else if session.me != nil {
            NavigationLink {
                ClaimPatchView(slug: patch.slug, name: patch.name) { slug in
                    // Set up: the listing is a live patch now, and this sheet
                    // is still the listing. It is let go and the patch docked
                    // afresh, which is where the reader lands.
                    Task { await session.openFromProfile(slug: slug) }
                }
            } label: {
                Text(claimInProgress ? "Your claim is in progress" : "If it's yours, claim it").font(Font.pw.subheadline).inkRow(fills: false).tapTarget()
            }
            .accessibilityIdentifier("claimDoor")
        } else {
            Button { signingIn = true } label: {
                Text("If it's yours, claim it").font(Font.pw.subheadline).inkRow(fills: false).tapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("claimDoor")
        }
    }
    private var glimpses: some View {
        VStack(alignment: .leading, spacing: 24) {
            if AIWork.prompts(runs: PatchAdmin.runs(session.standing(for: patch.slug)), unclaimed: isUnclaimed, aiWork: patch.aiWork) {
                AIWorkPrompt(slug: patch.slug) { Task { await load() } }
            }
            if hasAbout { about }
            if lendAHandDoor || askForAHandDoor { helpDoors }
            eventsGlimpse
            if showsMembers { membersGlimpse }
            if showsGovernance { governanceGlimpse }
            if showsNoticeboard { noticeboardGlimpse }
            if showsNoticeboard, let help { HelpGlimpseSection(quilt: session.quilt, patch: patch, glimpse: help, close: close) { Task { await loadHelp() } } }
            VStack(alignment: .leading, spacing: 10) {
                Divider()
                Link(destination: api.webURL("patches/\(patch.slug)")) { Label("Visit patch website", systemImage: "safari") }.exitLink()
                // The sentence used to be a door out to the website, because
                // following was the website's. It is now a door into the
                // sheet: the act is native, so the invitation is too. Signed
                // in, there is nothing to say here — the control is in the
                // head, where the counts it changes are.
                if session.me == nil { SignInAction(text: "Sign in to follow or join.") }
            }
            if let error {
                Text(error).foregroundStyle(Color.pwTextMuted)
                Button("Reload patch") { Task { await load() } }
            }
        }.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 32)
    }
    private var helpDoors: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            if lendAHandDoor {
                if session.me != nil {
                    NavigationLink { LendAHandView(quilt: session.quilt, patch: patch, close: close) } label: {
                        Label("Lend a hand", systemImage: "hand.raised").inkRow()
                    }
                    .accessibilityIdentifier("lendAHandDoor")
                } else {
                    Button { signingIn = true } label: { Label("Lend a hand", systemImage: "hand.raised").inkRow() }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("lendAHandDoor")
                }
            }
            if askForAHandDoor {
                NavigationLink { AskForAHandView(quilt: session.quilt, patch: patch, close: close) { Task { await loadHelp() } } } label: {
                    Label("Ask for a hand", systemImage: "hand.wave").inkRow()
                }
                .accessibilityIdentifier("askForAHandDoor")
            }
        }
    }
    /// About says what this patch *is*, and the events under it read
    /// differently once you know. It needs no fetch, so it is the glimpse a
    /// sheet at rest can show whole.
    private var about: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            StaticHeading(title: "About")
            if let site = patch.website, let url = URL(string: site), url.scheme == "https" || url.scheme == "http" {
                Link(destination: url) { Label(url.host() ?? site, systemImage: "link") }.exitLink()
            }
            ForEach(patchLinks, id: \.self) { link in
                if let url = patchLink(link) {
                    Link(destination: url) { Label(linkLabel(link), systemImage: "arrow.up.forward") }.exitLink()
                }
            }
            PatchPlacesList(places: patch.places)
            if let handle = atprotoHandle {
                // Past tense on purpose (web ADR 062): the binding was checked
                // once, when the claim was verified, and nothing re-checks it.
                VStack(alignment: .leading, spacing: 2) {
                    Text("@\(handle)").font(.subheadline.monospaced())
                    Text("atproto handle, proved when this patch was claimed")
                        .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                }
            }
        }
    }
    private var eventsGlimpse: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            GlimpseHeading(title: "Events") { PatchCalendar(quilt: session.quilt, patch: patch, close: close) }
            if let events {
                if events.isEmpty { Text("No upcoming events.").foregroundStyle(Color.pwTextMuted) }
                ForEach(events.prefix(3)) { event in
                    NavigationLink { EventDetail(quilt: session.quilt, initial: event, close: close) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.title).foregroundStyle(Color.pwText).calledOff(event.cancelled)
                            if event.cancelled { CancelledPill() }
                            Text(event.dateLabel).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.accessibilityIdentifier("eventRow")
                }
                // The head states the patch's whole upcoming count and this
                // list is capped at three, so the glimpse has to admit it is
                // a glimpse rather than let the two numbers fight.
                if moreEvents > 0 {
                    NavigationLink { PatchCalendar(quilt: session.quilt, patch: patch, close: close) } label: {
                        Text("\(moreEvents) more upcoming").font(Font.pw.subheadline).inkRow().tapTarget()
                    }
                }
            } else { Text("Pull up to see what’s coming.").foregroundStyle(Color.pwTextMuted) }
            // Under the events it adds to, worded as what it will do. Signed
            // out it is the sign-in sheet, the way the heart on a card is.
            EventDoorRow(door: eventDoor) { if eventDoor == .signIn { signingIn = true } else { composing = true } }
        }
    }
    private var eventDoor: EventPosting.Door { session.eventDoor(for: patch, envelope: envelope) }
    private var moreEvents: Int {
        let shown = events?.prefix(3).count ?? 0
        return max(0, (patch.upcomingEventCount ?? shown) - shown)
    }
    private var membersGlimpse: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            GlimpseHeading(title: roster?.title ?? "Members", trailing: memberTrailing) {
                PatchMemberList(quilt: session.quilt, slug: patch.slug, close: close)
            }
            if let roster {
                if roster.members.isEmpty {
                    Text(roster.emptyMessage).foregroundStyle(Color.pwTextMuted)
                } else {
                    ForEach(roster.members.prefix(4)) { member in
                        if let handle = People.door(member.username) {
                            NavigationLink { PersonProfile(quilt: session.quilt, username: handle, close: close) } label: {
                                PersonRow(name: member.name, initial: member.initial, avatar: member.avatar, role: member.role, detail: member.aside)
                                    .foregroundStyle(Color.pwText)
                            }
                            .accessibilityIdentifier("memberChip")
                        } else {
                            PersonRow(name: member.name, initial: member.initial, avatar: member.avatar, role: member.role, detail: member.aside)
                                .accessibilityIdentifier("memberChip")
                        }
                    }
                }
            } else { Text("Pull up to see who’s here.").foregroundStyle(Color.pwTextMuted) }
        }
    }
    /// The total belongs beside a heading that says Members. Beside "Admins"
    /// it would count people the list below deliberately omits.
    private var memberTrailing: String? {
        guard let roster, !roster.adminsOnly, roster.memberCount > roster.members.prefix(4).count else { return nil }
        return String(roster.memberCount)
    }
    private var governanceGlimpse: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            GlimpseHeading(title: "Governance") {
                PatchGovernanceHome(quilt: session.quilt, patch: patch, close: close)
            }
            let docs = documents ?? []
            let open = recordWithheld ? [] : (proposals ?? [])
            if documents == nil && proposals == nil {
                Text("Pull up to see how this patch decides.").foregroundStyle(Color.pwTextMuted)
            } else if docs.isEmpty && open.isEmpty {
                // Two kinds of empty, three sentences. A reader shown only
                // what a patch published must not take it for the whole record.
                Text(governanceEmptyLine).foregroundStyle(Color.pwTextMuted)
            } else {
                ForEach(docs.prefix(3)) { document in
                    NavigationLink { GovernanceDocumentDetail(quilt: session.quilt, initial: document, close: close) } label: {
                        HStack {
                            Text(document.title).foregroundStyle(Color.pwText)
                            Spacer()
                            if let version = document.version { Text("v\(version)").font(Font.pw.caption).foregroundStyle(Color.pwTextMuted) }
                        }
                    }.accessibilityIdentifier("documentChip")
                }
                ForEach(open.prefix(3)) { proposal in
                    NavigationLink { ProposalDetailView(quilt: session.quilt, initial: proposal, close: close) } label: {
                        HStack {
                            Text(proposal.title).foregroundStyle(Color.pwText)
                            Spacer()
                            // A question is said to be one before its badge,
                            // so an open one is not read as a vote.
                            if proposal.isSenseCheck {
                                Text("Sense check").font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                                    .accessibilityIdentifier("proposalChipSense")
                            }
                            OutcomeBadge(proposal: proposal)
                        }
                    }.accessibilityIdentifier("proposalChip")
                }
            }
        }
    }
    private var noticeboardGlimpse: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            GlimpseHeading(title: "Noticeboard") {
                PatchNoticeboard(quilt: session.quilt, patch: patch, close: close) { Task { await loadNoticeGlimpse() } }
            }
            if let noticeGlimpse {
                if noticeGlimpse.isEmpty { Text("Nothing on the board yet.").foregroundStyle(Color.pwTextMuted) }
                ForEach(noticeGlimpse.prefix(3)) { notice in
                    NavigationLink {
                        // A reply, the switch or a take-down from here leaves
                        // these three rows out of date.
                        NoticeDetailView(quilt: session.quilt, initial: notice, close: close) { Task { await loadNoticeGlimpse() } }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            if notice.hiddenByBlock {
                                // No title came: the reader blocked its author.
                                HiddenByBlockLine(name: notice.author, username: notice.authorUsername, id: nil)
                            } else {
                                Text(notice.title).foregroundStyle(Color.pwText).multilineTextAlignment(.leading)
                            }
                            // The hidden line names the author already.
                            Text(notice.hiddenByBlock ? Noticeboard.repliesLabel(notice)
                                 : "\(notice.author) · \(Noticeboard.repliesLabel(notice))")
                                .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.accessibilityIdentifier("noticeChip")
                }
            } else if !roomsAnswered {
                Text("Pull up to see what’s on the board.").foregroundStyle(Color.pwTextMuted)
            }
        }
    }
    private var governanceEmptyLine: String {
        if recordWithheld { return "Proposals and decisions here are not public." }
        if documentsPublishedOnly { return "Nothing published yet." }
        return "Nothing recorded yet."
    }
    private func patchLink(_ link: PatchLink) -> URL? {
        // Either column may hold the address: the web renders `url` as the
        // href and `label` as the text, and real patches have filled the two
        // in the other order. Whichever parses as a link is the link.
        for candidate in [link.url, link.label] {
            if let url = URL(string: candidate), url.scheme == "https" || url.scheme == "http", url.host() != nil { return url }
        }
        return nil
    }
    private func linkLabel(_ link: PatchLink) -> String {
        guard let url = patchLink(link) else { return link.label }
        let other = url.absoluteString == link.url ? link.label : link.url
        let trimmed = other.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (url.host() ?? link.url) : trimmed
    }
    private func load() async {
        error = nil
        do { envelope = try await api.get("nodes/\(initial.slug)") }
        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        // Best effort, and only where there is a listing and an account:
        // whether the door says "claim it" or "your claim is in progress".
        if isUnclaimed, session.me != nil, let state = try? await api.claimState(slug: initial.slug) {
            claimInProgress = state.claim != nil
        }
    }
    /// What the pull costs: one request per room, and none for About. The
    /// events one carries `from=now`, so a section headed Upcoming can only
    /// hold what is.
    private func loadGlimpses() async {
        glimpsesAsked = true
        let slug = patch.slug
        let claimed = !isUnclaimed
        async let eventPage = try? api.events(slug: slug, limit: 3, from: Date())
        async let memberPage: MemberPage? = claimed ? try? api.get("nodes/\(slug)/members", query: [URLQueryItem(name: "limit", value: "12")]) : nil
        async let documentPage: GovernanceDocumentPage? = claimed ? try? api.get("nodes/\(slug)/governance") : nil
        async let proposalPage: ProposalPage? = claimed ? try? api.get("nodes/\(slug)/proposals", query: [URLQueryItem(name: "limit", value: "3")]) : nil
        let (eventResult, memberResult, documentResult, proposalResult) = await (eventPage, memberPage, documentPage, proposalPage)
        guard !Task.isCancelled else { return }
        events = eventResult?.items ?? []
        if claimed {
            // A member or admin is listed everyone, whatever the patch
            // publishes to visitors, so the glimpse is never withheld from them.
            let inRoom = Noticeboard.inRoom(session.standing(for: slug) ?? envelope?.standing)
            roster = memberResult.map { MemberRoster(page: $0, inRoom: inRoom) }
            documentsPublishedOnly = documentResult?.publishedOnly ?? false
            documents = documentResult.map { page in (page.items ?? []).filter { liningDiverged || $0.kind != "lining" } }
            // A record kept to the room still reaches the room: a member is
            // answered with the rows, so rows mean it is not withheld here.
            recordWithheld = (proposalResult?.publicGovernanceRecord == "nobody" || patch.publicGovernanceRecord == "nobody")
                && (proposalResult?.items ?? []).isEmpty
            proposals = proposalResult.map { $0.items ?? [] }
        }
        roomsAnswered = true
        await loadNoticeGlimpse()
        await loadHelp()
    }
    /// Only for the patch's own people, and only where the quilt said this
    /// patch has any of it.
    private func loadHelp() async {
        guard showsNoticeboard, envelope?.takesVolunteers != nil || envelope?.takesRequests != nil else { help = nil; return }
        let read = await HelpGlimpse.load(api: api, patch: patch, asks: envelope?.takesRequests == true, zone: session.eventZone(for: patch))
        guard !Task.isCancelled else { return }
        help = read
    }
    /// One more request, and only for a reader the board is for.
    private func loadNoticeGlimpse() async {
        guard showsNoticeboard else { noticeGlimpse = nil; return }
        let page = try? await api.notices(slug: patch.slug)
        guard !Task.isCancelled else { return }
        noticeGlimpse = page?.items
    }
}

private struct HeadBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
private struct SheetTopKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}


/// A round glass button for the cover's corner; a material where the system
/// has no glass. The glass is smoked, because the corner is above the
/// scrim: over a pale cloth, clear glass left the white glyph barely there.
private struct GlassDisc: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.tint(.black.opacity(0.35)), in: Circle())
        } else {
            content.background(Color.black.opacity(0.35), in: Circle())
        }
    }
}
