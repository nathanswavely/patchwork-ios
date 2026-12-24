// SPDX-License-Identifier: MPL-2.0
import Combine
import SwiftUI
import WebKit

/// Which lens the quilt is read through (web ADR 022, 035): the whole quilt,
/// or My Quilt — the patches the reader holds an active membership on. It is
/// the server's narrowing, not this client's: `scope=my` on the tree and the
/// feed, answered from the cookie's own account.
enum QuiltScope: Hashable {
    case whole, my
    /// The query a scoped read carries. The whole quilt is the unmarked
    /// default and carries nothing, so its reads are exactly the public ones
    /// they always were.
    var query: [URLQueryItem] { self == .my ? [URLQueryItem(name: "scope", value: "my")] : [] }
    /// The same thing as the one value `eventsQuery` takes.
    var value: String? { self == .my ? "my" : nil }
}

/// The one-time landing rule of web ADR 035, as a value: the "start on My
/// Quilt" preference fires once, at a cold load, and never re-asserts.
///
/// A cold load, for this client, is the first time a session object hears
/// back about the account after a launch — the quilt is opened, the cookie is
/// read, `auth/me` answers. Whatever that answer is (a person with the
/// preference on, a person with it off, nobody at all) the question is then
/// settled for the life of the session object. Signing in from the sheet
/// mid-session is not a cold load either: somebody who has been reading the
/// whole quilt and signs in to follow a patch should not have the quilt
/// swapped out from under them for having done so. A read that failed (no
/// network) settles nothing, so the next answer still counts as the first.
struct LaunchLens: Equatable {
    private(set) var settled = false
    /// The account was read. Returns the lens to switch to, at most once.
    mutating func accountRead(_ user: User?) -> QuiltScope? {
        defer { settled = true }
        guard !settled, user?.startOnMyQuilt == true else { return nil }
        return .my
    }
    /// A sign-in from the sheet: the launch is long over, so nothing fires.
    mutating func signedInMidSession() { settled = true }
}

