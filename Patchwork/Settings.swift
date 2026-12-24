// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// Account settings, drilled the way the web's settings are on a phone (web
// PR #363): one level on screen at a time — an index of sections, each
// opening its own page, one way back — with the rare sections last, and
// deletion last of all, on its own page, in red.

// MARK: - What a save sends, as a value

/// The body of `PATCH auth/me`: only the fields being saved. Every property
/// is optional and the synthesised encoding leaves a nil one out entirely,
/// which is what the server reads as "leave this alone" — a field sent empty
/// would be a field cleared.
struct AccountChanges: Encodable, Equatable {
    var displayName: String?
    var bio: String?
    var links: [PatchLink]?
    var startOnMyQuilt: Bool?
    var hideAmendedLinings: Bool?
    var hideAiWork: Bool?
}

/// The Profile page's fields, held apart from the account until Save.
struct ProfileDraft: Equatable {
    /// One link being edited. The id is the row's, not the link's, so two
    /// empty rows are still two rows.
    struct Row: Identifiable, Equatable {
        let id: UUID
        var label: String
        var url: String
        init(id: UUID = UUID(), label: String = "", url: String = "") { self.id = id; self.label = label; self.url = url }
    }
    var displayName: String
    var bio: String
    var links: [Row]

    init(user: User) {
        displayName = user.displayName ?? ""
        bio = user.bio ?? ""
        links = (user.links ?? []).map { Row(label: $0.label, url: $0.url) }
    }

