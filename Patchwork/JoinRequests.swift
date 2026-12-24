// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// The three membership rooms a patch's admin keeps (web
// `PatchSettingsMembers.svelte`): the requests to join, the invitations,
// and the people removed. Each act is drawn as done the moment it is
// confirmed and put back, with the server's own sentence, if the quilt
// refuses it — the web waits and toasts; a phone row that sits there while
// the network decides reads as a tap that missed.

/// What the last act came to, said in a line at the head of the screen in
/// place of the web's toast.
struct AdminOutcome: Equatable {
    let text: String
    var refused = false
}

struct AdminOutcomeLine: View {
    let outcome: AdminOutcome
    let id: String
    var body: some View {
        Label {
            Text(outcome.text).font(Font.pw.footnote).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: outcome.refused ? "exclamationmark.circle" : "checkmark.circle").font(Font.pw.footnote)
        }
        .foregroundStyle(outcome.refused ? Color.pwText : Color.pwTextMuted)
        .accessibilityIdentifier(id)
    }
}

/// A person at the head of an admin's row: the avatar, the name as a door to
/// their profile where there is a username to open, and one line under it.
struct AdminPersonHead: View {
    let name: String
    let username: String?
    let avatar: URL?
    var detail: String? = nil
    /// A word worn beside the name — "follows", "invited" — with what it
    /// means for VoiceOver, where the web has a tooltip.
    var pill: AdminPill? = nil
    let open: (String) -> Void
    var body: some View {
        HStack(spacing: 12) {
            AvatarMark(initial: String(name.first ?? "?").uppercased(), avatar: avatar)
            VStack(alignment: .leading, spacing: 2) {
                if let pill {
                    ActsRow(spacing: 6) {
                        PersonName(name: name, username: username, font: Font.pw.body, open: open)
                        pill
                    }
                } else {
                    PersonName(name: name, username: username, font: Font.pw.body, open: open)
                }
                if let detail { Text(detail).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted) }
            }
            Spacer(minLength: 0)
        }
    }
}

/// A small fact beside a person's name, in the pill the web draws.
struct AdminPill: View {
    let text: String
    var hint: String? = nil
    let id: String
    var body: some View {
        Text(text)
            .font(Font.pw.caption2Semibold).foregroundStyle(Color.pwTextMuted)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(Color.pwBorder, lineWidth: 1))
            .accessibilityHint(hint ?? "")
            .accessibilityIdentifier(id)
    }
}

/// Things that sit side by side — a person and the act beside them, or two
/// acts — until the text is at the accessibility sizes, where on one line
/// they broke the name and the acts' words mid-word; then one under the
/// other.
struct ActsRow<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var textSize
    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: spacing))
        layout { content }
    }
}

/// A confirmation waiting to be answered: the act, on whom.
struct PendingAct: Identifiable {
    let act: PatchAdmin.MemberAct
    let member: PatchMember
    var id: String { member.id }
}

extension View {
    /// The web's two-tap `ConfirmAction` as the platform's own question:
    /// "Are you sure?", the act's own word, and what it does that the button
    /// cannot say.
    func confirmingAct(_ pending: Binding<PendingAct?>, perform: @escaping (PendingAct) -> Void) -> some View {
        confirmationDialog("Are you sure?",
                           isPresented: Binding(get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
                           titleVisibility: .visible, presenting: pending.wrappedValue) { asked in
            Button(asked.act.title, role: asked.act.destructive ? .destructive : nil) { perform(asked) }
                .accessibilityIdentifier("confirmAct")
            Button("Cancel", role: .cancel) {}
        } message: { asked in
            Text(asked.act.consequence(for: asked.member))
        }
    }
}

// MARK: - Requests to join

/// The pending queue, oldest request first, paged by the server's cursor.
///
/// Gated here as well as at every door: the server answers a non-admin's
/// `status=pending` with the active list rather than a refusal, so a screen
/// that trusted its caller would draw members as requests.
struct JoinRequestsView: View {
    @EnvironmentObject private var session: QuiltSession
    let slug: String
    var close: (() -> Void)? = nil

    @State private var requests: [PatchMember] = []
    @State private var total = 0
    @State private var cursor = ""
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var outcome: AdminOutcome?
    @State private var confirming: PendingAct?
    @State private var person: String?

    private var runs: Bool { PatchAdmin.runs(session.standing(for: slug)) }
    private var name: String { session.memberships.first { $0.slug == slug }?.name ?? slug }