/// One quilt's discovery state. The quilt, its search, and Discover read the
/// same filter, so narrowing on one narrows all of them; the quilt, the map,
/// the list and Events also read through the scope, which Discover and search
/// do not.
@MainActor final class QuiltSession: ObservableObject {
    let quilt: Quilt
    let api: PatchworkAPI
    @Published var instance: Instance?
    @Published var icon: UIImage?
    @Published var tabIcon: UIImage?
    @Published var tabIconDim: UIImage?
    /// The patches under the current scope: the whole tree, or only the
    /// reader's own. Every narrowing surface — the canvas, the map, the list,
    /// the Events tab's filter — reads this one.
    @Published private(set) var patches: [Patch] = []
    /// The whole tree, whatever the scope. Discover and the search field are
    /// not scoped (web ADR 022 names scope a lens on the discovery surfaces,
    /// and Discover's question is about the whole quilt), so they read this
    /// rather than a list that shrinks when the reader looks at their own.
    @Published private(set) var wholeQuilt: [Patch] = []
    /// The whole tree's placement, which is the order Discover breaks its
    /// ties by: the same order the canvas draws when nothing narrows it.
    @Published private(set) var wholeBaseline: [QuiltLayout.Tile] = []
    @Published private(set) var affinity: [Affinity] = []
    @Published private(set) var baseline: [QuiltLayout.Tile] = []
    @Published private(set) var tiles: [QuiltLayout.Tile] = []
    /// Tag name → motif slug from the quilt's vocabulary: how a patch that
    /// chose no motif still wears a mark that says what it is.
    @Published private(set) var tagMotifs: [String: String] = [:]
    /// The quilt's tag vocabulary as the server sent it. Kept whole rather
    /// than reduced to motifs, because `node_count` is the quilt's own answer
    /// to "how many patches wear this" — a whole-quilt, public number that the
    /// tree this client happens to hold is only an approximation of.
    @Published private(set) var tagTerms: [TagTerm] = []
    /// The search chip. Set only by "Show matches on the quilt", never by typing.
    @Published var query = "" { didSet { repack() } }
    @Published var tags = Set<String>() { didSet { repack() } }
    /// The third lens. Changing it asks the server again and leaves the other
    /// two alone: a filter built up in the whole quilt is still standing in My
    /// Quilt, and the empty state says so rather than clearing it. Never
    /// persisted on the device: the whole quilt is where a launch starts,
    /// unless the account's own "start on My Quilt" says otherwise, and that
    /// is honoured once per launch and never again (web ADR 035, `LaunchLens`).
    @Published var scope = QuiltScope.whole {
        didSet { if scope != oldValue { Task { await loadTree() } } }
    }
    /// The patch whose profile is docked over whichever surface opened it.
    @Published var docked: Patch?
    @Published var switching = false
    /// The top bar's field is live: results show under it, and the bottom
    /// bar's search button focuses it rather than opening anything.
    @Published var searching = false
    @Published var searchText = ""
    @Published var loading = true
    @Published var error: String?
    /// The register the reader is drawing in (docs/adr/112). It is the
    /// reader's setting rather than the quilt's, but it lives here because
    /// the quilt is what it changes: publishing it re-renders the canvas, and
    /// setting `QuiltTheme.colorMode` from the same place keeps the palette
    /// the layers resolve in step with the one the views were told about.
    @Published private(set) var colorMode = QuiltTheme.colorMode
    /// Who this quilt says the reader is, or nobody. It is the account menu's
    /// whole state: there is one session per quilt, held in the cookie jar,
    /// and this is the quilt's own answer to `auth/me` about it.
    @Published private(set) var me: User?
    /// A suspended account, held apart from `me` (web v0.43.0). The web
    /// treats a suspended account as signed out everywhere but its one page,
    /// and so does this: `me` stays nil, so nothing else asks the quilt for
    /// anything an account would, and the quilt's tabs give way to
    /// `SuspendedScreen`. The other quilts are not touched.
    @Published private(set) var suspendedAccount: User?
    /// Whoever owns the account on this quilt, suspended or not: for the
    /// pages a suspended account still reaches (deleting it).
    var accountHolder: User? { me ?? suspendedAccount }
    /// Listening for a suspended refusal from any request on this quilt.
    private var suspensionWatch: AnyCancellable?
    /// When `auth/me` was last asked because of one, so a quilt whose
    /// answers disagree cannot set off one read after another.
    private var suspensionAsked: Date?
    /// Every patch this reader holds something on — active or pending — as
    /// the quilt last stated it. One index, read by the profile, the cards and
    /// the Dashboard alike, so no two surfaces can disagree about who the
    /// reader is to a patch. Empty is the honest answer for a signed-out one.
    @Published private(set) var memberships: [Membership] = []
    /// The patches this reader has been invited into and has not answered
    /// (web ADR 098). Held apart from `memberships` on purpose, as the web
    /// holds them: every reader of the index counts what it holds as "my
    /// patches", and an invitation is not one. The server keeps them apart
    /// the same way — `me/nodes` never serves an invited row.
    @Published private(set) var invitations: [Invitation] = []
    /// A sentence for the profile that is about to dock — "Patch created",
    /// "This patch is yours" — said once, in the place the reader lands, by
    /// whichever sheet sent them there and has since gone.
    @Published var arrival: ArrivalNote?
    /// The one-screen Welcome is up (see `WelcomeRule`).
    @Published private(set) var welcoming = false
    /// How many notifications this reader has not read, on this quilt. It is
    /// the bell's whole state and the Dashboard's first row, which is why it
    /// lives here rather than in either of them: two surfaces counting
    /// separately would eventually disagree.
    ///
    /// Reading one subtracts locally and clearing zeroes locally; the poll
    /// below is reconciliation and nothing else (web issue #55 — a badge that
    /// moved only on the poll sat there for up to a minute after the thing
    /// had been read, which reads as broken). Zero is the honest answer for a
    /// signed-out reader, and no count is asked for without a session.
    @Published private(set) var unread = 0
    /// The sixty-second reconciliation, alive only while a signed-in reader
    /// has the app in front of them.
    private var unreadPoll: Task<Void, Never>?
    /// Whether this launch has already had its one chance to open on My
    /// Quilt (web ADR 035; see `LaunchLens`).
    private var launchLens = LaunchLens()
    /// Set when the reader has just deleted their account, so the quilt they
    /// are left on can say so once the Settings sheet has gone.
    @Published var farewell = false
    /// Moves whenever an event is edited or deleted from this app. An event
    /// is drawn on half a dozen lists — the Events tab, a patch's calendar
    /// and glimpse, the Dashboard — each holding its own copy, so the one
    /// screen that changed it says so here and every list that is watching
    /// reads its page again rather than keep showing what is gone.
    @Published private(set) var eventRevision = 0
    func eventsChanged() { eventRevision += 1 }
    /// The same signal for what a patch's admin answers: a request approved
    /// or rejected, a suggestion reviewed, somebody invited, removed or
    /// reinstated. The Dashboard's counts and a patch's Members room each
    /// hold their own copy, and read it again when this moves.
    @Published private(set) var adminRevision = 0
    func adminChanged() { adminRevision += 1 }
    /// The same signal for the reader's blocks: moved after every block and
    /// unblock the server accepts. A profile, a notice, a board, a proposal's
    /// discussion and the blocked list each read their copy again, so what
    /// a blocked person wrote folds away (or comes back) wherever it shows.
    @Published private(set) var blockEpoch = 0
    func blocksChanged() { blockEpoch += 1 }
    /// The patches whose events the reader muted in the whole-quilt Events
    /// list, or nil where nobody is signed in or the quilt is too old to
    /// know — and then no control for it is drawn.
    @Published private(set) var mutedPatches: [MutedPatch]?
    func isMuted(_ id: String) -> Bool { mutedPatches?.contains { $0.nodeId == id } ?? false }
    /// Mute a patch's events, or stop. The lists that read it ask again.
    func setMuted(_ muted: Bool, id: String, slug: String, name: String) async throws {
        do {
            if muted { try await api.muteEvents(node: id) } else { try await api.unmuteEvents(node: id) }
        } catch APIError.unauthenticated { signedOut(); return }
        var list = (mutedPatches ?? []).filter { $0.nodeId != id }
        if muted { list.insert(MutedPatch(nodeId: id, slug: slug, name: name), at: 0) }
        mutedPatches = list
        eventsChanged()
    }
    func refreshMuted() async {
        guard me != nil else { mutedPatches = nil; return }
        mutedPatches = try? await api.mutedPatches()
    }
    /// Whether what is on screen is what was kept from the last launch
    /// (QuiltKeep) rather than what the quilt has said this time.
    private var drawnFromKeep = false
    /// This session's own reads of the description and icon, which a kept
    /// copy stands in for until they answer.
    private var instanceRead = false
    private var iconRead = false
    init(quilt: Quilt) {
        self.quilt = quilt; api = PatchworkAPI(base: quilt.url)
        // The quilt as it was last seen, drawn before anything is asked, so a
        // launch opens on the quilt rather than on a spinner. `load` reads it
        // all again behind the drawing.
        if let kept = QuiltKeep.read(.instance, of: quilt) { instance = try? PatchworkAPI.decode(kept) }
        if let kept = QuiltKeep.read(.tree, of: quilt), let tree: TreeResponse = try? PatchworkAPI.decode(kept) {
            show(tree, asked: .whole)
            loading = false
            drawnFromKeep = true
        }
        if let kept = QuiltKeep.read(.icon, of: quilt), let image = UIImage(data: kept) { showIcon(image) }
        suspensionWatch = NotificationCenter.default.publisher(for: .patchworkSuspended)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let host = note.userInfo?["host"] as? String
                Task { @MainActor in await self?.suspensionReported(host: host) }
            }
    }
    func apply(colorMode next: ColorMode) {
        QuiltTheme.colorMode = next
        guard colorMode != next else { return }
        colorMode = next
    }
    var filtered: [Patch] { patches.filter { QuiltLayout.matches($0, query: query, tags: tags) } }
    var activeFilterCount: Int { tags.count + (query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : 1) }
    var mapEnabled: Bool { instance?.modules?["map"] != false }
    /// Tags by how many patches wear them, most-worn first; ties read A to Z.
    var rankedTags: [(tag: String, count: Int)] { Self.rank(patches: wholeQuilt, terms: tagTerms) }
    /// The ranking, as a value so it can be checked without a quilt.
    ///
    /// The count is the server's `node_count` wherever the vocabulary
    /// endpoint answered for that tag, and the count derived from the patches
    /// in hand only where it did not — a quilt that will not serve `tags` gets
    /// a number that is honest about the tree rather than no number at all.
    /// Ordering is the web's: count descending, ties A to Z.
    ///
    /// A term nothing wears is dropped, which is where this parts company
    /// with the web. The web lists the whole vocabulary and prints the zero;
    /// here the same array is also the filter sheet's chips, and a chip that
    /// can only empty the quilt is worse than an absent one.
    nonisolated static func rank(patches: [Patch], terms: [TagTerm]) -> [(tag: String, count: Int)] {
        var derived: [String: Int] = [:]
        for patch in patches { for tag in Set(patch.tags ?? []) { derived[tag, default: 0] += 1 } }
        var served: [String: Int] = [:]
        for term in terms { if let count = term.nodeCount { served[term.name] = count } }
        var names = Set(derived.keys)
        for (name, count) in served where count > 0 { names.insert(name) }
        return names.map { (tag: $0, count: served[$0] ?? derived[$0] ?? 0) }
            .filter { $0.count > 0 }
            .sorted { $0.count == $1.count ? $0.tag.localizedStandardCompare($1.tag) == .orderedAscending : $0.count > $1.count }
    }
    func clearFilters() { query = ""; tags = [] }
    func endSearch() { searching = false; searchText = "" }
    /// The one act that narrows: the field's text becomes the search chip.
    func showMatches() {
        let text = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        query = text
        endSearch()
    }
    func open(_ patch: Patch) { docked = patch }
    private func repack() {
        let sizes = Dictionary(uniqueKeysWithValues: baseline.map { ($0.id, $0.size) })
        tiles = activeFilterCount == 0 ? baseline : QuiltLayout.pack(filtered, affinity: affinity, sizes: sizes)
    }
    func load() async {
        await loadTree()
        if !instanceRead, let answer: (Instance, Data?) = try? await api.getKeeping("instance") {
            instance = answer.0
            instanceRead = true
            if let bytes = answer.1 { QuiltKeep.write(bytes, as: .instance, of: quilt) }
        }
        if tagTerms.isEmpty, let terms: [TagTerm] = try? await api.get("tags") {
            tagTerms = terms
            tagMotifs = Dictionary(terms.compactMap { term in term.motif.map { (term.name, $0) } }, uniquingKeysWith: { a, _ in a })
        }
        if !iconRead, let data = try? await api.data("instance/icon") {
            var image = UIImage(data: data)
            if image == nil { image = await SVGRasterizer().render(data, side: 50) }
            if let image {
                showIcon(image)
                iconRead = true
                QuiltKeep.write(data, as: .icon, of: quilt)
            }
        }
        await refreshAccount()
    }

    /// The tree under the current scope. A scoped read also fetches the
    /// whole tree the first time, because Discover and search still read it.
    /// An answer that arrives after the reader has already switched lenses
    /// again is dropped rather than drawn under the wrong one.
    ///
    /// `refreshingWhole` asks for the whole tree again even under My Quilt:
    /// a saved discovery preference changes what the whole quilt holds
    /// (`hide_amended_linings` never narrows `scope=my`), and Discover and
    /// search read the whole tree.
    func loadTree(refreshingWhole: Bool = false) async {
        let asked = scope
        loading = patches.isEmpty; error = nil
        defer { loading = false }
        do {
            if asked == .my, wholeQuilt.isEmpty || refreshingWhole, let whole: TreeResponse = try? await api.get("nodes/tree") {
                wholeQuilt = whole.tree.children ?? []
                wholeBaseline = QuiltLayout.pack(wholeQuilt, affinity: whole.affinity ?? [])
            }
            let (result, bytes): (TreeResponse, Data?) = try await api.getKeeping("nodes/tree", query: asked.query)
            guard asked == scope else { return }
            show(result, asked: asked)
            // Only the whole quilt is kept: it is what a launch opens on.
            if asked == .whole {
                drawnFromKeep = false
                if let bytes { QuiltKeep.write(bytes, as: .tree, of: quilt) }
            }
        } catch {
            // A whole quilt drawn from the last launch stays drawn when this
            // launch cannot reach it: last week's quilt, readable, beats an
            // error standing where it was.
            if !Task.isCancelled, asked == scope, !(drawnFromKeep && asked == .whole) { self.error = error.localizedDescription }
        }
    }
    private func show(_ result: TreeResponse, asked: QuiltScope) {
        patches = result.tree.children ?? []; affinity = result.affinity ?? []
        baseline = QuiltLayout.pack(patches, affinity: affinity)
        if asked == .whole { wholeQuilt = patches; wholeBaseline = baseline }
        repack()
    }
    private func showIcon(_ image: UIImage) {
        icon = image; tabIcon = image.tabIcon(); tabIconDim = image.tabIcon(dimmed: true)
    }

    // MARK: The account

    /// Read back who the cookie says this is — but only if there is a cookie.
    ///
    /// A reader who has never signed in to this quilt makes no authenticated
    /// request at all: the check is local, host-scoped, and costs no round
    /// trip, so a signed-out launch reads exactly the public endpoints it
    /// always did.
    func refreshAccount() async {
        guard api.hasSession() else {
            me = nil; suspendedAccount = nil; memberships = []; mutedPatches = nil; scope = .whole
            _ = launchLens.accountRead(nil)
            return
        }
        do {
            let user = try await api.account()
            if hold(user) { _ = launchLens.accountRead(nil); return }
            me = user
            if let lens = launchLens.accountRead(user) { scope = lens }
            await refreshMemberships()
            await refreshMuted()
            await refreshUnread()
            startUnreadPoll()
        }
        catch APIError.unauthenticated { _ = launchLens.accountRead(nil); signedOut() }
        catch { /* A quilt that cannot be reached is not a quilt that signed us out. */ }
    }

    /// The sheet's ending: the account menu is what confirms it.
    ///
    /// The sign-in answers do not say whether the account is suspended; only
    /// `auth/me` does (web v0.43.0). So, as the web's own sign-in does, it is
    /// read before the account is believed, and a suspended one is held apart
    /// rather than signed in. A quilt that cannot answer it leaves the
    /// sign-in's own answer standing, and the refusal backstop below still
    /// catches a suspension on the first request it meets.
    func signedIn(_ user: User) {
        launchLens.signedInMidSession()
        if hold(user) { return }
        Task {
            let account: User
            do { account = try await api.account() }
            catch APIError.unauthenticated { signedOut(); return }
            catch { account = user }
            if hold(account) { return }
            me = account
            await refreshMemberships()
            await refreshMuted()
            // A refusal on the way may have shown the account is suspended
            // after all, and then there is nobody to welcome.
            guard me != nil else { return }
            // A reader who belongs nowhere yet — an account made a moment
            // ago, on the username step — is shown the Welcome once.
            if WelcomeRule.shouldWelcome(memberships: memberships, dismissed: WelcomeRule.dismissed(quilt: quilt, userID: user.id)) {
                withAnimation { welcoming = true }
            }
            await refreshUnread()
            startUnreadPoll()
        }
    }

    /// Either of the Welcome's answers lets it go for good, for this account
    /// on this quilt: skipping has to genuinely exit, as on the web.
    func dismissWelcome() {
        if let me { WelcomeRule.dismiss(quilt: quilt, userID: me.id) }
        withAnimation { welcoming = false }
    }

    /// Any authenticated call anywhere can land here: a 401 means the session
    /// is gone, whatever was being asked for.
    func signedOut() {
        me = nil
        suspendedAccount = nil
        // My Quilt is only a lens for somebody the quilt knows; without an
        // account there is nothing for `scope=my` to be about.
        scope = .whole
        memberships = []
        invitations = []
        mutedPatches = nil
        welcoming = false
        unread = UnreadTally.cleared
        stopUnreadPoll()
    }

    // MARK: A suspended account

    /// The one funnel every account answer passes through. A suspended
    /// account clears everything a signed-in one holds and is kept apart, so
    /// the app reads this quilt as a visitor would, apart from the one page.
    /// True when it was held.
    private func hold(_ user: User) -> Bool {
        guard user.isSuspended else { suspendedAccount = nil; return false }
        signedOut()
        suspendedAccount = user
        return true
    }

    /// Some request on some quilt was refused as suspended. Only this
    /// quilt's own refusal counts here, and it only means "ask again":
    /// `auth/me` decides. Asked at most once every few seconds, so a quilt
    /// whose `auth/me` disagrees with its refusals cannot start a loop.
    func suspensionReported(host: String?) async {
        guard let host, !host.isEmpty, host.lowercased() == quilt.url.host()?.lowercased() else { return }
        guard suspendedAccount == nil else { return }
        if let asked = suspensionAsked, Date().timeIntervalSince(asked) < 5 { return }
        suspensionAsked = Date()
        await refreshAccount()
    }

    // MARK: The unread count

    /// The server's own number. Silent on failure: a bell with a stale badge
    /// beats an error nobody asked for, and the last known count stays.
    func refreshUnread() async {
        guard me != nil else { unread = UnreadTally.cleared; return }
        do { unread = UnreadTally.reconciled(try await api.unreadNotifications()) }
        catch APIError.unauthenticated { signedOut() }
        catch { /* Leave the last known count in place. */ }
    }

    /// One row — or several — went from unread to read.
    func noteRead(_ count: Int = 1) { unread = UnreadTally.read(unread, count) }
    /// A dismissed row takes the badge with it only if it was unread.
    func noteDismissed(wasUnread: Bool) { unread = UnreadTally.dismissed(unread, wasUnread: wasUnread) }
    /// Mark-all-read and clear-all both empty the table server-side.
    func clearUnread() { unread = UnreadTally.cleared }

    /// What the app's foreground does to the count: read it again on the way
    /// in, and keep the sixty-second reconciliation running only while
    /// somebody is looking at it. A backgrounded app polling a quilt is a
    /// request nobody asked for.
    func scenePhaseChanged(to phase: ScenePhase) {
        guard phase == .active else { stopUnreadPoll(); return }
        // Lifting a suspension is not announced: the next `auth/me` simply
        // carries no date, and the quilt comes back.
        if suspendedAccount != nil { Task { await refreshAccount() }; return }
        Task { await refreshUnread() }
        startUnreadPoll()
    }

    private func startUnreadPoll() {
        guard unreadPoll == nil, me != nil else { return }
        unreadPoll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60 * 1_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.refreshUnread()
            }
        }
    }

    private func stopUnreadPoll() {
        unreadPoll?.cancel()
        unreadPoll = nil
    }

    // MARK: The membership index

    /// Read back every patch this reader holds something on. Asked only where
    /// there is an account to ask about — a signed-out reader still makes
    /// exactly the public reads they always did — and asked again after every
    /// act, so the profile, the cards and the Dashboard all answer from one
    /// index rather than from three guesses about what just happened.
    func refreshMemberships() async {
        guard me != nil else { memberships = []; invitations = []; return }
        do {
            let api = api
            memberships = try await MembershipPage.all { try await api.get("me/nodes", query: $0) }
        } catch APIError.unauthenticated {
            signedOut()
            return
        } catch {
            // A quilt that could not be reached has not changed who anyone is.
        }
        // Read beside the index, as the web's store reads them, so an act on
        // either kind of row leaves both answering from the quilt.
        await refreshInvitations()
    }

    /// The invitations alone: a notification that names one may have arrived
    /// after the index was last read.
    func refreshInvitations() async {
        guard me != nil else { invitations = []; return }
        do { invitations = try await api.invitations() }
        catch APIError.unauthenticated { signedOut() }
        catch { /* Best effort: an unread list is not an empty one. */ }
    }

    /// Whether this reader holds an unanswered invitation into a patch.
    func isInvited(_ slug: String) -> Bool { invitations.contains { $0.nodeSlug == slug } }
    /// The unanswered invitation into a patch, for who sent it.
    func invitation(_ slug: String) -> Invitation? { invitations.first { $0.nodeSlug == slug } }

    /// Whether the reader has asked to join a patch and not been answered,
    /// whatever standing sits beside the request.
    func hasRequest(_ slug: String) -> Bool { memberships.first { $0.nodeSlug == slug }?.hasRequest ?? false }

    /// Where the reader stands with one patch, or nowhere.
    func standing(for slug: String) -> Standing? { Self.standing(in: memberships, for: slug) }

    /// The role marks the quilt wears, by slug. My Quilt wears none: every
    /// tile on it is there because of a relationship, so a mark would say
    /// nothing.
    var quiltRoles: [String: MembershipRole] {
        guard scope == .whole else { return [:] }
        return memberships.reduce(into: [:]) { roles, row in
            if case let .active(role)? = row.standing, let slug = row.nodeSlug { roles[slug] = role }
        }
    }

    /// The same lookup as a value, so the index can be read without a quilt.
    nonisolated static func standing(in rows: [Membership], for slug: String) -> Standing? {
        rows.first { $0.nodeSlug == slug }?.standing
    }

    // MARK: The acts

    /// Follow a patch: a membership with the follower role, which the server
    /// accepts on a public patch and refuses on anything else.
    ///
    /// The answer is `following` rather than the server's `active`: a join
    /// answers `active` too, and the sentence that follows is not the same.
    @discardableResult func follow(_ slug: String) async throws -> String {
        let status = try await act("nodes/\(slug)/join", body: JoinRequest(role: "follower"))
        return status == "active" ? "following" : status
    }

    /// Join a patch, with the message its admins will read where the policy
    /// makes them decide. The server answers `active` or `pending` and this
    /// client repeats that answer rather than predicting it.
    @discardableResult func join(_ slug: String, message: String = "") async throws -> String {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await act("nodes/\(slug)/join", body: JoinRequest(message: text.isEmpty ? nil : String(text.prefix(500))))
    }

    /// Unfollow and Leave are one call: `…/leave` ends whatever active row
    /// there is. They stay two names because they are two acts to the person
    /// doing them.
    @discardableResult func unfollow(_ slug: String) async throws -> String { try await act("nodes/\(slug)/leave") }
    @discardableResult func leave(_ slug: String) async throws -> String { try await act("nodes/\(slug)/leave") }

    /// Take back a request nobody has answered. Withdrawing is not leaving
    /// (web ADR 088), and the server keeps them apart, so this client does too.
    @discardableResult func withdraw(_ slug: String) async throws -> String { try await act("nodes/\(slug)/withdraw") }

    /// The two answers to an invitation (web ADR 098). Their own routes, not
    /// join and leave: accepting is the one write that makes a member out of
    /// an invited row, and declining deletes a row that was never a
    /// membership — `…/leave` would refuse it.
    @discardableResult func acceptInvitation(_ slug: String) async throws -> String { try await act("nodes/\(slug)/invitations/accept") }
    @discardableResult func declineInvitation(_ slug: String) async throws -> String { try await act("nodes/\(slug)/invitations/decline") }

    private func act(_ path: String) async throws -> String { try await act(path, body: NoBody()) }

    /// Every act ends in the same place: the index, asked again. Whatever the
    /// server actually did is then what every surface is drawing.
    private func act(_ path: String, body: some Encodable & Sendable) async throws -> String {
        do {
            let answer: MembershipAct = try await api.post(path, body: body)
            await refreshMemberships()
            return answer.status ?? "ok"
        } catch APIError.unauthenticated {
            signedOut()
            throw APIError.unauthenticated
        }
    }

    /// Open a patch's profile from a surface that holds a slug rather than a
    /// patch — the Dashboard's rows, which are memberships. A patch on this
    /// quilt's tree is docked straight away; one the tree does not carry is
    /// fetched first, so a private patch the reader is in still opens.
    func open(slug: String) async {
        if let patch = patches.first(where: { $0.slug == slug }) ?? wholeQuilt.first(where: { $0.slug == slug }) { docked = patch; return }
        if let response: PatchResponse = try? await api.get("nodes/\(slug)") { docked = response.patch }
    }

    /// A patch asked for again from inside its own docked profile — a person
    /// reached from its members room names it under "Runs". A sheet holding
    /// the same patch cannot be handed it a second time, so the sheet is let
    /// go and the patch docked afresh once it has gone, which brings the
    /// reader back to its profile from however deep in its rooms they were.
    /// Any other patch simply takes the sheet's place.
    func openFromProfile(slug: String) async {
        if docked?.slug == slug {
            waitingToDock = slug
            docked = nil
            return
        }
        await open(slug: slug)
    }
    /// A patch named inside some other sheet — the notifications, the
    /// quilt's information stack — docks once that sheet has gone: a sheet
    /// cannot be presented while another is still leaving.
    func dock(afterSheet slug: String) { waitingToDock = slug }
    private var waitingToDock: String?
    /// Whether a sheet that is leaving has left a patch to dock behind it.
    var patchWaiting: Bool { waitingToDock != nil }
    /// A sheet has gone (its presenter's `onDismiss`), and a patch may be
    /// waiting for the quilt underneath.
    func sheetDismissed() {
        guard let slug = waitingToDock else { return }
        waitingToDock = nil
        Task { await open(slug: slug) }
    }

    /// Let go of this quilt, and only this quilt.
    ///
    /// The cookie is cleared whatever the POST did. A 401 means the session
    /// was already gone; anything else means the quilt could not be reached,
    /// and a reader who pressed Sign out on a train should not still be signed
    /// in when they get off — the server-side session then expires on its own.
    func signOut() async {
        do { try await api.signOut() }
        catch { }
        api.clearSession()
        signedOut()
    }
}

