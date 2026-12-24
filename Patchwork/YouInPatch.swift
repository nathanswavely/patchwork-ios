// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// What a person controls about themselves in one patch, beside whether the
// membership is public and what contact it can read (`MyPatchDetail`): the
// name they go by there (web ADR 2026-12-08), what the patch may tell them
// (web issue 557), and a title they may hand back (web issue 551). The web
// holds all of it in one sheet, `YouInPatchSheet.svelte`.

/// How much one patch may send this person. It only ever subtracts.
enum NotificationLevel: String, CaseIterable, Identifiable, Codable {
    case everything, important, nothing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .everything: return "Everything"
        case .important: return "Important only"
        case .nothing: return "Nothing"
        }
    }
    var says: String {
        switch self {
        case .everything: return "Everything this patch sends, within your notification preferences."
        case .important: return "Only what matters most: votes decided, deadlines on votes you haven’t cast, and rule changes while votes are open."
        case .nothing: return "Nothing this patch sends to its people."
        }
    }
    static let note = "You’re always told what’s about you alone: answers to your requests, role changes, or being removed. Applies to notifications here and by email."
}

private struct LevelBody: Codable { let level: String }
private struct NameBody: Encodable { let patchName: String }
private struct NameAnswer: Decodable { let patchName: String? }
private struct TitleBody: Encodable { var title: String? = nil; var allowTitle: Bool? = nil }

extension PatchworkAPI {
    func notificationLevel(slug: String) async throws -> NotificationLevel {
        let answer: LevelBody = try await get("nodes/\(slug)/notification-level")
        return NotificationLevel(rawValue: answer.level) ?? .everything
    }
    func setNotificationLevel(slug: String, _ level: NotificationLevel) async throws {
        try await sendVoid("PUT", "nodes/\(slug)/notification-level", body: LevelBody(level: level.rawValue))
    }
    /// `""` goes back to the account's name. The answer is the name as kept.
    func setPatchName(nodeID: String, _ name: String) async throws -> String {
        let answer: NameAnswer = try await patch("users/me/memberships/\(nodeID)", body: NameBody(patchName: name))
        return answer.patchName ?? ""
    }
    /// The holder hands a title back, or lets the admins give one again. No
    /// call here can set one.
    func removeMyTitle(nodeID: String) async throws {
        try await sendVoid("PATCH", "users/me/memberships/\(nodeID)", body: TitleBody(title: ""))
    }
    func allowTitle(nodeID: String) async throws {
        try await sendVoid("PATCH", "users/me/memberships/\(nodeID)", body: TitleBody(allowTitle: true))
    }
    /// An admin's label for a member, `""` to take it off; and the one thing
    /// an admin may do to a name somebody chose, which is clear it.
    func setMemberTitle(slug: String, userId: String, _ title: String) async throws {
        try await sendVoid("PATCH", "nodes/\(slug)/members/\(userId)", body: TitleBody(title: title))
    }
    func clearMemberName(slug: String, userId: String) async throws {
        try await sendVoid("PATCH", "nodes/\(slug)/members/\(userId)", body: NameBody(patchName: ""))
    }
}

/// Three rows, saved the moment one is picked. A quilt too old to keep the
/// setting answers 404, and the section is not drawn.
struct NotificationLevelSection: View {
    let slug: String
    @EnvironmentObject private var session: QuiltSession
    @State private var level: NotificationLevel?
    @State private var missing = false
    @State private var failure: String?