    /// The links as they are saved: trimmed, and a row with no address left
    /// out — a label with nowhere to go is not a link (the web drops it too).
    static func cleaned(_ rows: [Row]) -> [PatchLink] {
        rows.map { PatchLink(url: $0.url.trimmingCharacters(in: .whitespacesAndNewlines),
                             label: $0.label.trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.url.isEmpty }
    }

    /// What Save sends: each field only if it differs from what the account
    /// already says, or nothing at all. Sending the untouched ones as well
    /// would race another device's edit to the same account for no reason.
    func changes(from user: User) -> AccountChanges? {
        var changes = AccountChanges()
        let name = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name != (user.displayName ?? "") { changes.displayName = name }
        let about = bio.trimmingCharacters(in: .whitespacesAndNewlines)
        if about != (user.bio ?? "") { changes.bio = about }
        let saved = Self.cleaned(links)
        if saved != (user.links ?? []) { changes.links = saved }
        return changes == AccountChanges() ? nil : changes
    }
}

/// One signed-in session, from `GET auth/sessions` (web `SessionInfo`).
struct AccountSession: Decodable, Identifiable, Equatable {
    let id: String
    /// A coarse device label the server derives from the user agent.
    let label: String?
    let createdAt: String?
    let lastUsedAt: String?
    let current: Bool?
    var isCurrent: Bool { current == true }
}

/// The two ways the server writes a session's times — an RFC 3339 instant,
/// or SQLite's own `YYYY-MM-DD HH:MM:SS` in UTC — read into one date.
enum AccountDate {
    static func parse(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if let date = PatchworkEvent.parseDate(value) { return date }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm:ss.SSS"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }
    /// "Active 3h ago · Signed in 12 Sep 2026", with whichever half is known.
    static func sessionLine(_ session: AccountSession, now: Date = Date()) -> String {
        var parts: [String] = []
        if let used = parse(session.lastUsedAt) {
            let iso = ISO8601DateFormatter().string(from: used)
            let ago = NotificationTime.ago(iso, now: now)
            if !ago.isEmpty { parts.append(ago == "just now" ? "Active just now" : "Active \(ago)") }
        }
        if let created = parse(session.createdAt) {
            parts.append("Signed in \(created.formatted(date: .abbreviated, time: .omitted))")
        }
        return parts.joined(separator: " · ")
    }
}

/// What deletion answers with, and what a refusal of it means.
struct DeletionAnswer: Decodable { let status: String? }

extension PatchworkAPI {
    /// `PATCH auth/me` with only the fields being saved; the answer is the user.
    @discardableResult func updateAccount(_ changes: AccountChanges) async throws -> User {
        let response: SignInResponse = try await patch("auth/me", body: changes)
        guard let user = response.user else { throw APIError.response }
        return user
    }
    func sessions() async throws -> [AccountSession] { try await get("auth/sessions") }
    func revokeOtherSessions() async throws { try await postVoid("auth/sessions/revoke-others") }
    func revokeSession(_ id: String) async throws { try await deleteVoid("auth/sessions/\(id)") }
    /// `DELETE users/me`, confirmed by the username typed out. Step-up gated
    /// on the server; the caller wraps it in a `StepUpGate`.
    func deleteAccount(confirmUsername: String) async throws -> DeletionAnswer {
        try await delete("users/me", body: ["confirm_username": confirmUsername])
    }
}

// MARK: - The sheet

/// How the reader left Settings, acted on by whoever presented it once the
/// sheet has gone: docking a patch or saying goodbye both need the quilt
/// underneath, and a sheet cannot present over a sheet that is leaving.
enum SettingsExit: Equatable {
    /// The account is gone; the cookie already is.
    case deleted
    /// The Confirm sheet's "sign out, then back in with a code".
    case signOut
    /// A patch named in a refusal: dock it on the quilt.
    case dock(String)
}

struct SettingsSheet: View {
    let onExit: (SettingsExit) -> Void
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SettingsIndex(onExit: onExit)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        // Signed out from anywhere — a 401 on any page — there are no
        // settings left to show.
        .onChange(of: session.me == nil) { _, gone in if gone { dismiss() } }
        // A patch named on a profile pushed in here (your own, from View
        // public profile) docks on the quilt once the sheet has gone.
        .environment(\.patchDoor) { onExit(.dock($0)) }
    }
}

/// The index: who you are, the sections as rows, and deletion alone at the foot.
struct SettingsIndex: View {
    let onExit: (SettingsExit) -> Void
    @EnvironmentObject private var session: QuiltSession
    var body: some View {
        List {
            Group {
                if let me = session.me {
                    Section {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(me.title).font(Font.pw.headline).foregroundStyle(Color.pwText)
                            Text("\(me.handle) on \(session.instance?.name ?? session.quilt.name)")
                                .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                    }
                }
                Section {
                    // The web's tabs, in the web's order — Profile,
                    // Notifications, Security, My Patches — with the two
                    // switches the web keeps on its Profile page beside
                    // Profile, and the rare one last.
                    row("Profile", detail: "Name, bio, links and contact card", symbol: "person.crop.circle", id: "settingsProfile") { ProfileSettings() }
                    row("When you open Patchwork", detail: (session.me?.startOnMyQuilt == true) ? "My Quilt" : "The whole quilt",
                        symbol: "house", id: "settingsLanding") { LandingSettings() }
                    row("Discovery", detail: DiscoverySettings.summary(session.me),
                        symbol: "eye", id: "settingsDiscovery") { DiscoverySettings() }
                    row("Notifications", detail: "What reaches you, and how", symbol: "bell", id: "settingsNotifications") { NotificationPreferencesView() }
                    row("Security", detail: "Recovery codes and devices", symbol: "lock", id: "settingsSecurity") { SecuritySettings(onExit: onExit) }
                    row("My Patches", detail: "Visibility and who can reach you", symbol: "square.grid.2x2", id: "settingsPatches") { MyPatchesSettings(onExit: onExit) }
                    row(Blocking.settingsTitle, detail: Blocking.settingsDetail, symbol: "hand.raised", id: "settingsBlocked") { BlockedPeopleSettings() }
                    row("Your data", detail: "Download or take a copy", symbol: "square.and.arrow.down", id: "settingsData") { YourDataSettings() }
                }
                // Last, alone, and red: the one thing on this list that cannot
                // be taken back. It opens a page rather than acting from here.
                Section {
                    NavigationLink { DeleteAccountSettings(onExit: onExit) } label: {
                        Label("Delete account", systemImage: "trash")
                            .font(Font.pw.body)
                            .foregroundStyle(Color.pwDestructive)
                    }
                    .accessibilityIdentifier("settingsDelete")
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row<Destination: View>(_ title: String, detail: String, symbol: String, id: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink(destination: destination) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Font.pw.body).foregroundStyle(Color.pwText)
                    Text(detail).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(Color.pwTextMuted)
            }
            .padding(.vertical, 2)
        }
        .accessibilityIdentifier(id)
    }
}

// MARK: - Parts every page uses

func settingsHeading(_ text: String) -> some View {
    Text(text).font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
}

func settingsFootnote(_ text: String) -> some View {
    Text(text).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted).textCase(nil)
}

/// A refusal's sentence starts where a sentence starts: the server writes
/// them lowercase for the web to place mid-toast.
func sentenceCased(_ text: String) -> String {
    guard let first = text.first else { return text }
    return first.uppercased() + text.dropFirst()
}

/// A patch's or a profile's link address, checked as far as its scheme
/// before it is sent (web v0.40.0's `normalizeLinkURL`). The server adds
/// `https://` to an address typed without one and refuses any other scheme,
/// so a `mailto:` or `javascript:` address is answered here, in the
/// server's own words, without a round trip. Everything else goes to the
/// server, which stays the authority.
enum LinkAddress {
    static let refusal = "That doesn't look like a link. It should start with https://"