/// The two exits that have to carry something with them. Every authenticated
/// act still happens on the quilt's website, and a link that arrives there
/// blank makes the reader do the work twice: retype what they searched for, or
/// find again the patch they were reading when they decided to sign in.
extension PatchworkAPI {
    func webURL(_ path: String, query: [URLQueryItem]) -> URL {
        var parts = URLComponents(url: webURL(path), resolvingAgainstBaseURL: false)
        parts?.queryItems = query.isEmpty ? nil : query
        return parts?.url ?? webURL(path)
    }
    /// The website's sign-in, which is where following, joining and posting
    /// live. `redirect` is the web's own parameter: it lands the reader back
    /// on the page they left rather than on a signed-in home they never asked
    /// for.
    func loginURL(returningTo path: String? = nil) -> URL {
        guard let path, !path.isEmpty else { return webURL("login") }
        return webURL("login", query: [URLQueryItem(name: "redirect", value: path)])
    }
    /// The website's suggestion form, carrying the name the reader typed.
    func suggestURL(name: String) -> URL {
        let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return webURL("submit") }
        return webURL("submit", query: [URLQueryItem(name: "name", value: text)])
    }
}

extension UIImage {
    /// A 25pt square drawn in its own colours: the quilt's mark is identity,
    /// not a template glyph, and keeps its hard edges.
    func tabIcon(dimmed: Bool = false) -> UIImage {
        let side: CGFloat = 25
        let scale = max(side / size.width, side / size.height)
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        let origin = CGPoint(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            context.cgContext.clip(to: CGRect(x: 0, y: 0, width: side, height: side))
            draw(in: CGRect(origin: origin, size: drawn), blendMode: .normal, alpha: dimmed ? 0.45 : 1)
        }.withRenderingMode(.alwaysOriginal)
    }
}

