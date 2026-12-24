// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// A patch can be joined by a link (web ADR 2026-12-10; `InviteDialog.svelte`,
// `PatchInvite.svelte`, `invitations.js`). Two halves: what an admin makes
// and takes back, on the invite screen beside the username field, and the
// page a link opens. A link admits nobody by itself: the person presses Join.

/// `GET nodes/{slug}/invites`, and the answer to every write beside it.
struct PatchInvites: Decodable, Equatable {
    struct Person: Decodable, Hashable {
        let username: String?
        let displayName: String?
        var name: String? { [displayName, username].compactMap { $0 }.first { !$0.isEmpty } }
    }
    struct Link: Decodable, Hashable {
        let path: String
        let expiresAt: String?
        let useCount: Int?
        /// "On until Jan 3, 2027. 2 people have joined by it."
        var note: String {
            let n = useCount ?? 0
            let joined = n == 0 ? "Nobody has joined by it yet." : n == 1 ? "1 person has joined by it." : "\(n) people have joined by it."
            guard let day = ProfileDate.day(expiresAt) else { return joined }
            return "On until \(day). \(joined)"
        }
    }
    struct Email: Decodable, Identifiable, Hashable {
        let id: String
        let email: String
        let sentAt: String?
        let invitedBy: Person?
        var note: String {
            "Emailed" + (invitedBy?.name.map { " by \($0)" } ?? "") + (ProfileDate.day(sentAt).map { ", \($0)" } ?? "")
        }
    }
    let link: Link?
    let emails: [Email]?
    let emailEnabled: Bool?

    static let lifetimes = [1, 7, 30]
    static func lifetimeLabel(_ days: Int) -> String { days == 1 ? "1 day" : "\(days) days" }
    static let mostEmails = 10

    /// One per line, or split by commas, semicolons or spaces, as a list
    /// pasted from a mail app arrives. Lowercased, each sent once.
    static func addresses(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.lowercased()
            .components(separatedBy: CharacterSet(charactersIn: ",;").union(.whitespacesAndNewlines))
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The token of `https://<this quilt>/join/<token>`, or nil.
    static func token(_ text: String, quiltHost: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed),
              url.host()?.lowercased() == quiltHost.lowercased() else { return nil }
        let parts = url.path().split(separator: "/").map(String.init)
        guard parts.count == 2, parts[0] == "join" else { return nil }
        return parts[1].removingPercentEncoding ?? parts[1]
    }
}

/// `GET patch-invites/{token}`: what the link's page says. It spends nothing.
struct PatchInvitation: Decodable {
    struct Node: Decodable {
        let slug: String
        let name: String
        let memberCount: Int?
        let publicMemberList: String?
        let movedTo: String?
    }
    let invitedBy: String?
    let node: Node
    /// `member`, `banned`, or empty.
    let viewerStanding: String?

    /// The join sheet's sentence about where a member is listed (web ADR
    /// 2026-12-07).
    static func listingNote(_ setting: String?) -> String {
        switch setting {
        case "everyone": return "On your profile and on this patch’s public member list."
        case "admins": return "On your profile. This patch publishes only its admins."
        case "nobody": return "On your profile. This patch does not publish its member list."
        default: return "On your profile."
        }
    }
    func opening(quilt: String) -> String {
        let count = node.memberCount ?? 0
        return ((invitedBy ?? "").isEmpty ? "" : "\(invitedBy!) invited you. ")
            + "\(node.name) is a patch on \(quilt) with \(count == 1 ? "1 member" : "\(count) members")."
    }
}

private struct DaysBody: Encodable { let days: Int }
private struct EmailsBody: Encodable { let emails: [String] }
private struct AcceptBody: Encodable { let visible: Bool }
struct InviteAccepted: Decodable { let slug: String?; let alreadyMember: Bool? }