    var body: some View {
        List {
            Group {
                if !runs {
                    Section { WebsiteOnlyNote(text: "Only this patch’s admins answer its requests.") }
                } else {
                    if let outcome { Section { AdminOutcomeLine(outcome: outcome, id: "joinRequestsOutcome") } }
                    if !requests.isEmpty {
                        Section {
                            ForEach(requests) { row($0) }
                            if !cursor.isEmpty {
                                Button { Task { await load(after: cursor) } } label: {
                                    Text("Load more").font(Font.pw.subheadlineMedium).inkAction("arrow.down.circle")
                                }
                                .buttonStyle(.borderless)
                                .disabled(loading)
                                .accessibilityIdentifier("joinRequestsMore")
                            }
                        } header: {
                            // The server's count of the whole queue, never the
                            // page's: a queue of forty is not the twenty loaded.
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(Font.pw.footnoteSemibold)
                                Text(PatchAdmin.queueCount(total)).font(Font.pw.caption)
                                    .accessibilityIdentifier("joinRequestsCount")
                            }
                            .foregroundStyle(Color.pwTextMuted).textCase(nil)
                        }
                    }
                    if let error {
                        Section {
                            Text(error).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                            Button("Try again") { Task { await load() } }
                                .font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                        }
                    }
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Pending requests").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .overlay {
            if runs && loaded && !loading && error == nil && requests.isEmpty {
                ContentUnavailableView("No pending requests.", systemImage: "person.crop.circle.badge.checkmark")
                    .accessibilityIdentifier("joinRequestsEmpty")
            } else if runs && !loaded {
                ProgressView()
            }
        }
        .confirmingAct($confirming) { asked in Task { await perform(asked.act, on: asked.member) } }
        .personDestination($person, quilt: session.quilt, close: close)
        .task { if !loaded { await load() } }
        .refreshable { await load() }
    }

    private func row(_ member: PatchMember) -> some View {
        // A follower's request sits beside their follow (web v0.37.0). The
        // listing serves no moment of asking, and a follower's `joined_at`
        // is the day they followed, so their row says only that they follow.
        let follows = member.role == "follower"
        return VStack(alignment: .leading, spacing: 8) {
            AdminPersonHead(name: member.name, username: member.username, avatar: member.avatar,
                            detail: follows ? nil : PatchAdmin.asked(member.joinedAt),
                            pill: follows ? AdminPill(text: "follows", hint: PatchAdmin.followsHint,
                                                      id: "joinFollows-\(member.username ?? member.id)") : nil) { person = $0 }
            if let message = PatchAdmin.quoted(member.joinMessage) {
                // The join sheet's intro (web ADR 040), quoted and never
                // editable here.
                Text(message).font(Font.pw.subheadline).italic().foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Their note: \(message)")
                    .accessibilityIdentifier("joinMessage-\(member.username ?? member.id)")
            }
            ActsRow(spacing: 16) {
                // A regular button around a 30pt label: 44pt to press, which
                // a small one is not.
                Button { confirming = PendingAct(act: .approve, member: member) } label: {
                    Text("Approve").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwOnAccent).frame(minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.pwAccent)
                .accessibilityLabel("Approve \(member.name)")
                .accessibilityIdentifier("joinApprove-\(member.username ?? member.id)")
                Button { confirming = PendingAct(act: .reject, member: member) } label: {
                    Text("Reject").font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Reject \(member.name)")
                .accessibilityIdentifier("joinReject-\(member.username ?? member.id)")
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 4)
    }

    private func load(after: String? = nil) async {
        guard runs, !loading else { loaded = true; return }
        loading = true; error = nil
        defer { loading = false; loaded = true }
        do {
            let page = try await session.api.members(slug: slug, status: "pending", after: after)
            let rows = page.items ?? []
            if after == nil { requests = rows } else {
                let known = Set(requests.map(\.id))
                requests += rows.filter { !known.contains($0.id) }
            }
            total = page.memberCount ?? requests.count
            cursor = page.nextCursor ?? ""
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    /// Off the list at once; back where it was, with the quilt's sentence,
    /// if the quilt says no.
    private func perform(_ act: PatchAdmin.MemberAct, on member: PatchMember) async {
        guard let userId = member.userId, let index = requests.firstIndex(of: member) else { return }
        withAnimation { requests.remove(at: index); total = max(0, total - 1) }
        outcome = nil
        do {
            try await session.api.setMember(slug: slug, userId: userId, act)
            outcome = AdminOutcome(text: act.done)
            UIAccessibility.post(notification: .announcement, argument: act.done)
            session.adminChanged()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            withAnimation { requests.insert(member, at: min(index, requests.count)); total += 1 }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: act.failed), refused: true)
        }
    }
}

// MARK: - Inviting

/// "Invite a member" (web ADR 098): one field and the list of who has been
/// asked and has not answered. It is the only way into an invite-only patch.
struct InviteMembersView: View {
    @EnvironmentObject private var session: QuiltSession
    let slug: String
    var close: (() -> Void)? = nil

    @State private var username = ""
    @State private var inviting = false
    @State private var invited: [InvitedPerson] = []
    @State private var loaded = false
    @State private var outcome: AdminOutcome?
    @State private var rescinding: InvitedPerson?
    @State private var person: String?
    @FocusState private var typing: Bool

    private var runs: Bool { PatchAdmin.runs(session.standing(for: slug)) }

    var body: some View {
        List {
            Group {
                if !runs {
                    Section { WebsiteOnlyNote(text: "Only this patch’s admins invite people into it.") }
                } else {
                    Section {
                        // The button goes under the field at the
                        // accessibility sizes, where the two cannot share a
                        // line.
                        ActsRow(spacing: 10) {
                            TextField("Username", text: $username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textContentType(.username)
                                .submitLabel(.send)
                                .focused($typing)
                                .onSubmit { Task { await invite() } }
                                .disabled(inviting)
                                .accessibilityLabel("Username to invite")
                                .accessibilityIdentifier("inviteUsername")
                            Button { Task { await invite() } } label: {
                                if inviting { ProgressView() } else {
                                    Text("Invite").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwOnAccent).frame(minHeight: 30)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.pwAccent)
                            .disabled(inviting || PatchAdmin.inviteBody(username) == nil)
                            .accessibilityIdentifier("inviteSend")
                        }
                    } header: {
                        Text("Invite a member").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
                    } footer: {
                        Text(PatchAdmin.inviteHelp).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    }
                    if let outcome { Section { AdminOutcomeLine(outcome: outcome, id: "inviteOutcome").id(StatusLine.id) } }
                    PatchInviteSections(slug: slug, patchName: session.memberships.first { $0.slug == slug }?.name ?? "this patch")
                    if !invited.isEmpty {
                        Section {
                            ForEach(invited) { row($0) }
                        } header: {
                            Text("Invited").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
                        }
                    }
                }
            }
            .listRows()
        }
        .groundedList()
        .scrollsToStatus(outcome?.text, anchor: nil)
        .navigationTitle("Invite a member").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Are you sure?",
                            isPresented: Binding(get: { rescinding != nil }, set: { if !$0 { rescinding = nil } }),
                            titleVisibility: .visible, presenting: rescinding) { asked in
            Button("Rescind", role: .destructive) { Task { await rescind(asked) } }
                .accessibilityIdentifier("confirmAct")
            Button("Cancel", role: .cancel) {}
        } message: { asked in
            Text("\(asked.name)’s invitation is taken back. They aren’t told.")
        }
        .personDestination($person, quilt: session.quilt, close: close)
        .task { if !loaded { await load() } }
        .refreshable { await load() }
    }

    private func row(_ person: InvitedPerson) -> some View {
        ActsRow {
            AdminPersonHead(name: person.name, username: person.username, avatar: person.avatar,
                            detail: PatchAdmin.invitedLine(person.invitedAt)) { self.person = $0 }
            Button { rescinding = person } label: {
                Text("Rescind").font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Rescind \(person.name)’s invitation")
            .accessibilityIdentifier("inviteRescind-\(person.username ?? person.userId)")
        }
        .padding(.vertical, 2)
    }

    /// The invited list rides on the members listing, for the patch's own
    /// admins; a page of one is enough to read it.
    private func load() async {
        defer { loaded = true }
        guard runs else { return }
        do {
            let page: MemberPage = try await session.api.get("nodes/\(slug)/members", query: [URLQueryItem(name: "limit", value: "1")])
            invited = page.invited ?? []
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {}
    }

    private func invite() async {
        guard !inviting, let body = PatchAdmin.inviteBody(username) else { return }
        inviting = true
        outcome = nil
        defer { inviting = false }
        do {
            try await session.api.invite(slug: slug, body: body)
            username = ""
            outcome = AdminOutcome(text: "Invitation sent")
            UIAccessibility.post(notification: .announcement, argument: "Invitation sent")
            session.adminChanged()
            await load()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: "Could not invite"), refused: true)
        }
    }

    private func rescind(_ person: InvitedPerson) async {
        guard let index = invited.firstIndex(of: person) else { return }
        withAnimation { _ = invited.remove(at: index) }
        outcome = nil
        do {
            try await session.api.rescindInvitation(slug: slug, userId: person.userId)
            outcome = AdminOutcome(text: "Invitation rescinded")
            UIAccessibility.post(notification: .announcement, argument: "Invitation rescinded")
            session.adminChanged()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            withAnimation { invited.insert(person, at: min(index, invited.count)) }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: "Could not rescind invitation"), refused: true)
        }
    }
}

// MARK: - Banned

/// The web's "Banned": everyone this patch has banned, of every role, with
/// Lift ban. Lifting a ban does not make anybody a member again — it lets
/// them back the way anyone joins — so the row leaves this list and joins
/// no other. A ban an admin placed while a removal is voted on lifts back
/// to where they were, and says so.
struct RemovedMembersView: View {
    @EnvironmentObject private var session: QuiltSession
    let slug: String
    var close: (() -> Void)? = nil

