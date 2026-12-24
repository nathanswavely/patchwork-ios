// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// A suspended account signs in to one page (web v0.43.0, ADR 2026-12-12).
// The quilt lets such a session reach a handful of routes and refuses the
// rest, so the app gives this quilt over to the page that uses exactly
// those: what happened and since when, an appeal to the stewards, the
// person's data, deleting the account, and signing out. The other quilts
// the app holds are untouched, so the page can also switch to one of them.

// MARK: - The contract

/// `GET users/me/suspension`: when it began and the person's latest appeal
/// made during it. Both are null for an account that is not suspended.
struct Suspension: Decodable, Equatable {
    var suspendedAt: String? = nil
    var appeal: Appeal? = nil

    /// The person's own appeal, as their page shows it. The stewards answer
    /// it from their feedback queue; a reply they write lands here.
    struct Appeal: Decodable, Equatable {
        var status: String? = nil
        var body: String? = nil
        var reply: String? = nil
        var createdAt: String? = nil
        var updatedAt: String? = nil
        /// Waiting on the stewards. Any other status has been answered.
        var waiting: Bool { status == "pending" }
    }
}

private struct AppealBody: Encodable { let body: String }

extension PatchworkAPI {
    func suspension() async throws -> Suspension { try await get("users/me/suspension") }
    /// `POST users/me/suspension/appeal`, answered 201 with the appeal.
    func appeal(_ body: String) async throws -> Suspension.Appeal {
        try await post("users/me/suspension/appeal", body: AppealBody(body: body.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}

/// What the page says, as values, so it is checked without a window.
enum SuspensionRules {
    /// The server takes an appeal of up to 4000 runes, as it counts them.
    static let appealLimit = 4000

    static func clip(_ text: String) -> String {
        guard text.unicodeScalars.count > appealLimit else { return text }
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: text.unicodeScalars.prefix(appealLimit))
        return String(scalars)
    }

    /// "Since Dec 10, 2026. You can't post…": the date only where there is one.
    static func subtitle(since day: String?) -> String {
        let since = day.map { "Since \($0). " } ?? ""
        return since + "You can't post or see members-only pages until it's lifted."
    }

    /// The stewards' answer, or the web's line for one closed with no words.
    static func reply(_ appeal: Suspension.Appeal) -> String {
        let reply = (appeal.reply ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return reply.isEmpty ? "They read your appeal and closed it." : reply
    }

    static func fieldLabel(answered: Bool) -> String { answered ? "Write again" : "Ask the stewards to reconsider" }
}

// MARK: - The page

/// In place of this quilt's tabs while its account is suspended. Not a sheet
/// over them: the web gives the whole app to this page, so the person reads
/// why instead of meeting refusals, and replacing the tabs is the same thing.
struct SuspendedScreen: View {
    @EnvironmentObject private var session: QuiltSession
    @StateObject private var taker = FileTaker()
    @State private var suspension: Suspension?
    @State private var reading = true
    @State private var text = ""
    @State private var sending = false
    @State private var failure: String?

    private var quiltName: String { session.instance?.name ?? session.quilt.name }
    private var appeal: Suspension.Appeal? { suspension?.appeal }
    private var ready: Bool { !sending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    what
                    Section { appealPart } header: { settingsHeading("Appeal") }
                    Section {
                        TakeFileRow(title: "Download my data", path: "users/me/export", fallback: "patchwork-my-data.json",
                                    id: "suspendedExport", taker: taker)
                        if let failure = taker.failure {
                            Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText)
                        }
                        NavigationLink { DeleteAccountSettings(onExit: leave) } label: {
                            Text("Delete account").font(Font.pw.body).foregroundStyle(Color.pwDestructive)
                        }
                        .accessibilityIdentifier("suspendedDelete")
                        Button { Task { await session.signOut() } } label: {
                            Text("Sign out").font(Font.pw.body).foregroundStyle(Color.pwText)
                        }
                        .accessibilityIdentifier("suspendedSignOut")
                    }
                    // The two documents the web's page links to, opened the
                    // way the quilt's information opens them.
                    Section {
                        NavigationLink { InfoPage.privacy.view } label: { Label(InfoPage.privacy.title, systemImage: InfoPage.privacy.symbol) }
                            .accessibilityIdentifier("suspendedPrivacy")
                        NavigationLink { InfoPage.terms.view } label: { Label(InfoPage.terms.title, systemImage: InfoPage.terms.symbol) }
                            .accessibilityIdentifier("suspendedTerms")
                    }
                }
                .listRows()
            }
            .groundedList()
            .accessibilityIdentifier("suspendedScreen")
            .navigationTitle(quiltName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The one thing the web's page does not have: this app holds
                // several quilts, and a suspension on one closes none of the
                // others.
                ToolbarItem(placement: .topBarTrailing) {
                    Button { session.switching = true } label: { Label("Switch quilt", systemImage: "square.grid.2x2") }
                        .accessibilityIdentifier("suspendedSwitchQuilt")
                }
            }
            .task { await read() }
            .refreshable {
                await session.refreshAccount()
                if session.suspendedAccount != nil { await read() }
            }
            .quiltSheet(item: $taker.file) { file in ActivitySheet(url: file.url).ignoresSafeArea() }
        }
    }

    /// What happened, since when, and to which account. The server keeps no
    /// reason, so none is given.
    private var what: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your account is suspended")
                    .font(Font.pw.title2).foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("suspendedTitle")
                Text(SuspensionRules.subtitle(since: ProfileDate.day(suspension?.suspendedAt ?? session.suspendedAccount?.suspendedAt)))
                    .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("suspendedSubtitle")
                // Somebody with accounts on several quilts needs to see
                // which one this is.
                if let holder = session.suspendedAccount {
                    Text("\(holder.handle) on \(quiltName)")
                        .font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var appealPart: some View {
        if reading {
            ProgressView()
        } else if let appeal, appeal.waiting {
            Text("Your appeal is with the stewards. You'll see their reply here.")
                .font(Font.pw.body).foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("appealWaiting")
        } else {
            if let appeal {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The stewards replied").font(Font.pw.captionSemibold).foregroundStyle(Color.pwTextMuted)
                    Text(SuspensionRules.reply(appeal)).font(Font.pw.body).foregroundStyle(Color.pwText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("appealReply")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(SuspensionRules.fieldLabel(answered: appeal != nil))
                    .font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
                TextField("", text: $text, axis: .vertical)
                    .lineLimit(4...10)
                    .fieldStyle()
                    .accessibilityLabel(SuspensionRules.fieldLabel(answered: appeal != nil))
                    .accessibilityIdentifier("appealField")
                    .onChange(of: text) { _, now in
                        failure = nil
                        let clipped = SuspensionRules.clip(now)
                        if clipped != now { text = clipped }
                    }
                HStack {
                    Spacer(minLength: 0)
                    Button { send() } label: {
                        Text(sending ? "Sending…" : "Send").font(Font.pw.subheadlineSemibold)
                            .foregroundStyle(ready ? Color.pwOnAccent : Color.pwTextMuted)
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.borderedProminent).tint(Color.pwAccent)
                    .disabled(!ready)
                    .accessibilityIdentifier("appealSend")
                }
                if let failure {
                    Label { Text(failure).font(Font.pw.footnote) } icon: {
                        Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
                    }
                    .foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("appealFailure")
                }
            }
            .padding(.vertical, 4)
        }
    }

    /// How the delete page was left: gone, or signing out to come back in.
    private func leave(_ exit: SettingsExit) {
        switch exit {
        case .deleted:
            // The delete page has already let go of the cookie.
            session.signedOut()
            session.farewell = true
        case .signOut:
            Task { await session.signOut() }
        case .dock:
            // Never sent from here: a suspended account is offered no patch.
            break
        }
    }

    /// The page carries on without what it could not read, as the web's
    /// does: no date, and the empty form. An answer with no date means the
    /// suspension has been lifted, so the account is read again.
    private func read() async {
        do {
            let answer = try await session.api.suspension()
            if (answer.suspendedAt ?? "").isEmpty {
                await session.refreshAccount()
                return
            }
            suspension = answer
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            if suspension == nil { suspension = Suspension() }
        }
        reading = false
    }

    private func send() {
        guard ready else { return }
        sending = true
        failure = nil
        let body = text
        Task {
            do {
                let sent = try await session.api.appeal(body)
                suspension = Suspension(suspendedAt: suspension?.suspendedAt, appeal: sent)
                text = ""
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "Could not send it. Try again.")
                // One already waiting: read the page again, which then says so.
                if (error as? APIError)?.httpStatus == 409 { await read() }
            }
            sending = false
        }
    }
}