extension PatchworkAPI {
    func patchInvites(slug: String) async throws -> PatchInvites { try await get("nodes/\(slug)/invites") }
    func makeInviteLink(slug: String, days: Int) async throws -> PatchInvites { try await put("nodes/\(slug)/invite-link", body: DaysBody(days: days)) }
    func endInviteLink(slug: String) async throws -> PatchInvites { try await delete("nodes/\(slug)/invite-link", body: NoBody()) }
    func emailInvites(slug: String, _ emails: [String]) async throws -> PatchInvites {
        try await post("nodes/\(slug)/invite-emails", body: EmailsBody(emails: emails))
    }
    func rescindEmailInvite(slug: String, id: String) async throws -> PatchInvites {
        try await delete("nodes/\(slug)/invite-emails/\(id)", body: NoBody())
    }
    private func escaped(_ token: String) -> String {
        token.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? token
    }
    func patchInvitation(_ token: String) async throws -> PatchInvitation { try await get("patch-invites/\(escaped(token))") }
    func acceptPatchInvitation(_ token: String, visible: Bool) async throws -> InviteAccepted {
        try await post("patch-invites/\(escaped(token))/accept", body: AcceptBody(visible: visible))
    }
}

// MARK: - The admin's side

/// The invite link and the emailed invitations, as sections of the invite
/// screen. A quilt too old to have them answers 404 and they are not drawn.
struct PatchInviteSections: View {
    let slug: String
    let patchName: String
    @EnvironmentObject private var session: QuiltSession
    @State private var invites: PatchInvites?
    @State private var missing = false
    @State private var days = 7
    @State private var emails = ""
    @State private var busy = false
    @State private var outcome: AdminOutcome?
    @State private var confirming: Confirming?
    private enum Confirming: Identifiable, Hashable {
        case newLink, endLink, rescind(PatchInvites.Email)
        var id: Self { self }
        var title: String {
            switch self {
            case .newLink: return "Make a new link"
            case .endLink: return "Turn link off"
            case .rescind: return "Rescind"
            }
        }
        var consequence: String {
            switch self {
            case .newLink: return "A new link turns this one off. Anyone who has the old link will need the new one."
            case .endLink: return "The link stops working at once. People who joined by it stay."
            case .rescind(let row): return "The link sent to \(row.email) stops working."
            }
        }
    }
    private var addresses: [String] { PatchInvites.addresses(emails) }

    var body: some View {
        if !missing {
            linkSection
            if invites?.emailEnabled == true { emailSection }
            if let rows = invites?.emails, !rows.isEmpty { sentSection(rows) }
        }
    }