    var body: some View {
        // A row even while loading: an empty Section never runs its task.
        if !missing {
            Section {
                if let level {
                    ForEach(NotificationLevel.allCases) { option in
                        Button { choose(option) } label: {
                            HStack {
                                Text(option.title).font(Font.pw.body).foregroundStyle(Color.pwText)
                                Spacer(minLength: 8)
                                if option == level {
                                    Image(systemName: "checkmark").font(Font.pw.bodyBold).foregroundStyle(Color.pwAccent)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(option == level ? .isSelected : [])
                        .accessibilityIdentifier("level-\(option.rawValue)")
                    }
                    if let failure { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
                } else if let failure {
                    Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText)
                    Button("Try again") { Task { await load() } }.font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                } else {
                    ProgressView().task { await load() }
                }
            } header: {
                settingsHeading("Notifications")
            } footer: {
                settingsFootnote("\((level ?? .everything).says) \(NotificationLevel.note)")
            }
        }
    }

    private func load() async {
        failure = nil
        do { level = try await session.api.notificationLevel(slug: slug) }
        catch APIError.unauthenticated { session.signedOut() }
        catch let error as APIError where error.httpStatus == 404 { missing = true }
        catch { if !Task.isCancelled { failure = "Could not load your setting for this patch." } }
    }
    private func choose(_ next: NotificationLevel) {
        guard let before = level, next != before else { return }
        level = next
        failure = nil
        Task {
            do { try await session.api.setNotificationLevel(slug: slug, next) }
            catch APIError.unauthenticated { session.signedOut() }
            catch {
                if level == next { level = before }
                failure = sentenceCased(ProposalDetailView.sentence(error, fallback: "Could not save"))
            }
        }
    }
}

/// "Name here". The server is the judge of a name, and its refusal is said
/// under the field, which keeps what was typed.
struct NameHereSection: View {
    let row: Membership
    @EnvironmentObject private var session: QuiltSession
    @State private var text: String
    @State private var kept: String
    @State private var busy = false
    @State private var failure: String?
    @FocusState private var typing: Bool

    init(row: Membership) {
        self.row = row
        _text = State(initialValue: row.patchName ?? "")
        _kept = State(initialValue: row.patchName ?? "")
    }
    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Section {
            HStack(spacing: 10) {
                TextField(session.me?.title ?? "Your name", text: $text)
                    .font(Font.pw.body)
                    .textInputAutocapitalization(.words).autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($typing)
                    .onSubmit { save(trimmed) }
                    .accessibilityLabel("Name in this patch")
                    .accessibilityIdentifier("patchNameField")
                if busy { ProgressView() } else if trimmed != kept {
                    Button("Save") { save(trimmed) }
                        .font(Font.pw.subheadlineSemibold).buttonStyle(.borderless)
                        .accessibilityIdentifier("patchNameSave")
                }
            }
            if let failure {
                Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("patchNameError")
            }
            if !kept.isEmpty {
                Button { save("") } label: {
                    Text("Use my account’s name").font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget()
                }
                .buttonStyle(.borderless)
                .disabled(busy)
            }
        } header: {
            settingsHeading("Name here")
        } footer: {
            settingsFootnote("Shown only in this patch. It still links to your profile, with your username beside it.")
        }
        .onChange(of: text) { _, _ in failure = nil }
    }

    private func save(_ name: String) {
        guard !busy, name != kept, let nodeID = row.nodeId else { return }
        busy = true
        failure = nil
        typing = false
        Task {
            defer { busy = false }
            do {
                kept = try await session.api.setPatchName(nodeID: nodeID, String(name.prefix(50)))
                text = kept
                UIAccessibility.post(notification: .announcement, argument: "Saved")
                await session.refreshMemberships()
                session.adminChanged()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                failure = sentenceCased(ProposalDetailView.sentence(error, fallback: "Could not save the name"))
            }
        }
    }
}

/// A title is the patch's admins' to give and the holder's to remove.
struct MyTitleSection: View {
    let row: Membership
    @EnvironmentObject private var session: QuiltSession
    @State private var busy = false
    @State private var failure: String?

    var body: some View {
        if let title = row.title, !title.isEmpty {
            section("Title: \(title)", act: "Remove title", note: "Given by this patch’s admins. A label only, no powers. If you remove it, they can’t give you another unless you allow it.") {
                try await session.api.removeMyTitle(nodeID: row.nodeId ?? "")
            }
        } else if row.titleDeclined == true {
            section("No title", act: "Allow a title", note: "You removed your title. Admins can’t give you another unless you allow it.") {
                try await session.api.allowTitle(nodeID: row.nodeId ?? "")
            }
        }
    }
    private func section(_ words: String, act: String, note: String, _ work: @escaping () async throws -> Void) -> some View {
        Section {
            HStack {
                Text(words).font(Font.pw.body).foregroundStyle(Color.pwText)
                Spacer(minLength: 8)
                Button {
                    busy = true
                    failure = nil
                    Task {
                        defer { busy = false }
                        do { try await work(); await session.refreshMemberships(); session.adminChanged() }
                        catch APIError.unauthenticated { session.signedOut() }
                        catch { failure = sentenceCased(ProposalDetailView.sentence(error, fallback: "Could not change the title")) }
                    }
                } label: { Text(act).font(Font.pw.subheadline).foregroundStyle(Color.pwText).tapTarget() }
                    .buttonStyle(.borderless)
                    .disabled(busy)
                    .accessibilityIdentifier("myTitleAct")
            }
            if let failure { Text(failure).font(Font.pw.footnote).foregroundStyle(Color.pwText) }
        } footer: { settingsFootnote(note) }
    }
}

/// The same page `Settings → My Patches` opens, over the patch it is about.
struct YouInPatchSheet: View {
    let slug: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            MyPatchDetail(slug: slug) { _ in dismiss() }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// An admin's label for one member. Empty takes it off.
struct MemberTitleSheet: View {
    let member: PatchMember
    let save: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    init(member: PatchMember, save: @escaping (String) -> Void) {
        self.member = member
        self.save = save
        _text = State(initialValue: member.title ?? "")
    }
    static let longest = 40
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("Title for \(member.name)").font(Font.pw.displayTitle2).foregroundStyle(Color.pwText)
                TextField("e.g. Treasurer", text: $text)
                    .fieldStyle()
                    .onChange(of: text) { _, now in if now.count > Self.longest { text = String(now.prefix(Self.longest)) } }
                    .accessibilityIdentifier("memberTitleField")
                Text("A label beside their name, up to \(Self.longest) characters. It gives no powers, and they can remove it.")
                    .font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color.pwGround.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                        .accessibilityIdentifier("memberTitleSave")
                }
            }
        }
        .presentationDetents([.medium])
    }
}