    @State private var banned: [PatchMember] = []
    @State private var total = 0
    @State private var cursor = ""
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var outcome: AdminOutcome?
    @State private var confirming: PendingAct?
    @State private var person: String?
    @State private var proposal: String?

    private var runs: Bool { PatchAdmin.runs(session.standing(for: slug)) }

    var body: some View {
        List {
            Group {
                if !runs {
                    Section { WebsiteOnlyNote(text: "Only this patch’s admins see who it has banned.") }
                } else {
                    if let outcome { Section { AdminOutcomeLine(outcome: outcome, id: "bannedOutcome") } }
                    if !banned.isEmpty {
                        Section {
                            ForEach(banned) { row($0) }
                            if !cursor.isEmpty {
                                Button { Task { await load(after: cursor) } } label: {
                                    Text("Load more").font(Font.pw.subheadlineMedium).inkAction("arrow.down.circle")
                                }
                                .buttonStyle(.borderless)
                                .disabled(loading)
                            }
                        } header: {
                            Text("Banned (\(total))").font(Font.pw.footnoteSemibold)
                                .foregroundStyle(Color.pwTextMuted).textCase(nil)
                        }
                    }
                    if let error {
                        Section {
                            Text(error).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                            Button("Try again") { Task { await load() } }
                                .font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                        }
                    }
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Banned").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .overlay {
            if runs && loaded && !loading && error == nil && banned.isEmpty {
                ContentUnavailableView("Nobody is banned.", systemImage: "person.2")
            }
        }
        .confirmingAct($confirming) { asked in Task { await lift(asked.member) } }
        .personDestination($person, quilt: session.quilt, close: close)
        .navigationDestination(item: $proposal) { id in
            ProposalDetailView(quilt: session.quilt, initial: Proposal(id: id, title: ""), close: close)
        }
        .task { if !loaded { await load() } }
        .refreshable { await load() }
    }

    private func row(_ member: PatchMember) -> some View {
        let handle = member.username ?? member.id
        let note = PatchAdmin.banNote(member)
        return ActsRow {
            HStack(spacing: 12) {
                AvatarMark(initial: member.initial, avatar: member.avatar)
                VStack(alignment: .leading, spacing: 2) {
                    PersonName(name: member.name, username: member.username, font: Font.pw.body) { person = $0 }
                    if case .whileVoting(let id) = note {
                        // The vote the ban belongs to, one tap away.
                        Button { proposal = id } label: {
                            Text(note.text).font(Font.pw.caption).inkRow(fills: false)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityHint("Opens the removal proposal.")
                        .accessibilityIdentifier("banNote-\(handle)")
                    } else {
                        Text(note.text).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                            .accessibilityIdentifier("banNote-\(handle)")
                    }
                }
                Spacer(minLength: 0)
            }
            Button { confirming = PendingAct(act: .liftBan, member: member) } label: {
                Text("Lift ban").font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget()
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Lift \(member.name)’s ban")
            .accessibilityIdentifier("liftBan-\(handle)")
        }
        .padding(.vertical, 2)
    }

    private func load(after: String? = nil) async {
        guard runs, !loading else { loaded = true; return }
        loading = true; error = nil
        defer { loading = false; loaded = true }
        do {
            let page = try await session.api.members(slug: slug, status: "banned", after: after)
            let rows = page.items ?? []
            if after == nil { banned = rows } else {
                let known = Set(banned.map(\.id))
                banned += rows.filter { !known.contains($0.id) }
            }
            // Every role is banned here, and followers are counted apart.
            total = page.memberCount.map { $0 + (page.followerCount ?? 0) } ?? banned.count
            cursor = page.nextCursor ?? ""
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func lift(_ member: PatchMember) async {
        guard let userId = member.userId, let index = banned.firstIndex(of: member) else { return }
        withAnimation { banned.remove(at: index); total = max(0, total - 1) }
        outcome = nil
        let act = PatchAdmin.MemberAct.liftBan
        do {
            try await session.api.setMember(slug: slug, userId: userId, act)
            outcome = AdminOutcome(text: act.done)
            UIAccessibility.post(notification: .announcement, argument: act.done)
            session.adminChanged()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            withAnimation { banned.insert(member, at: min(index, banned.count)); total += 1 }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: act.failed), refused: true)
        }
    }
}

// MARK: - Followers

/// A patch's followers, for its admins (web v0.37.0): each with Invite —
/// a follower is invited, never promoted, and the invitation sits beside
/// the follow — and Ban, the one act that reaches a follower, on every
/// template.
struct FollowersView: View {
    @EnvironmentObject private var session: QuiltSession
    let slug: String
    var close: (() -> Void)? = nil

    @State private var followers: [PatchMember] = []
    @State private var invitedIds: Set<String> = []
    @State private var cursor = ""
    @State private var loading = false
    @State private var loaded = false
    @State private var error: String?
    @State private var outcome: AdminOutcome?
    @State private var inviting: String?
    @State private var banning: PatchMember?
    /// The ban the sheet handed back, waiting for its sheet to go.
    @State private var chosenBan: PendingAct?
    @State private var confirming: PendingAct?
    @State private var person: String?

    private var runs: Bool { PatchAdmin.runs(session.standing(for: slug)) }

    var body: some View {
        List {
            Group {
                if !runs {
                    Section { WebsiteOnlyNote(text: "Only this patch’s admins see who follows it.") }
                } else {
                    if let outcome { Section { AdminOutcomeLine(outcome: outcome, id: "followersOutcome") } }
                    if !followers.isEmpty {
                        Section {
                            ForEach(followers) { row($0) }
                            if !cursor.isEmpty {
                                Button { Task { await load(after: cursor) } } label: {
                                    Text("Load more").font(Font.pw.subheadlineMedium).inkAction("arrow.down.circle")
                                }
                                .buttonStyle(.borderless)
                                .disabled(loading)
                            }
                        } footer: {
                            Text("Followers see only this patch’s events and public pages.")
                                .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                        }
                    }
                    if let error {
                        Section {
                            Text(error).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                            Button("Try again") { Task { await load() } }
                                .font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                        }
                    }
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Followers").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .overlay {
            if runs && loaded && !loading && error == nil && followers.isEmpty {
                ContentUnavailableView("No followers yet.", systemImage: "heart")
            } else if runs && !loaded {
                ProgressView()
            }
        }
        .quiltSheet(item: $banning, onDismiss: { confirming = chosenBan; chosenBan = nil }) { member in
            BanSheet(name: member.name) { until in chosenBan = PendingAct(act: .ban(until: until), member: member) }
        }
        .confirmingAct($confirming) { asked in
            if case .ban(let until) = asked.act { Task { await ban(asked.member, until: until) } }
        }
        .personDestination($person, quilt: session.quilt, close: close)
        .task { if !loaded { await load() } }
        .refreshable { await load() }
    }

    private func row(_ member: PatchMember) -> some View {
        let handle = member.username ?? member.id
        let invited = member.userId.map(invitedIds.contains) ?? false
        return VStack(alignment: .leading, spacing: 8) {
            AdminPersonHead(name: member.name, username: member.username, avatar: member.avatar,
                            pill: invited ? AdminPill(text: "invited", id: "followerInvited-\(handle)") : nil) { person = $0 }
            ActsRow(spacing: 16) {
                // Invite only where there is a username to invite by, and
                // only once: an open invitation wears its pill instead.
                if !invited, let username = member.username, !username.isEmpty {
                    Button { Task { await invite(username) } } label: {
                        if inviting == username { ProgressView() } else {
                            Text("Invite").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwOnAccent).frame(minHeight: 30)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.pwAccent)
                    .disabled(inviting != nil)
                    .accessibilityLabel("Invite \(member.name)")
                    .accessibilityIdentifier("followerInvite-\(handle)")
                }
                if PatchAdmin.mayBan(member, me: session.me?.id) {
                    Button { banning = member } label: {
                        Text("Ban").font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget()
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Ban \(member.name)")
                    .accessibilityIdentifier("followerBan-\(handle)")
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("followerRow")
    }

    private func load(after: String? = nil) async {
        guard runs, !loading else { loaded = true; return }
        loading = true; error = nil
        defer { loading = false; loaded = true }
        do {
            let page = try await session.api.followers(slug: slug, after: after)
            let rows = (page.items ?? []).filter { $0.role == "follower" }
            if after == nil { followers = rows } else {
                let known = Set(followers.map(\.id))
                followers += rows.filter { !known.contains($0.id) }
            }
            cursor = page.nextCursor ?? ""
            if after == nil { await loadInvited() }
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    /// Who has an invitation open: the members listing's `invited`, for the
    /// patch's own admins.
    private func loadInvited() async {
        let page: MemberPage? = try? await session.api.get("nodes/\(slug)/members", query: [URLQueryItem(name: "limit", value: "1")])
        if let invited = page?.invited { invitedIds = Set(invited.map(\.userId)) }
    }

    private func invite(_ username: String) async {
        guard inviting == nil else { return }
        inviting = username
        outcome = nil
        defer { inviting = nil }
        do {
            try await session.api.invite(slug: slug, body: PatchAdmin.InviteBody(username: username))
            outcome = AdminOutcome(text: "Invitation sent")
            UIAccessibility.post(notification: .announcement, argument: "Invitation sent")
            session.adminChanged()
            await loadInvited()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: "Could not invite"), refused: true)
        }
    }

    private func ban(_ member: PatchMember, until: Date?) async {
        guard let userId = member.userId, let index = followers.firstIndex(where: { $0.id == member.id }) else { return }
        withAnimation { _ = followers.remove(at: index) }
        outcome = nil
        let act = PatchAdmin.MemberAct.ban(until: until)
        do {
            try await session.api.setMember(slug: slug, userId: userId, act)
            outcome = AdminOutcome(text: act.done)
            UIAccessibility.post(notification: .announcement, argument: act.done)
            session.adminChanged()
        } catch {
            if case APIError.unauthenticated = error { session.signedOut() }
            withAnimation { followers.insert(member, at: min(index, followers.count)) }
            outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: act.failed), refused: true)
        }
    }
}

// MARK: - The ban sheet

/// Banning somebody, with an end or without. A toggle is the platform's way
/// to make a date optional, where the web has a date field left empty: off
/// is a ban with no end; on, a day from tomorrow to the server's ten-year
/// cap. The sheet hands back the choice and closes; the room it was opened
/// from then asks "Are you sure?", as every act there does. (A dialog asked
/// from inside the sheet could not reliably close the sheet behind it.)
struct BanSheet: View {
    let name: String
    let submit: (Date?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var ends = false
    @State private var day: Date

    private let range: ClosedRange<Date>

    init(name: String, now: Date = Date(), submit: @escaping (Date?) -> Void) {
        self.name = name
        self.submit = submit
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let last = calendar.date(byAdding: .day, value: PatchAdmin.maxBanDays, to: today) ?? first
        range = first...last
        _day = State(initialValue: calendar.date(byAdding: .day, value: 30, to: today) ?? first)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle(isOn: $ends) { Text("Ban until").font(Font.pw.body) }
                        .tint(Color.pwAccent)
                        .accessibilityIdentifier("banUntilToggle")
                    if ends {
                        DatePicker("End", selection: $day, in: range, displayedComponents: .date)
                            .datePickerStyle(.compact)
                            .font(Font.pw.body)
                            .accessibilityIdentifier("banUntilDate")
                    } else {
                        Text("No end").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                    }
                }
                .listRows()
            }
            .groundedList()
            .navigationTitle("Ban \(name)").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button(role: .destructive) {
                    submit(ends ? day : nil)
                    dismiss()
                } label: {
                    Text("Ban").font(Font.pw.headline).frame(maxWidth: .infinity, minHeight: 28)
                        .foregroundStyle(.white)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .controlSize(.large)
                .accessibilityIdentifier("banSubmit")
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