    private var linkSection: some View {
        Section {
            if let link = invites?.link {
                let url = session.api.webURL(link.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
                ShareLink(item: url) { Label("Share the invite link", systemImage: "square.and.arrow.up").font(Font.pw.body) }
                    .accessibilityIdentifier("inviteLinkShare")
                Button { UIPasteboard.general.url = url; outcome = AdminOutcome(text: "Link copied") } label: {
                    Label("Copy link", systemImage: "doc.on.doc").font(Font.pw.body).foregroundStyle(Color.pwText)
                }
                lifetime
                Button("Make a new link") { confirming = .newLink }.font(Font.pw.body).foregroundStyle(Color.pwText)
                Button("Turn link off", role: .destructive) { confirming = .endLink }.font(Font.pw.body)
                    .accessibilityIdentifier("inviteLinkEnd")
            } else if invites != nil {
                lifetime
                Button { run { try await session.api.makeInviteLink(slug: slug, days: days) } } label: {
                    Text("Make a link").font(Font.pw.bodyBold).inkAction("link")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("inviteLinkMake")
            } else {
                // Here rather than on the Section, which has no life of its own.
                ProgressView().task { await load() }
            }
            if let outcome { AdminOutcomeLine(outcome: outcome, id: "inviteLinkOutcome") }
        } header: {
            Text("Invite link").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
        } footer: {
            Text("Anyone with the link can join \(patchName) as a member, without waiting for approval, until it ends or you turn it off."
                 + (invites?.link.map { " \($0.note)" } ?? ""))
                .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
        }
        .disabled(busy)
        .confirmationDialog("Are you sure?", isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                            titleVisibility: .visible, presenting: confirming) { asked in
            Button(asked.title, role: asked == .newLink ? nil : .destructive) { perform(asked) }
                .accessibilityIdentifier("confirmAct")
            Button("Cancel", role: .cancel) {}
        } message: { Text($0.consequence) }
    }
    private var lifetime: some View {
        Picker(invites?.link == nil ? "The link lasts" : "A new link lasts", selection: $days) {
            ForEach(PatchInvites.lifetimes, id: \.self) { Text(PatchInvites.lifetimeLabel($0)).tag($0) }
        }
        .font(Font.pw.body).tint(Color.pwText)
        .accessibilityIdentifier("inviteLinkDays")
    }

    private var emailSection: some View {
        Section {
            TextField("Email addresses, one per line", text: $emails, axis: .vertical)
                .lineLimit(2...6)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("inviteEmails")
            if addresses.count > PatchInvites.mostEmails {
                Text("At most \(PatchInvites.mostEmails) addresses at a time.").font(Font.pw.footnote).foregroundStyle(Color.pwText)
            }
            Button {
                run(done: addresses.count == 1 ? "Invitation sent" : "Invitations sent") {
                    let answer = try await session.api.emailInvites(slug: slug, addresses)
                    emails = ""
                    return answer
                }
            } label: {
                Text(addresses.count > 1 ? "Send \(addresses.count) invitations" : "Send invitation").font(Font.pw.bodyBold).inkAction("paperplane")
            }
            .buttonStyle(.plain)
            .disabled(addresses.isEmpty || addresses.count > PatchInvites.mostEmails)
            .accessibilityIdentifier("inviteEmailsSend")
        } header: {
            Text("By email").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
        } footer: {
            Text("Each address gets its own link that works once and lasts 7 days. The message says who invited them and to which patch, and nothing else.")
                .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
        }
        .disabled(busy)
    }

    private func sentSection(_ rows: [PatchInvites.Email]) -> some View {
        Section {
            ForEach(rows) { row in
                ActsRow {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: row.email).font(Font.pw.body).foregroundStyle(Color.pwText)
                        Text(row.note).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { confirming = .rescind(row) } label: {
                        Text("Rescind").font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget()
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Rescind the invitation to \(row.email)")
                }
            }
        } header: {
            Text("Invited by email").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted).textCase(nil)
        }
        .disabled(busy)
    }

    private func perform(_ asked: Confirming) {
        switch asked {
        case .newLink: run { try await session.api.makeInviteLink(slug: slug, days: days) }
        case .endLink: run(done: "Link turned off") { try await session.api.endInviteLink(slug: slug) }
        case .rescind(let row): run(done: "Invitation rescinded") { try await session.api.rescindEmailInvite(slug: slug, id: row.id) }
        }
    }
    private func load() async {
        do { invites = try await session.api.patchInvites(slug: slug) }
        catch APIError.unauthenticated { session.signedOut() }
        catch { if !Task.isCancelled { missing = true } }
    }
    private func run(done: String? = nil, _ work: @escaping () async throws -> PatchInvites) {
        guard !busy else { return }
        busy = true
        outcome = nil
        Task {
            defer { busy = false }
            do {
                invites = try await work()
                if let done {
                    outcome = AdminOutcome(text: done)
                    UIAccessibility.post(notification: .announcement, argument: done)
                }
            } catch {
                if case APIError.unauthenticated = error { session.signedOut() }
                outcome = AdminOutcome(text: ProposalDetailView.sentence(error, fallback: "That didn’t go through"), refused: true)
            }
        }
    }
}

// MARK: - The page a link opens

struct PatchInviteSheet: View {
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    /// Empty until a link has been pasted.
    @State private var token: String
    @State private var pasted = ""
    @State private var invitation: PatchInvitation?
    @State private var gone = false
    @State private var failure: String?
    @State private var listed = true
    @State private var joining = false
    @State private var signingIn = false
    init(token: String = "") { _token = State(initialValue: token) }
    private var quilt: String { session.instance?.name ?? session.quilt.name }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.pwGround.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.disabled(joining) } }
        }
        // Read again once somebody signs in: the answer carries their standing.
        .task(id: "\(token)|\(session.me?.id ?? "")") { if !token.isEmpty { await load() } }
        .signInGate($signingIn)
        .interactiveDismissDisabled(joining)
    }

    @ViewBuilder private var content: some View {
        if token.isEmpty {
            heading("Join with a link")
            Text("Paste the invite link a patch’s admin gave you.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
            TextField(text: $pasted, prompt: Text(verbatim: "https://\(session.quilt.url.host() ?? "")/join/…")) { Text("Invite link") }
                .keyboardType(.URL).textContentType(.URL)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .submitLabel(.go).onSubmit(read)
                .fieldStyle()
                .accessibilityIdentifier("joinLink")
            refusal
            primary("Continue", enabled: !pasted.trimmingCharacters(in: .whitespaces).isEmpty, act: read)
        } else if gone {
            heading("This invite link no longer works")
            Text("It has ended, been turned off, or already been used. Ask whoever sent it for a new one.")
                .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                .accessibilityIdentifier("joinGone")
        } else if let invitation {
            landing(invitation)
        } else if failure != nil {
            refusal
            Button("Try again") { Task { await load() } }.font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private func landing(_ invitation: PatchInvitation) -> some View {
        let node = invitation.node
        heading("You’re invited to join \(node.name)")
        Text(invitation.opening(quilt: quilt)).font(Font.pw.body).foregroundStyle(Color.pwText)
            .fixedSize(horizontal: false, vertical: true)
        if let moved = node.movedTo, !moved.isEmpty {
            Text("This patch has moved to \(URL(string: moved)?.host() ?? moved), and takes new members there.")
                .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
        } else if invitation.viewerStanding == "member" {
            Text("You’re already a member.").font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
            primary("Go to \(node.name)", enabled: true) { land(node.slug, note: nil) }
        } else if invitation.viewerStanding == "banned" {
            Text("You’re banned from this patch, so this link can’t be used with your account.")
                .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
        } else if session.me != nil {
            Toggle(isOn: $listed) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("List me publicly as a member").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                    Text("\(PatchInvitation.listingNote(node.publicMemberList)) Its admins and members see you either way.")
                        .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                }
            }
            .tint(Color.pwAccent)
            .accessibilityIdentifier("joinListed")
            refusal
            primary("Join \(node.name)", enabled: true) { Task { await join() } }
            Text("Nothing happens unless you press Join.").font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
        } else {
            Text("Sign in or make an account first. You’ll come back here to join.")
                .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
            primary("Sign in", enabled: true) { signingIn = true }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(Font.pw.displayTitle2).foregroundStyle(Color.pwText)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
    @ViewBuilder private var refusal: some View {
        if let failure {
            Label { Text(failure).font(Font.pw.footnote) } icon: { Image(systemName: "exclamationmark.circle").font(Font.pw.footnote) }
                .foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("joinError")
        }
    }
    private func primary(_ title: String, enabled: Bool, act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Group { if joining { ProgressView() } else { Text(title).font(Font.pw.headline) } }
                .frame(maxWidth: .infinity, minHeight: 28)
                .foregroundStyle(enabled && !joining ? Color.pwOnAccent : Color.pwTextMuted)
        }
        .buttonStyle(.borderedProminent).tint(Color.pwAccent).controlSize(.large)
        .disabled(!enabled || joining)
        .accessibilityIdentifier("joinPrimary")
    }

    private func read() {
        failure = nil
        if let found = PatchInvites.token(pasted, quiltHost: session.quilt.url.host() ?? "") { token = found }
        else { failure = "That isn’t a link to join a patch on \(quilt). It looks like https://…/join/…" }
    }
    private func load() async {
        failure = nil
        do { invitation = try await session.api.patchInvitation(token); gone = false }
        catch let error as APIError where error.httpStatus == 404 { gone = true }
        catch { if !Task.isCancelled { failure = "This didn’t load." } }
    }
    private func join() async {
        guard !joining, let node = invitation?.node else { return }
        joining = true
        failure = nil
        defer { joining = false }
        do {
            let answer = try await session.api.acceptPatchInvitation(token, visible: listed)
            await session.refreshMemberships()
            land(answer.slug ?? node.slug, note: answer.alreadyMember == true ? nil : "You joined \(node.name)")
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch let error as APIError where error.httpStatus == 404 {
            gone = true
        } catch {
            failure = sentenceCased(ProposalDetailView.sentence(error, fallback: "Could not join"))
        }
    }
    private func land(_ slug: String, note: String?) {
        if let note { session.arrival = ArrivalNote(slug: slug, text: note) }
        session.dock(afterSheet: slug)
        dismiss()
    }
}
