// SPDX-License-Identifier: MPL-2.0

import SwiftUI

/// The people in a patch, as a patch publishes them (web ADR 006, ADR 095).
///
/// A signed-out reader is always outside the room, so the patch's own
/// `public_member_list` setting decides on its own: `everyone` lists members
/// and admins, `admins` lists only the admins and says so once above the list,
/// and `nobody` lists nobody. The counts stay public at every rung — the quilt
/// sizes this patch's tile by them — so the withheld state states the number
/// and says the list is not published. It never says there are no members.
///
/// For the patch's own admin the room is also where its membership is kept
/// (web `PatchSettingsMembers.svelte`): doors to the requests waiting, to
/// inviting somebody, to the followers and to the people banned, and on
/// each row but their own the patch's way of removing somebody — on the
/// swipe and the long press, as Mail and Contacts keep a row's acts. Where
/// the members vote, that is Propose removal; where an admin decides, or
/// the patch decides at its meetings, it is Remove and Ban (web v0.37.0).
/// Beside them are the role changes the web's control makes: Promote to
/// admin where the patch's rules let an admin make one, and Make member on
/// an admin's row.
struct PatchMemberList: View {
    @EnvironmentObject private var session: QuiltSession
    let quilt: Quilt
    let slug: String
    var close: (() -> Void)? = nil
    @State private var roster = MemberRoster()
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    /// The admin's counts: the queue, the invitations out, and the people
    /// banned. Followers are the roster's own count.
    @State private var pendingCount = 0
    @State private var invitedCount = 0
    @State private var bannedCount = 0
    /// Remove or Ban waiting on its confirmation.
    @State private var confirming: MemberActOn?
    /// The ban sheet, open on whom, and the ban it handed back, waiting for
    /// the sheet to go before it is confirmed.
    @State private var banning: PatchMember?
    @State private var chosenBan: MemberActOn?
    /// A removal proposal being written about whom.
    @State private var proposing: PatchMember?
    /// A role change waiting on its confirmation.
    @State private var changing: PendingRole?
    /// A member whose title is being written.
    @State private var titling: PatchMember?
    /// The patch's rules, which say whether a promotion made here would be
    /// honoured. Read only for the patch's admin.
    @State private var overview: GovernanceOverview?
    @State private var outcome: AdminOutcome?
    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }
    private var onSessionQuilt: Bool { quilt.url == session.quilt.url }
    private var standing: Standing? { onSessionQuilt ? session.standing(for: slug) : nil }
    private var runs: Bool { PatchAdmin.runs(standing) }
    var body: some View {
        List {
            // One Group so every section's rows take the card surface: the
            // modifier does not reach them from the List itself.
            Group {
            if runs { adminSection }
            if let outcome { Section { AdminOutcomeLine(outcome: outcome, id: "membersOutcome") } }
            if loaded && !roster.withheld {
                Section {
                    ForEach(roster.members) { member in
                        memberRow(member)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) { removalActs(member); roleActs(member) }
                            .contextMenu { labelActs(member); roleActs(member); removalActs(member) }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 3) {
                        // The counts are the server's, never the loaded
                        // array's: the listing is paged, and counting what
                        // arrived would report the page size as the patch's
                        // size. On a patch where somebody has hidden their
                        // membership the count sits above a shorter list on
                        // purpose.
                        Text(roster.countLine).font(Font.pw.footnoteSemibold)
                        if roster.adminsOnly {
                            // Said once, above the list: three rows under a
                            // count of forty otherwise reads as a bug.
                            Text("Only this patch’s admins are listed publicly.").font(Font.pw.caption)
                        }
                    }
                    .foregroundStyle(Color.pwTextMuted).textCase(nil)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } footer: {
                    if runs, let note = PatchAdmin.removalNote(rules: overview?.rules, membershipPolicy: overview?.membershipPolicy) {
                        Text(note).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("membersRemovalNote")
                    }
                }
                if let cursor = roster.cursor, !cursor.isEmpty {
                    Button("Load more") { Task { await load(after: cursor) } }
                        .font(Font.pw.subheadlineMedium).inkAction("arrow.down.circle").disabled(loading)
                }
            }
            if loading { ProgressView("Loading members…") }
            if let error {
                Section {
                    Text(error).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                    Button("Try again") { Task { await load() } }
                        .font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                }
            }
            Section {
                // Joining and following live in the patch's own head, where
                // the counts they change are. An admin keeps the membership
                // here, all but its roles, which are the website's.
                WebsiteOnlyNote(text: runs ? RoleChange.note(overview) : "Following and joining are on this patch’s own page.")
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("membersRoleNote")
            }
            }.listRows()
        }
        .groundedList()
        .navigationTitle(roster.title).navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .overlay {
            if loaded && !loading && error == nil && (roster.withheld || roster.members.isEmpty) {
                ContentUnavailableView {
                    Label(roster.emptyTitle, systemImage: roster.withheld ? "eye.slash" : "person.2")
                } description: {
                    VStack(spacing: 6) {
                        Text(roster.emptyMessage).font(Font.pw.body)
                        if roster.withheld { Text(roster.countLine).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted) }
                    }
                }
            }
        }
        .confirmationDialog("Are you sure?",
                            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { asked in
            Button(asked.act.title, role: .destructive) { Task { await perform(asked.act, on: asked.member) } }
                .accessibilityIdentifier("confirmAct")
            Button("Cancel", role: .cancel) {}
        } message: { asked in
            Text(asked.act.consequence(for: asked.member))
        }
        .quiltSheet(item: $banning, onDismiss: { confirming = chosenBan; chosenBan = nil }) { member in
            BanSheet(name: member.name) { until in chosenBan = MemberActOn(act: .ban(until: until), member: member) }
        }
        .quiltSheet(item: $proposing) { member in
            ProposalFormSheet(slug: slug, rules: overview?.rules, seats: overview?.seats ?? [],
                              nextContestOpens: overview?.nextContestOpens, isPatchAdmin: runs,
                              removalTarget: member.userId) { _ in
                // The proposal is the Governance room's; what this room
                // shows changes only with a ban placed meanwhile, which the
                // form has already announced.
            }
        }
        .quiltSheet(item: $titling) { member in
            MemberTitleSheet(member: member) { title in
                Task { await relabel(member, done: title.isEmpty ? "Title removed" : "Title saved") { try await session.api.setMemberTitle(slug: slug, userId: $0, title) } }
            }
        }
        .confirmationDialog("Are you sure?",
                            isPresented: Binding(get: { changing != nil }, set: { if !$0 { changing = nil } }),
                            titleVisibility: .visible, presenting: changing) { asked in
            Button(asked.change.title) { Task { await change(asked.member, asked.change) } }
                .accessibilityIdentifier("confirmRole")
            Button("Cancel", role: .cancel) {}
        } message: { asked in
            Text(asked.change.consequence(asked.member.name, isMe: asked.member.userId == session.me?.id))
        }
        .task { if !loaded { await load() } }
        .refreshable { await load() }
        // A request answered, an invitation sent or somebody reinstated from
        // a room pushed over this one: the roster and the counts read again.
        .onChange(of: session.adminRevision) { _, _ in Task { await load() } }
    }

    @ViewBuilder private func memberRow(_ member: PatchMember) -> some View {
        // Somebody with a username opens their profile; a row without one
        // stays a name.
        if let handle = People.door(member.username) {
            NavigationLink { PersonProfile(quilt: quilt, username: handle, close: close) } label: {
                PersonRow(name: member.name, initial: member.initial, avatar: member.avatar, role: member.role, detail: member.aside)
            }
            .accessibilityIdentifier("memberRow")
        } else {
            PersonRow(name: member.name, initial: member.initial, avatar: member.avatar, role: member.role, detail: member.aside)
                .accessibilityIdentifier("memberRow")
        }
    }

    /// The patch's way of removing somebody, where this reader may: never
    /// their own row, and nothing until the rules are read. Not destructive
    /// roles, which would have the list animate the row away before the
    /// confirmation has been answered.
    @ViewBuilder private func removalActs(_ member: PatchMember) -> some View {
        if runs, let rules = overview?.rules {
            let handle = member.username ?? member.id
            let me = session.me?.id
            if PatchAdmin.removalByVote(rules) {
                if PatchAdmin.mayRemove(member, me: me) {
                    Button { proposing = member } label: { Label("Propose removal", systemImage: "person.fill.xmark") }
                        .tint(.red)
                        .accessibilityIdentifier("memberProposeRemoval-\(handle)")
                }
            } else {
                if PatchAdmin.mayBan(member, me: me) {
                    Button { banning = member } label: { Label("Ban", systemImage: "nosign") }
                        .tint(.red)
                        .accessibilityIdentifier("memberBan-\(handle)")
                }
                if PatchAdmin.mayRemove(member, me: me) {
                    Button { confirming = MemberActOn(act: .remove, member: member) } label: { Label("Remove", systemImage: "person.fill.xmark") }
                        .tint(.orange)
                        .accessibilityIdentifier("memberRemove-\(handle)")
                }
            }
        }
    }

    /// A title, which is a word and never a power, and clearing a name
    /// somebody chose. Offered only where the quilt sent the fields.
    @ViewBuilder private func labelActs(_ member: PatchMember) -> some View {
        if runs, member.title != nil, member.titleDeclined != true {
            Button { titling = member } label: {
                Label((member.title ?? "").isEmpty ? "Add a title" : "Change title", systemImage: "tag")
            }
            .accessibilityIdentifier("memberTitle-\(member.username ?? member.id)")
        }
        if runs, member.patchName?.isEmpty == false, member.userId != session.me?.id {
            Button {
                Task { await relabel(member, done: "Name reset. They’ve been told.") { try await session.api.clearMemberName(slug: slug, userId: $0) } }
            } label: { Label("Reset name here", systemImage: "person.text.rectangle") }
        }
    }
    private func relabel(_ member: PatchMember, done: String, _ work: (String) async throws -> Void) async {
        guard let userId = member.userId else { return }
        outcome = nil
        do {
            try await work(userId)
            outcome = AdminOutcome(text: done)
            UIAccessibility.post(notification: .announcement, argument: done)
            await load()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: "Failed to save"), refused: true)
        }
    }

    /// Promote to admin, or Make member, where the patch's rules make the
    /// change one the quilt will honour.
    @ViewBuilder private func roleActs(_ member: PatchMember) -> some View {
        ForEach(RoleChange.offered(member, runs: runs, rules: overview?.rules)) { change in
            Button { changing = PendingRole(member: member, change: change) } label: {
                Label(change.title, systemImage: change.symbol)
            }
            .tint(Color.pwAccent)
            .accessibilityIdentifier("memberRole-\(change.rawValue)-\(member.username ?? member.id)")
        }
    }

    /// The new role at once, the old one back with the quilt's sentence on a
    /// refusal — "cannot demote the last admin" among them. Demoting
    /// yourself reads the index again, because the doors here are yours no
    /// longer.
    private func change(_ member: PatchMember, _ change: RoleChange) async {
        guard let userId = member.userId, let index = roster.members.firstIndex(of: member) else { return }
        withAnimation { roster.members[index] = member.withRole(change.role) }
        outcome = nil
        do {
            try await session.api.changeRole(slug: slug, userId: userId, change)
            outcome = AdminOutcome(text: RoleChange.done)
            UIAccessibility.post(notification: .announcement, argument: RoleChange.done)
            if userId == session.me?.id { await session.refreshMemberships() }
            session.adminChanged()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            if let now = roster.members.firstIndex(where: { $0.id == member.id }) {
                withAnimation { roster.members[now] = member }
            }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: RoleChange.failed), refused: true)
        }
    }

    /// The rooms an admin keeps, each with its count.
    private var adminSection: some View {
        Section {
            NavigationLink { JoinRequestsView(slug: slug, close: close) } label: {
                adminDoor("Pending requests", symbol: "person.crop.circle.badge.questionmark", count: pendingCount)
            }
            .accessibilityIdentifier("membersRequests")
            NavigationLink { InviteMembersView(slug: slug, close: close) } label: {
                adminDoor("Invite a member", symbol: "envelope", count: invitedCount, unit: "invited")
            }
            .accessibilityIdentifier("membersInvite")
            // Followers are invited and banned from their own room: the
            // roster here is members and admins.
            NavigationLink { FollowersView(slug: slug, close: close) } label: {
                adminDoor("Followers", symbol: "heart", count: roster.followerCount)
            }
            .accessibilityIdentifier("membersFollowers")
            if bannedCount > 0 {
                NavigationLink { RemovedMembersView(slug: slug, close: close) } label: {
                    adminDoor("Banned", symbol: "nosign", count: bannedCount)
                }
                .accessibilityIdentifier("membersBanned")
            }
        }
    }

    private func adminDoor(_ title: String, symbol: String, count: Int, unit: String? = nil) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
                .frame(width: 22).accessibilityHidden(true)
            Text(title).font(Font.pw.body).foregroundStyle(Color.pwText)
            Spacer(minLength: 8)
            if count > 0 {
                Text(unit.map { "\(count) \($0)" } ?? String(count))
                    .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
            }
        }
    }

    /// Off the roster at once, back with the quilt's sentence on a refusal —
    /// "cannot remove the last admin" among them, and the vote's sentence
    /// where the patch's rules changed since they were read, which reads
    /// the rules again so the row offers what the patch now does.
    private func perform(_ act: PatchAdmin.MemberAct, on member: PatchMember) async {
        // By id: the row may have been read again while a sheet was open.
        guard let userId = member.userId, let index = roster.members.firstIndex(where: { $0.id == member.id }) else { return }
        withAnimation { roster.members.remove(at: index); roster.memberCount = max(0, roster.memberCount - 1) }
        outcome = nil
        do {
            try await session.api.setMember(slug: slug, userId: userId, act)
            // A removal is not a ban, and is listed nowhere.
            if case .ban = act { bannedCount += 1 }
            outcome = AdminOutcome(text: act.done)
            UIAccessibility.post(notification: .announcement, argument: act.done)
            session.adminChanged()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            withAnimation { roster.members.insert(member, at: min(index, roster.members.count)); roster.memberCount += 1 }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: act.failed), refused: true)
            if let fresh: GovernanceOverview = try? await api.get("nodes/\(slug)/governance/overview") { overview = fresh }
        }
    }
    private func load(after: String? = nil) async {
        guard !loading else { return }
        loading = true; error = nil
        defer { loading = false; loaded = true }
        do {
            let page: MemberPage = try await api.get("nodes/\(slug)/members", query: query(after: after))
            if after == nil { roster = MemberRoster(page: page, inRoom: Noticeboard.inRoom(standing)) } else { roster.append(page) }
            if after == nil && runs {
                invitedCount = page.invited?.count ?? 0
                async let pending = try? api.memberTotal(slug: slug, status: "pending")
                async let banned = try? api.bannedTotal(slug: slug)
                async let rules: GovernanceOverview? = try? api.get("nodes/\(slug)/governance/overview")
                let (p, b, o) = await (pending, banned, rules)
                pendingCount = p ?? pendingCount
                bannedCount = b ?? bannedCount
                overview = o ?? overview
            }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
    private func query(after: String?) -> [URLQueryItem] {
        var items = [URLQueryItem(name: "limit", value: "50")]
        if let after, !after.isEmpty { items.append(URLQueryItem(name: "after", value: after)) }
        return items
    }
}

/// Remove or Ban waiting to be confirmed: which, on whom.
struct MemberActOn: Identifiable {
    let act: PatchAdmin.MemberAct
    let member: PatchMember
    var id: String { member.id }
}

/// A role change waiting to be confirmed: on whom, and which.
private struct PendingRole: Identifiable {
    let member: PatchMember
    let change: RoleChange
    var id: String { member.id + change.rawValue }
}