extension Patch {
    /// The head's counts, worded as the web words them: a listing nobody runs
    /// counts who follows it, a claimed patch counts its members, and the
    /// upcoming count is never the all-time one beside it on the row.
    var countsLabel: String {
        var parts = [communityListing ? "\(followerCount ?? 0) Following" : "\(memberCount ?? 0) Member\(memberCount == 1 ? "" : "s")"]
        if let upcoming = upcomingEventCount { parts.append("\(upcoming) Upcoming Event\(upcoming == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }
}

/// Quilt icons are usually SVG, which UIImage cannot decode; a web page can.
/// The page draws it into a canvas and hands back a PNG, so nothing depends
/// on the web view ever being painted on screen.
@MainActor final class SVGRasterizer: NSObject, WKNavigationDelegate {
    private var loaded: CheckedContinuation<Void, Never>?
    private var webView: WKWebView?
    func render(_ data: Data, side: CGFloat) async -> UIImage? {
        guard let svg = String(data: data, encoding: .utf8), svg.contains("<svg") else { return nil }
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: side, height: side))
        web.navigationDelegate = self
        webView = web
        web.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: nil)
        await withCheckedContinuation { loaded = $0 }
        let scale = UIScreen.main.scale
        let px = Int(side * scale)
        let script = """
        return await new Promise(resolve => {
            const img = new Image();
            img.onload = () => {
                const canvas = document.createElement('canvas');
                canvas.width = \(px); canvas.height = \(px);
                canvas.getContext('2d').drawImage(img, 0, 0, \(px), \(px));
                resolve(canvas.toDataURL('image/png'));
            };
            img.onerror = () => resolve(null);
            img.src = URL.createObjectURL(new Blob([svg], { type: 'image/svg+xml' }));
        });
        """
        let result = try? await web.callAsyncJavaScript(script, arguments: ["svg": svg], contentWorld: .page)
        guard let dataURL = result as? String, let comma = dataURL.firstIndex(of: ","),
              let png = Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...])) else { return nil }
        return UIImage(data: png, scale: scale)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded?.resume(); loaded = nil }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { loaded?.resume(); loaded = nil }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { loaded?.resume(); loaded = nil }
}