    static func problem(_ raw: String) -> String? {
        let link = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty, let colon = link.firstIndex(of: ":") else { return nil }
        let scheme = link[..<colon]
        // A scheme is a letter and then letters, digits, `+`, `.` or `-`.
        guard let first = scheme.unicodeScalars.first, CharacterSet.letters.contains(first), first.isASCII,
              scheme.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "+.-".unicodeScalars.contains($0)) })
        else { return nil }
        // "localhost:8080" reads as a scheme too, and is a host and a port.
        if link.range(of: "^[A-Za-z0-9.-]+:[0-9]+(/|$)", options: .regularExpression) != nil { return nil }
        return ["http", "https"].contains(scheme.lowercased()) ? nil : refusal
    }
}

// MARK: - Profile

struct ProfileSettings: View {
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.openURL) private var openURL
    @State private var draft: ProfileDraft?
    @State private var saving = false
    @State private var failure: String?
    @State private var saved = false
    @State private var cardCount: Int?

    private var cardLine: String {
        switch cardCount {
        case nil: return "The ways you can be reached"
        case 0?: return "Nothing on your card yet"
        case 1?: return "1 item"
        case let count?: return "\(count) items"
        }
    }

    private var changes: AccountChanges? {
        guard let draft, let me = session.me else { return nil }
        return draft.changes(from: me)
    }

    var body: some View {
        List {
            Group {
                if let me = session.me {
                    Section {
                        HStack {
                            Text(me.handle).font(Font.pw.body).foregroundStyle(Color.pwText)
                            Spacer(minLength: 0)
                        }
                        // The profile as anybody else on this quilt reads it,
                        // natively: what Save just changed is what it shows.
                        NavigationLink {
                            PersonProfile(quilt: session.quilt, username: me.username)
                        } label: {
                            Text("View public profile").font(Font.pw.body)
                        }
                        .accessibilityIdentifier("profilePublicLink")
                    } header: {
                        settingsHeading("Username")
                    } footer: {
                        settingsFootnote("Your username can’t be changed. Your public profile shows your name, bio, links and the memberships you keep visible.")
                    }
                }
                if draft != nil {
                    Section {
                        TextField("How you want to be listed", text: binding(\.displayName))
                            .textContentType(.name)
                            .accessibilityIdentifier("profileDisplayName")
                    } header: { settingsHeading("Display name") }
                    Section {
                        TextField("A line or two about you", text: binding(\.bio), axis: .vertical)
                            .lineLimit(3...8)
                            .accessibilityIdentifier("profileBio")
                    } header: { settingsHeading("Bio") }
                    Section {
                        ForEach(Array((draft?.links ?? []).enumerated()), id: \.element.id) { index, row in
                            VStack(alignment: .leading, spacing: 8) {
                                TextField("Label", text: linkBinding(row.id, \.label))
                                    .accessibilityIdentifier("profileLinkLabel")
                                TextField(text: linkBinding(row.id, \.url), prompt: Text(verbatim: "https://…")) { Text("Address") }
                                    .keyboardType(.URL)
                                    .textContentType(.URL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .accessibilityIdentifier("profileLinkURL")
                                // Below the link it removes, not squeezed beside it.
                                Button { draft?.links.removeAll { $0.id == row.id } } label: {
                                    Text("Remove link").font(Font.pw.footnote).inkAction("minus.circle")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove link \(index + 1)")
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in draft?.links.remove(atOffsets: offsets) }
                        Button { draft?.links.append(ProfileDraft.Row()) } label: {
                            Text("Add link").font(Font.pw.body).inkAction("plus.circle")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("profileAddLink")
                    } header: {
                        settingsHeading("Links")
                    } footer: {
                        settingsFootnote("A link with no address is left out when you save.")
                    }
                }
                // What Save did, under the fields it saved rather than below
                // the card, which Save does not touch.
                if let failure {
                    Section { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
                } else if saved {
                    Section {
                        Label("Saved", systemImage: "checkmark").font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                            .accessibilityIdentifier("profileSaved")
                    }
                }
                // Where the web keeps it: on Profile. Its items save one at a
                // time rather than with this page's Save, so it is a door to
                // a page of its own rather than more fields on this one.
                Section {
                    NavigationLink { ContactCardSettings() } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Contact card").font(Font.pw.body).foregroundStyle(Color.pwText)
                            Text(cardLine).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                        }
                        .padding(.vertical, 2)
                    }
                    .accessibilityIdentifier("profileContactCard")
                } header: {
                    settingsHeading("Contact card")
                } footer: {
                    settingsFootnote("The ways you are willing to be reached. Nothing on it is public; you give each item to a patch in My Patches.")
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Save rides the bar, so the decision is always within reach
            // however long the links run.
            ToolbarItem(placement: .confirmationAction) {
                if saving { ProgressView() } else {
                    Button("Save") { Task { await save() } }
                        .disabled(changes == nil)
                        .accessibilityIdentifier("profileSave")
                }
            }
        }
        .onAppear { if draft == nil, let me = session.me { draft = ProfileDraft(user: me) } }
        .task { if let items = try? await session.api.contactItems() { cardCount = items.count } }
        .onChange(of: draft) { _, _ in saved = false; failure = nil }
    }

    private func binding(_ key: WritableKeyPath<ProfileDraft, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: key] ?? "" }, set: { draft?[keyPath: key] = $0 })
    }

    private func linkBinding(_ id: UUID, _ key: WritableKeyPath<ProfileDraft.Row, String>) -> Binding<String> {
        Binding(
            get: { draft?.links.first { $0.id == id }?[keyPath: key] ?? "" },
            set: { value in
                guard let index = draft?.links.firstIndex(where: { $0.id == id }) else { return }
                draft?.links[index][keyPath: key] = value
            }
        )
    }

    private func save() async {
        guard let changes else { return }
        if let problem = draft?.links.lazy.compactMap({ LinkAddress.problem($0.url) }).first {
            failure = problem
            return
        }
        saving = true
        failure = nil
        defer { saving = false }
        do {
            try await session.api.updateAccount(changes)
            // Read the account back rather than trusting the draft: the menu,
            // the index and this page then all say what the quilt now holds.
            await session.refreshAccount()
            if let me = session.me { draft = ProfileDraft(user: me) }
            saved = true
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            // The server writes its refusals lower case ("that doesn't look
            // like a link…"), for the web to place mid-toast.
            failure = sentenceCased(SignInModel.sentence(error))
        }
    }
}

// MARK: - The switches

/// One switch saved the moment it moves, the way the web saves it: a single
/// toggle does not need a Save button. A refusal puts it back. A section
/// rather than a page, so one page can hold two, each with its own footer.
private struct AccountSwitch: View {
    let title: String
    let heading: String
    let footer: String
    let identifier: String
    let read: (User) -> Bool
    let changes: (Bool) -> AccountChanges
    var after: (() async -> Void)? = nil
    @EnvironmentObject private var session: QuiltSession
    @State private var on = false
    @State private var saving = false
    @State private var failure: String?

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { on }, set: { value in on = value; Task { await save(value) } })) {
                Text(title).font(Font.pw.body)
            }
            .tint(Color.pwAccent)
            .disabled(saving)
            .accessibilityIdentifier(identifier)
            if let failure { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
        } header: {
            settingsHeading(heading)
        } footer: {
            settingsFootnote(footer)
        }
        .onAppear { on = session.me.map(read) ?? false }
    }

    private func save(_ value: Bool) async {
        saving = true
        failure = nil
        defer { saving = false }
        do {
            try await session.api.updateAccount(changes(value))
            await session.refreshAccount()
            await after?()
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            on = !value
            failure = SignInModel.sentence(error)
        }
    }
}

/// Web ADR 035: the preference fires once, at a cold launch, and never
/// re-asserts — so moving it here changes the next launch, not this one.
struct LandingSettings: View {
    var body: some View {
        List {
            Group {
                AccountSwitch(
                    title: "Start on My Quilt",
                    heading: "When you open Patchwork",
                    footer: "Patchwork opens on the whole quilt. Switch this on to start on My Quilt instead, from the next time the app opens. You can still switch lens whenever you like.",
                    identifier: "startOnMyQuilt",
                    read: { $0.startOnMyQuilt == true },
                    changes: { AccountChanges(startOnMyQuilt: $0) }
                )
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("When you open Patchwork")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Web ADR 037's personal filter, and web ADR 2026-10-20's for declared AI
/// work beside it. The server applies both to the tree, so the quilt is
/// read again once one is saved; the whole tree too, since Discover and
/// search read it even while My Quilt is on. The AI filter also narrows the
/// event feed, so the lists of events read again as well.
struct DiscoverySettings: View {
    @EnvironmentObject private var session: QuiltSession

    /// The index row's line: what is hidden, or that nothing is.
    static func summary(_ user: User?) -> String {
        switch (user?.hideAmendedLinings == true, user?.hideAiWork == true) {
        case (true, true): return "Hiding amended linings and AI work"
        case (true, false): return "Hiding amended linings"
        case (false, true): return "Hiding AI work"
        case (false, false): return "Showing every patch"
        }
    }

    var body: some View {
        List {
            Group {
                AccountSwitch(
                    title: "Hide patches with amended linings",
                    heading: "Discovery",
                    footer: "Keeps patches that changed the shared community standards out of your quilt, search, map and event feed. Direct links still work. If this quilt already hides them for everyone, this can only hide more, never less.",
                    identifier: "hideAmendedLinings",
                    read: { $0.hideAmendedLinings == true },
                    changes: { AccountChanges(hideAmendedLinings: $0) },
                    after: { await session.loadTree(refreshingWhole: true) }
                )
                // The server's filter (`hideAIWork`) skips `scope=my`, and
                // the event feed keeps a patch the reader belongs to or
                // follows: the filter protects browsing, not taking part.
                AccountSwitch(
                    title: "Hide patches whose work relies on AI",
                    heading: "AI work",
                    footer: "Keeps patches whose admins say their work relies heavily on AI out of your quilt, search, map and event feed. My Quilt still shows the patches you belong to or follow, and so does the event feed. Direct links still work.",
                    identifier: "hideAiWork",
                    read: { $0.hideAiWork == true },
                    changes: { AccountChanges(hideAiWork: $0) },
                    after: {
                        await session.loadTree(refreshingWhole: true)
                        session.eventsChanged()
                    }
                )
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Discovery")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Security

struct SecuritySettings: View {
    let onExit: (SettingsExit) -> Void
    @EnvironmentObject private var session: QuiltSession
    /// Changing a passkey or the codes on a sign-in older than the quilt's
    /// fresh window asks for a proof first (web v0.45.0).
    @StateObject private var gate = StepUpGate()
    @State private var sessions: [AccountSession]?
    @State private var failure: String?
    @State private var confirmOthers = false
    @State private var busy = false

    var body: some View {
        List {
            Group {
                RecoveryCodesSection(api: session.api, onSignOut: { onExit(.signOut) }, gate: gate)
                Section {
                    if let sessions {
                        ForEach(sessions) { row in sessionRow(row) }
                        if sessions.contains(where: { !$0.isCurrent }) {
                            Button(role: .destructive) { confirmOthers = true } label: {
                                Text("Sign out other devices").font(Font.pw.body)
                                    .frame(maxWidth: .infinity, alignment: .leading).tapTarget()
                            }
                            .disabled(busy)
                            .accessibilityIdentifier("sessionsSignOutOthers")
                            .confirmationDialog("Sign out every other device?", isPresented: $confirmOthers, titleVisibility: .visible) {
                                Button("Sign out other devices", role: .destructive) { Task { await signOutOthers() } }
                                Button("Cancel", role: .cancel) {}
                            } message: {
                                Text("This device stays signed in.")
                            }
                        }
                    } else if failure == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    if let failure { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
                } header: {
                    settingsHeading("Signed-in devices")
                } footer: {
                    settingsFootnote("Where you’re signed in to this quilt. Sign out any you don’t recognise.")
                }
                PasskeysSection(gate: gate, onSignOut: { onExit(.signOut) })
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Security")
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadSessions() }
        .refreshable { await loadSessions() }
        .stepUpSheet(gate, api: session.api)
    }

    private func sessionRow(_ row: AccountSession) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // The device and its times are one element, at least 44pt
            // tall: the row's swipe action makes VoiceOver treat its words
            // as something to act on, and the times line alone was 17pt.
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(row.label?.isEmpty == false ? row.label! : "Unknown device").font(Font.pw.body).foregroundStyle(Color.pwText)
                    if row.isCurrent {
                        Text("This device")
                            .font(Font.pw.caption2Semibold).foregroundStyle(Color.pwTextMuted)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .overlay(Capsule().strokeBorder(Color.pwBorder, lineWidth: 1))
                    }
                }
                let line = AccountDate.sessionLine(row)
                if !line.isEmpty { Text(line).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted) }
            }
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(row.isCurrent ? "sessionThisDevice" : "sessionRow")
            // This one is signing out *here*: that is the account menu's job,
            // not a row's.
            if !row.isCurrent {
                Button { Task { await revoke(row) } } label: {
                    // The word alone: in this row any glyph beside it stood
                    // apart to VoiceOver as a small element of its own.
                    Text("Sign out")
                        .font(Font.pw.footnote).foregroundStyle(Color.pwText).underline()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tapTarget()
                }
                .buttonStyle(.borderless)
                .disabled(busy)
                .accessibilityIdentifier("sessionSignOut")
            }
        }
        .padding(.vertical, 2)
        .swipeActions {
            if !row.isCurrent {
                Button(role: .destructive) { Task { await revoke(row) } } label: { Label("Sign out", systemImage: "xmark") }
            }
        }
    }

    private func loadSessions() async {
        do { sessions = try await session.api.sessions(); failure = nil }
        catch APIError.unauthenticated { session.signedOut() }
        catch { failure = SignInModel.sentence(error) }
    }

    private func revoke(_ row: AccountSession) async {
        busy = true
        defer { busy = false }
        do {
            try await session.api.revokeSession(row.id)
            sessions?.removeAll { $0.id == row.id }
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            failure = SignInModel.sentence(error)
        }
    }

    private func signOutOthers() async {
        busy = true
        defer { busy = false }
        do {
            try await session.api.revokeOtherSessions()
            sessions = sessions?.filter(\.isCurrent)
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            failure = SignInModel.sentence(error)
        }
    }
}

// MARK: - Your data

/// One of the files the quilt hands a person about themselves, fetched and
/// passed to the share sheet. Settings' Your data and a suspended account's
/// page both take the personal export, and take it the same way.
@MainActor final class FileTaker: ObservableObject {
    struct Taken: Identifiable {
        let url: URL
        var id: String { url.absoluteString }
    }
    @Published var file: Taken?
    /// The path on its way, so its row can wear the spinner.
    @Published private(set) var fetching: String?
    @Published var failure: String?

    /// Fetched into a folder of its own under the app's temporary directory,
    /// named as the quilt named it, and handed to the share sheet — Save to
    /// Files is the download, and anything else the reader wants is one
    /// more choice on the same sheet.
    func take(_ path: String, fallback: String, from session: QuiltSession) async {
        guard fetching == nil else { return }
        fetching = path
        failure = nil
        defer { fetching = nil }
        do {
            let download = try await session.api.download(path)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(download.filename ?? fallback)
            try download.data.write(to: url, options: .atomic)
            file = Taken(url: url)
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            failure = SignInModel.sentence(error)
        }
    }
}

struct YourDataSettings: View {
    @EnvironmentObject private var session: QuiltSession
    @StateObject private var taker = FileTaker()

    var body: some View {
        List {
            Group {
                Section {
                    Text("One file with everything this quilt holds about you: your profile, memberships, what you wrote and your settings. Nothing anyone else wrote, and nothing that could sign you in.")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                    take("Download my data", path: "users/me/export", fallback: "patchwork-my-data.json", id: "dataExport")
                } header: { settingsHeading("Download my data") }
                Section {
                    Text("A copy of this quilt as you can see it, in the format a new Patchwork reads, so a community can start again elsewhere without waiting for an admin. No email addresses, contact cards or noticeboards.")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                    take("Take a copy", path: "users/me/seamrip", fallback: "patchwork-member-seamrip.zip", id: "dataSeamrip")
                } header: { settingsHeading("Member seamrip") }
                if let failure = taker.failure {
                    Section { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
                }
            }
            .listRows()
        }
        .groundedList()
        .navigationTitle("Your data")
        .navigationBarTitleDisplayMode(.inline)
        .quiltSheet(item: $taker.file) { file in ActivitySheet(url: file.url).ignoresSafeArea() }
    }

    private func take(_ title: String, path: String, fallback: String, id: String) -> some View {
        TakeFileRow(title: title, path: path, fallback: fallback, id: id, taker: taker)
    }
}

/// A row that fetches one file and hands it on: the words, and the share
/// glyph or, while it is on its way, a spinner.
struct TakeFileRow: View {
    let title: String
    let path: String
    let fallback: String
    let id: String
    @ObservedObject var taker: FileTaker
    @EnvironmentObject private var session: QuiltSession
    var body: some View {
        Button { Task { await taker.take(path, fallback: fallback, from: session) } } label: {
            HStack(spacing: 8) {
                Text(title).font(Font.pw.body).foregroundStyle(Color.pwText)
                Spacer(minLength: 0)
                if taker.fetching == path { ProgressView() } else {
                    Image(systemName: "square.and.arrow.up").foregroundStyle(Color.pwTextMuted)
                }
            }
        }
        .disabled(taker.fetching != nil)
        .accessibilityIdentifier(id)
    }
}

// MARK: - Delete account

/// Web ADR 086: erase the person, keep the acts. Its own page, reached last,
/// with what goes and what stays said before the field that confirms it.
struct DeleteAccountSettings: View {
    let onExit: (SettingsExit) -> Void
    @EnvironmentObject private var session: QuiltSession
    @StateObject private var gate = StepUpGate()
    @State private var typed = ""
    @State private var asking = false
    @State private var deleting = false
    @State private var failure: String?
    @State private var blockers: [Refusal.PatchRef] = []

    /// The account holder's, suspended or not: a suspended account still
    /// deletes itself from its one page.
    private var username: String { session.accountHolder?.username ?? "" }
    private var suspended: Bool { session.suspendedAccount != nil }
    private var matches: Bool { !username.isEmpty && typed == username }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("This happens at once and cannot be undone.")
                    .font(Font.pw.headline).foregroundStyle(Color.pwText)
                paragraph("Erased", "your name, email address, bio, links and contact card; every membership you hold; your notifications; your sessions and recovery codes.")
                paragraph("Kept", "your votes, proposals and posts, shown as “Deleted account” with no name and no link. A record that loses a voter is not a record.")
                paragraph("Retired", "your username. Nobody can register \(username.isEmpty ? "it" : "@" + username) again, so links meant for you never reach somebody else.")
                Text("Copies that already went to other servers, or out in an export you took before today, are beyond this quilt’s reach.")
                    .font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                if !blockers.isEmpty { blockerList }
                Divider().padding(.vertical, 4)
                VStack(alignment: .leading, spacing: 8) {
                    (Text("Type your username to confirm: ").font(Font.pw.subheadline) + Text(verbatim: username).font(Font.pw.subheadlineSemibold))
                        .foregroundStyle(Color.pwText)
                    TextField(text: $typed, prompt: Text(verbatim: username)) { Text("Username") }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .fieldStyle()
                        .accessibilityIdentifier("deleteConfirmField")
                        .onChange(of: typed) { _, _ in failure = nil }
                }
                if let failure {
                    Label { Text(failure).font(Font.pw.footnote) } icon: {
                        Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
                    }
                    .foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("deleteError")
                }
                Button(role: .destructive) { asking = true } label: {
                    Group {
                        if deleting { ProgressView().tint(Color.pwOnAccent) } else { Text("Delete my account").font(Font.pw.headline) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .foregroundStyle(matches ? Color.pwOnAccent : Color.pwTextMuted)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.pwDestructive)
                .controlSize(.large)
                .disabled(!matches || deleting)
                .accessibilityIdentifier("deleteAccount")
                .confirmationDialog("Delete your account?", isPresented: $asking, titleVisibility: .visible) {
                    Button("Delete my account", role: .destructive) { Task { await delete() } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("You will be signed out, and this cannot be undone.")
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.pwGround.ignoresSafeArea())
        .navigationTitle("Delete account")
        .navigationBarTitleDisplayMode(.inline)
        .stepUpSheet(gate, api: session.api, suspended: suspended)
    }

    private func paragraph(_ lead: String, _ rest: String) -> some View {
        // Each run carries its own face: `.bold()` on a run with no font of
        // its own falls back to the system's, a size smaller than the rest.
        (Text(lead + ": ").font(Font.pw.bodyBold) + Text(rest).font(Font.pw.body))
            .foregroundStyle(Color.pwText)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The patches in the way.
    @ViewBuilder private var blockerList: some View {
        if suspended {
            // A suspended account cannot hand a patch on, so it is told who
            // can (web `Suspended`), and is offered no door it cannot use.
            Text("You're the only admin of \(blockers.map(\.name).joined(separator: ", ")). Ask the stewards to hand it on first.")
                .font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("deleteSoleAdmin")
                .cardSurface()
        } else {
            handOnList
        }
    }

    /// Each a door to the patch itself, where the handover happens.
    private var handOnList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hand these patches to somebody else first — you are their only admin.")
                .font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                .accessibilityIdentifier("deleteSoleAdmin")
            ForEach(blockers, id: \.slug) { patch in
                Button { onExit(.dock(patch.slug)) } label: {
                    Text(patch.name).font(Font.pw.body)
                }
                .buttonStyle(.plain)
                .inkRow()
                .frame(minHeight: 44)
                .accessibilityIdentifier("deleteBlocker")
            }
            Text("Name a successor, promote another admin, or hold an election, then come back.")
                .font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
        }
        .cardSurface()
    }

    private func delete() async {
        deleting = true
        failure = nil
        blockers = []
        defer { deleting = false }
        let confirm = typed
        do {
            _ = try await gate.run { try await session.api.deleteAccount(confirmUsername: confirm) }
            // The server cleared its cookie; forget this quilt's copy too.
            // Signing the session out waits for the sheet to go (see
            // `SettingsExit`), so the Dashboard is not pulled out from under it.
            session.api.clearSession()
            onExit(.deleted)
        } catch is StepUpGate.SignOutRequested {
            onExit(.signOut)
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch let error as APIError {
            switch error.code {
            case "sole_admin":
                if case .refused(let refusal, _) = error { blockers = refusal.patches ?? [] }
                if blockers.isEmpty { failure = sentenceCased(error.errorDescription ?? "") }
            case "last_instance_admin":
                failure = sentenceCased(error.errorDescription ?? "")
            case let code? where StepUp.refusalCodes.contains(code):
                // Confirmed, and still asked: say so rather than loop.
                failure = "The quilt still asked for confirmation. Try again in a moment."
            default:
                failure = sentenceCased(SignInModel.sentence(error))
            }
        } catch {
            failure = SignInModel.sentence(error)
        }
    }
}

// MARK: - Passkeys

/// The web's Security passkeys list, where this app may use passkeys at all:
/// the person's passkeys for this quilt, Add a passkey, rename and remove.
/// On any other quilt, one plain line instead of a list — a button that
/// cannot work would be a promise the app cannot keep (web ADR 2026-09-20).
struct PasskeysSection: View {
    let gate: StepUpGate
    let onSignOut: () -> Void
    @EnvironmentObject private var session: QuiltSession
    @State private var passkeys: [PasskeyCredential]?
    @State private var failure: String?
    @State private var busy = false
    @State private var removing: PasskeyCredential?
    @State private var renaming: PasskeyCredential?
    @State private var newName = ""

    private var supported: Bool { PasskeyDomains.supports(session.quilt.url) }

    var body: some View {
        Section {
            if supported {
                if let passkeys {
                    ForEach(passkeys) { passkey in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(passkey.title).font(Font.pw.body).foregroundStyle(Color.pwText)
                            if let added = passkey.createdAt.flatMap(ISO8601DateFormatter().date(from:)) {
                                Text("Added \(added.formatted(date: .abbreviated, time: .omitted))")
                                    .font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                            }
                        }
                        .padding(.vertical, 2)
                        .contextMenu {
                            Button { newName = passkey.title; renaming = passkey } label: { Label("Rename", systemImage: "pencil") }
                            Button(role: .destructive) { removing = passkey } label: { Label("Remove", systemImage: "trash") }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { removing = passkey }
                            Button("Rename") { newName = passkey.title; renaming = passkey }
                        }
                        .accessibilityIdentifier("passkeyRow")
                    }
                } else if failure == nil {
                    ProgressView().frame(maxWidth: .infinity)
                }
                Button { Task { await add() } } label: {
                    Text("Add a passkey").font(Font.pw.body).inkAction("person.badge.key")
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("passkeyAdd")
                if let failure { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
            } else {
                Text("This app can use passkeys only on quilts it is set up with, and \(session.quilt.url.host() ?? "this quilt") isn’t one yet. Signing in by emailed code works everywhere, and a recovery code confirms anything a passkey would.")
                    .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                    .accessibilityIdentifier("passkeysNote")
            }
        } header: {
            settingsHeading("Passkeys")
        } footer: {
            if supported {
                settingsFootnote("Sign in and confirm with Face ID or Touch ID instead of an emailed code. A second passkey on another device keeps you in if you lose this one.")
            }
        }
        .task { if supported { await load() } }
        .confirmationDialog("Remove this passkey?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { passkey in
            Button("Remove passkey", role: .destructive) { Task { await remove(passkey) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("It stops working for this quilt, and every other device signed in here is signed out.")
        }
        .alert("Rename passkey", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { passkey in
            TextField("Name", text: $newName)
            Button("Save") { Task { await rename(passkey) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func load() async {
        do { passkeys = try await session.api.passkeys(); failure = nil }
        catch { failure = SignInModel.sentence(error) }
    }

    private func add() async {
        busy = true
        defer { busy = false }
        do {
            try await gate.run { try await session.api.addPasskey() }
            await load()
        } catch is StepUpGate.SignOutRequested {
            onSignOut()
        } catch {
            if let sentence = Passkeys.sentence(error, for: .enroll) { failure = sentence }
        }
    }

    private func rename(_ passkey: PasskeyCredential) async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        do { try await session.api.renamePasskey(passkey.id, to: name); await load() }
        catch { failure = SignInModel.sentence(error) }
    }

    private func remove(_ passkey: PasskeyCredential) async {
        do { try await gate.run { try await session.api.removePasskey(passkey.id) }; await load() }
        catch is StepUpGate.SignOutRequested { onSignOut() }
        catch { failure = SignInModel.sentence(error) }
    }
}
