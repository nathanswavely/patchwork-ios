// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// One notice and its replies (web `NoticeDetail`). The notice is read whole
// — title, who and when, the one image, the body — then the acts this
// reader has over it, then the replies, oldest first, and the box to add
// one while replies are on.
//
// Every right here is the server's answer rather than a guess: `may_edit`
// and `may_manage` arrive with the notice, and the room itself is whoever
// the server does not answer 404. Removing a reply is the one right worked
// out here (its author, or a patch admin), the way the web works it out.

struct NoticeDetailView: View {
    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    let quilt: Quilt
    /// What the row already knew. From a notification it is an id and
    /// nothing else, and the screen reads the rest.
    let initial: Notice
    /// What just happened to bring the reader here: "Notice put up".
    var note: String? = nil
    var close: (() -> Void)? = nil
    /// The board behind this screen is out of date.
    var changed: () -> Void = {}

    @State private var loadedNotice: Notice?
    @State private var slug = ""
    @State private var mayEdit = false
    @State private var mayManage = false
    @State private var mayPin = false
    /// Writing a proposal that starts from this notice's words.
    @State private var proposing: ProposalStart?
    /// What a reaction is being put on or taken off: its path and emoji.
    @State private var reacting: Set<String> = []
    /// The server's 404: taken down, or a room this reader is not in.
    @State private var gone = false
    @State private var error: String?

    @State private var replies: [NoticeReply] = []
    @State private var repliesLoaded = false
    @State private var replyCursor = ""
    @State private var repliesError: String?
    @State private var loadingMore = false

    @State private var draft = ""
    @State private var replyBusy = false
    @State private var replyFailure: String?
    @State private var manageBusy = false
    @State private var manageFailure: String?
    /// The last act's own sentence, in place of the web's toast.
    @State private var status: String?
    @State private var editing = false
    @State private var confirmingTakeDown = false
    @State private var removing: NoticeReply?
    @State private var reporting: ReportTarget?
    @State private var blocking: BlockTarget?
    /// The author of the notice or of a reply, opened by their name.
    @State private var person: String?
    @FocusState private var typing: Bool

    private var notice: Notice { loadedNotice ?? initial }
    private var api: PatchworkAPI { PatchworkAPI(base: quilt.url) }
    private var meID: String? { quilt.url == session.quilt.url ? session.me?.id : nil }
    private var standing: Standing? { slug.isEmpty ? nil : session.standing(for: slug) }
    private var replyTotal: Int {
        Noticeboard.replyTotal(notice: notice, loaded: replies.count, allLoaded: repliesLoaded && replyCursor.isEmpty)
    }

    var body: some View {
        List {
            // One Group so every section's rows take the card surface.
            Group {
            if gone {
                Section {
                    Label("This notice isn’t on the board. It may have been taken down, or the board is for this patch’s members.",
                          systemImage: "lock")
                        .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("noticeGone")
                }
            } else {
                if let line = status ?? note {
                    Section {
                        Label(line, systemImage: "checkmark.circle")
                            .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("noticeStatus")
                            .id(StatusLine.id)
                    }
                }
                article
                if let error {
                    Section {
                        Text(error).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                        Button("Try again") { Task { await load() } }
                            .buttonStyle(.plain)
                            .font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
                    }
                }
                if loadedNotice != nil {
                    acts
                    thread
                }
            }
            }.listRows()
        }
        .groundedList()
        .scrollsToStatus(status)
        .navigationTitle("Notice").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let close { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } } }
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Take this notice down?", isPresented: $confirmingTakeDown, titleVisibility: .visible) {
            Button("Take it down", role: .destructive) { takeDown() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let line = Noticeboard.takeDownMessage(replies: replyTotal) { Text(line) }
        }
        .confirmationDialog("Remove this reply?", isPresented: removingBinding, titleVisibility: .visible, presenting: removing) { reply in
            Button("Remove", role: .destructive) { remove(reply) }
            Button("Cancel", role: .cancel) {}
        }
        .quiltSheet(isPresented: $editing) {
            NoticeFormSheet(mode: .edit(notice)) { updated, _ in
                loadedNotice = updated
                status = "Notice updated"
                changed()
            }
        }
        .quiltSheet(item: $reporting) { ReportSheet(target: $0, api: api) }
        .blockSheet($blocking, reporting: $reporting, api: api)
        .personDestination($person, quilt: quilt, close: close)
        .startsProposal($proposing, quilt: quilt, close: close)
        .task { await load(); await loadReplies() }
        .refreshable { await load(); await loadReplies() }
        // A block or an unblock: the server answers this reader's notice and
        // replies again, hidden or whole.
        .onChange(of: session.blockEpoch) { _, _ in
            Task { await load(); await loadReplies() }
        }
    }

    private var removingBinding: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }

    // MARK: The notice

    @ViewBuilder private var article: some View {
        if notice.hiddenByBlock {
            // The reader blocked the author: no title, body or image came,
            // only who wrote it. The thread under it keeps its shape.
            Section {
                HiddenByBlockLine(name: notice.author, username: notice.authorUsername, id: "noticeHidden") { person = $0 }
                    .padding(.vertical, 4)
            }
        } else {
            whole
        }
    }

    @ViewBuilder private var whole: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                if !notice.title.isEmpty {
                    Text(notice.title).font(Font.pw.title2).foregroundStyle(Color.pwText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("noticeTitleText")
                }
                if loadedNotice != nil || !notice.createdAt.isEmpty {
                    // The author is a door where there is somebody to open;
                    // a deleted account's notice keeps the plain byline.
                    // On one line where it fits; at the largest sizes the
                    // time goes under the name rather than splitting it.
                    let when = NotificationTime.ago(notice.createdAt)
                    let author = PersonName(name: notice.author, username: notice.authorUsername, font: Font.pw.subheadline,
                                            inert: .pwTextMuted) { person = $0 }
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            author
                            if !when.isEmpty { Text(" · \(when)").font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted) }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            author
                            if !when.isEmpty { Text(when).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted) }
                        }
                    }
                }
                if AIUse.generated(notice.aiUse) { MadeWithAITag() }
                if notice.membersTold || !notice.repliesOpen || notice.pinned {
                    ActsRow(spacing: 8) {
                        if notice.pinned { NoticePill(text: "pinned").accessibilityIdentifier("noticePinned") }
                        if notice.membersTold { NoticePill(text: "members told") }
                        if !notice.repliesOpen { NoticePill(text: "replies off").accessibilityIdentifier("repliesOffPill") }
                    }
                }
                if loadedNotice == nil && error == nil && notice.title.isEmpty { ProgressView("Loading…") }
            }
            .padding(.vertical, 4)
            if let image = notice.image { picture(image) }
            if !notice.body.isEmpty {
                MarkdownText(source: notice.body, base: quilt.url, hardBreaks: true, mentions: notice.mentions ?? [])
                    .foregroundStyle(Color.pwText)
                    .textSelection(.enabled)
                    .padding(.vertical, 4)
            }
            if notice.reactions != nil {
                chips(notice.reactions, on: "notices/\(notice.id)") { loadedNotice?.reactions = $0 }
            }
        }
    }

    /// The one image, pointed at rather than kept (web ADR 079's rule,
    /// borrowed by the noticeboard). The description is required where the
    /// address is set, so a host that stops serving the file leaves words.
    private func picture(_ url: URL) -> some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityLabel(notice.imageAlt.isEmpty ? "Image" : notice.imageAlt)
            case .empty:
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            default:
                Label(notice.imageAlt.isEmpty ? "An image its host is no longer serving." : notice.imageAlt, systemImage: "photo")
                    .font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                    .padding(.vertical, 10)
            }
        }
        .accessibilityIdentifier("noticeImage")
    }

    // MARK: The acts

    @ViewBuilder private var acts: some View {
        let hidden = notice.hiddenByBlock
        // A hidden notice keeps the room's tools for whoever holds them, and
        // its Report with them, where the patch's queue quotes it in full
        // (web NoticeDetail). Editing words this reader cannot see, and
        // blocking somebody already blocked, are not offered.
        let editable = mayEdit && !hidden
        let canReport = Noticeboard.canReport(authorId: notice.authorId, me: meID) && (!hidden || mayManage)
        let canBlock = Blocking.canBlock(authorId: notice.authorId, username: notice.authorUsername, hidden: hidden, me: meID)
        if editable || mayManage || mayPin || canReport || canBlock {
            Section {
                // Only the author's own: somebody else's members-only words
                // are not theirs to carry into a proposal that may be public.
                if editable, ProposalPosting.mayPropose(signedIn: meID != nil, standing: standing) {
                    act("Propose this", symbol: "arrow.up.doc", id: "noticePropose") {
                        proposing = ProposalStart(slug: slug, title: notice.title, body: notice.body, origin: .notice)
                    }
                }
                if mayPin {
                    act(notice.pinned ? "Unpin" : "Pin to the top", symbol: notice.pinned ? "pin.slash" : "pin", id: "noticePin") { pin(!notice.pinned) }
                }
                if editable {
                    act("Edit", symbol: "pencil", id: "noticeEdit") { editing = true }
                }
                if mayManage {
                    act(notice.repliesOpen ? "Switch replies off" : "Switch replies on",
                        symbol: notice.repliesOpen ? "bubble.left" : "bubble.left.fill", id: "noticeRepliesSwitch") {
                        switchReplies(open: !notice.repliesOpen)
                    }
                    act("Take down", symbol: "trash", id: "noticeTakeDown") { confirmingTakeDown = true }
                }
                if canReport {
                    act("Report", symbol: "flag", id: "noticeReport") {
                        reporting = ReportTarget(kind: .notice, id: notice.id, subject: notice.title)
                    }
                }
                if canBlock {
                    act(Blocking.trigger(notice.author), symbol: "hand.raised", id: "noticeBlock") {
                        blocking = BlockTarget(userId: notice.authorId, name: notice.author, username: notice.authorUsername)
                    }
                }
                if let manageFailure { refusal(manageFailure, id: "noticeActFailure") }
            }
            .disabled(manageBusy)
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

    private func refusal(_ text: String, id: String) -> some View {
        Label { Text(text).font(Font.pw.footnote) } icon: {
            Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
        }
        .foregroundStyle(Color.pwText)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier(id)
    }

    // MARK: The replies

    @ViewBuilder private var thread: some View {
        Section {
            if !repliesLoaded && repliesError == nil { ProgressView("Loading replies…") }
            if let repliesError {
                Text(repliesError).font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                Button("Try again") { Task { await loadReplies() } }
                    .buttonStyle(.plain)
                    .font(Font.pw.subheadlineMedium).inkAction("arrow.clockwise")
            }
            ForEach(replies) { reply in replyCard(reply) }
            if !replyCursor.isEmpty {
                Button { Task { await loadMoreReplies() } } label: {
                    Text(loadingMore ? "Loading…" : "More replies")
                        .font(Font.pw.subheadlineMedium).inkAction("arrow.down")
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(loadingMore)
                .accessibilityIdentifier("moreReplies")
            }
            if notice.repliesOpen {
                composer
            } else {
                Text(Noticeboard.repliesOffLine)
                    .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
                    .accessibilityIdentifier("repliesOffLine")
            }
        } header: {
            Text(Noticeboard.repliesHeading(replyTotal))
                .font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
                .textCase(nil)
                .accessibilityIdentifier("repliesHeading")
        }
    }

    @ViewBuilder private func replyCard(_ reply: NoticeReply) -> some View {
        if reply.hiddenByBlock { hiddenReply(reply) } else { wholeReply(reply) }
    }

    /// A blocked person's reply: the line, and the admin's two tools, which
    /// stay where they are (web NoticeDetail). The reader cannot have
    /// written it, so Remove here is only ever an admin's.
    private func hiddenReply(_ reply: NoticeReply) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HiddenByBlockLine(name: reply.author, username: reply.authorUsername, id: nil) { person = $0 }
            if Noticeboard.canRemove(reply, me: meID, standing: standing) {
                HStack(spacing: 18) {
                    smallAct("Remove", id: "replyRemove") { removing = reply }
                    smallAct("Report", id: "replyReport") {
                        reporting = ReportTarget(kind: .reply, id: reply.id, subject: "")
                    }
                    Spacer(minLength: 0)
                }
                .disabled(replyBusy)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("replyHidden")
    }

    private func wholeReply(_ reply: NoticeReply) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                PersonName(name: reply.author, username: reply.authorUsername) { person = $0 }
                Spacer(minLength: 8)
                Text(NotificationTime.ago(reply.createdAt)).font(Font.pw.caption).foregroundStyle(Color.pwTextMuted)
            }
            MarkdownText(source: reply.body, base: quilt.url, hardBreaks: true, mentions: reply.mentions ?? [])
                .foregroundStyle(Color.pwText)
            if reply.reactions != nil {
                chips(reply.reactions, on: "replies/\(reply.id)") { fresh in
                    if let index = replies.firstIndex(where: { $0.id == reply.id }) { replies[index].reactions = fresh }
                }
            }
            let canRemove = Noticeboard.canRemove(reply, me: meID, standing: standing)
            let canReport = Noticeboard.canReport(authorId: reply.authorId, me: meID)
            let canBlock = Blocking.canBlock(authorId: reply.authorId, username: reply.authorUsername, hidden: false, me: meID)
            if canRemove || canReport || canBlock {
                HStack(spacing: 18) {
                    if canRemove { smallAct("Remove", id: "replyRemove") { removing = reply } }
                    if canReport {
                        smallAct("Report", id: "replyReport") {
                            reporting = ReportTarget(kind: .reply, id: reply.id, subject: "")
                        }
                    }
                    if canBlock {
                        smallAct("Block", id: "replyBlock") {
                            blocking = BlockTarget(userId: reply.authorId, name: reply.author, username: reply.authorUsername)
                        }
                        .accessibilityLabel(Blocking.trigger(reply.author))
                    }
                    Spacer(minLength: 0)
                }
                .disabled(replyBusy)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("noticeReplyRow")
    }

    private func smallAct(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwText)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Reply to this notice", text: $draft, axis: .vertical)
                .lineLimit(2...8)
                .fieldStyle()
                .focused($typing)
                .accessibilityIdentifier("noticeReplyField")
            MentionSuggestions(text: $draft, slug: slug.isEmpty ? nil : slug, api: api)
            HStack {
                Spacer(minLength: 0)
                Button(action: sendReply) {
                    Text(replyBusy ? "Sending…" : "Reply")
                        .font(Font.pw.subheadlineSemibold)
                        .foregroundStyle(draftReady ? Color.pwOnAccent : Color.pwTextMuted)
                        .frame(minHeight: 30)
                }
                .buttonStyle(.borderedProminent).tint(Color.pwAccent)
                .disabled(!draftReady)
                .accessibilityIdentifier("noticeReplyPost")
            }
            if let replyFailure { refusal(replyFailure, id: "noticeReplyFailure") }
        }
        .padding(.vertical, 4)
    }

    private var draftReady: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !replyBusy }

    // MARK: Writes

    /// The web's rule: nothing is drawn before the server has answered, and
    /// what it answered is what is drawn.
    private func sendReply() {
        guard draftReady else { return }
        if let problem = Noticeboard.replyProblem(draft) {
            replyFailure = EventPosting.sentenceCased(problem)
            return
        }
        replyBusy = true
        replyFailure = nil
        let text = draft
        Task {
            defer { replyBusy = false }
            do {
                let reply = try await api.reply(notice: notice.id, body: text)
                replies = Noticeboard.appending([reply], to: replies)
                bumpCount(1)
                draft = ""
                typing = false
                changed()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                replyFailure = ProposalDetailView.sentence(error, fallback: "Could not reply.")
                // "Replies are off" is news about the notice, not the reply.
                await load()
            }
        }
    }

    private func remove(_ reply: NoticeReply) {
        removing = nil
        guard !replyBusy else { return }
        replyBusy = true
        replyFailure = nil
        Task {
            defer { replyBusy = false }
            do {
                try await api.removeReply(id: reply.id)
                replies.removeAll { $0.id == reply.id }
                bumpCount(-1)
                changed()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                replyFailure = ProposalDetailView.sentence(error, fallback: "Could not remove the reply.")
                await loadReplies()
            }
        }
    }

    private func bumpCount(_ by: Int) {
        guard var current = loadedNotice else { return }
        current.replyCount = max(0, current.replyCount + by)
        loadedNotice = current
    }

    private func switchReplies(open: Bool) {
        manage(fallback: "Could not change replies.") {
            let updated = try await api.setReplies(notice: notice.id, open: open)
            loadedNotice = updated
            status = Noticeboard.repliesSwitchLine(open: updated.repliesOpen)
        }
    }

    private func chips(_ reactions: [Reaction]?, on path: String, keep: @escaping ([Reaction]) -> Void) -> some View {
        ReactionChips(reactions: reactions, canReact: meID != nil, busy: { reacting.contains(path + $0) }) { chip in
            let key = path + chip.emoji
            guard !reacting.contains(key) else { return }
            reacting.insert(key)
            manageFailure = nil
            Task {
                defer { reacting.remove(key) }
                do { keep(try await api.react(on: path, emoji: chip.emoji, taking: chip.me)) }
                catch APIError.unauthenticated { session.signedOut() }
                catch { manageFailure = ProposalDetailView.sentence(error, fallback: "That reaction did not go through.") }
            }
        }
    }

    private func pin(_ pinned: Bool) {
        manage(fallback: pinned ? "Could not pin the notice." : "Could not unpin the notice.") {
            loadedNotice = try await api.pin(notice: notice.id, pinned)
            status = pinned ? "Notice pinned" : "Notice unpinned"
        }
    }

    private func takeDown() {
        manage(fallback: "Could not take the notice down.") {
            try await api.takeDown(notice: notice.id)
            dismiss()
        }
    }

    private func manage(fallback: String, _ act: @escaping () async throws -> Void) {
        guard !manageBusy else { return }
        manageBusy = true
        manageFailure = nil
        Task {
            defer { manageBusy = false }
            do {
                try await act()
                changed()
            } catch APIError.unauthenticated {
                session.signedOut()
            } catch {
                manageFailure = ProposalDetailView.sentence(error, fallback: fallback)
            }
        }
    }

    // MARK: Reads

    private func load() async {
        do {
            let answer = try await api.notice(id: initial.id)
            loadedNotice = answer.notice
            slug = answer.nodeSlug
            mayEdit = answer.mayEdit
            mayManage = answer.mayManage
            mayPin = answer.mayPin
            gone = false
            error = nil
        } catch APIError.unauthenticated {
            session.signedOut()
            gone = true
        } catch {
            guard !Task.isCancelled else { return }
            if (error as? APIError)?.httpStatus == 404 { gone = true }
            else if loadedNotice == nil { self.error = "This notice could not be loaded." }
        }
    }

    private func loadReplies() async {
        guard !gone else { return }
        do {
            let page = try await api.replies(notice: initial.id)
            replies = page.items
            replyCursor = page.nextCursor
            repliesLoaded = true
            repliesError = nil
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            guard !Task.isCancelled else { return }
            if (error as? APIError)?.httpStatus == 404 { gone = true }
            else if !repliesLoaded { repliesError = "The replies could not be loaded." }
        }
    }

    private func loadMoreReplies() async {
        guard !replyCursor.isEmpty, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await api.replies(notice: initial.id, after: replyCursor)
            replies = Noticeboard.appending(page.items, to: replies)
            replyCursor = page.nextCursor
        } catch APIError.unauthenticated {
            session.signedOut()
        } catch {
            guard !Task.isCancelled else { return }
            replyFailure = "More replies could not be loaded."
        }
    }
}

// MARK: - Reporting

/// What is being reported: a notice by its title, a reply, a proposal's
/// comment, or a person by their name.
struct ReportTarget: Identifiable, Hashable {
    let kind: ReportBody.Kind
    let id: String
    /// The title of what is reported, or the patch's or person's name. A
    /// reply has none, and is called "this reply".
    let subject: String
    var heading: String {
        switch kind {
        case .notice: return "Report this notice"
        case .reply: return "Report this reply"
        case .user: return "Report this person"
        case .comment: return "Report this comment"
        case .patch: return "Report this patch"
        case .event: return "Report this event"
        case .proposal: return "Report this proposal"
        }
    }
    var named: String {
        let title = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .notice: return title.isEmpty ? "this notice" : "“\(title)”"
        case .reply: return "this reply"
        case .comment: return "this comment"
        case .user: return title.isEmpty ? "this person" : title
        case .patch: return title.isEmpty ? "this patch" : title
        case .event: return title.isEmpty ? "this event" : "“\(title)”"
        case .proposal: return title.isEmpty ? "this proposal" : "“\(title)”"
        }
    }
    /// Who reads it. A notice or a reply goes to its patch's admins. A
    /// person belongs to no one patch, and a patch, an event or a proposal is
    /// its admins' own act, so a report about one goes to the quilt's.
    var destination: String {
        switch kind {
        case .user, .patch, .event, .proposal: return People.reportDestination
        case .comment: return Noticeboard.commentReportDestination
        case .notice, .reply: return Noticeboard.reportDestination
        }
    }
}

/// The web's report dialog as a sheet: a reason from its list, room to say
/// more, and where the report goes — the patch's own admins for what was
/// written in its room, the quilt's admins for everything else.
struct ReportSheet: View {
    let target: ReportTarget
    let api: PatchworkAPI

    @EnvironmentObject private var session: QuiltSession
    @Environment(\.dismiss) private var dismiss
    @State private var reason = Noticeboard.reportReasons[0].value
    @State private var details = ""
    @State private var busy = false
    @State private var failure: String?
    @State private var sent = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if sent {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Report submitted", systemImage: "checkmark.circle")
                                .font(Font.pw.title3).foregroundStyle(Color.pwText)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("reportSentHeading")
                            Text("An admin will review it.")
                                .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                        }
                        .cardSurface()
                    } else {
                        form
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color.pwGround.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                if !sent { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) } }
            }
            .safeAreaInset(edge: .bottom) { foot }
        }
        .interactiveDismissDisabled(busy)
    }

    @ViewBuilder private var form: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(target.heading)
                .font(Font.pw.displayTitle2).foregroundStyle(Color.pwText)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("reportHeading")
            Text("\(target.destination) You’re reporting \(target.named).")
                .font(Font.pw.body).foregroundStyle(Color.pwTextMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("Reason").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
            // A menu wearing the field's clothes: a stock picker's label is
            // set in the system face, which no other word on this sheet is.
            Menu {
                Picker("Reason", selection: $reason) {
                    ForEach(Noticeboard.reportReasons(for: target.kind), id: \.value) { Text($0.label).tag($0.value) }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(Noticeboard.reasonLabel(reason)).font(Font.pw.body).foregroundStyle(Color.pwText)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Color.pwTextMuted)
                        .accessibilityHidden(true)
                }
                .fieldStyle()
            }
            .accessibilityLabel("Reason")
            .accessibilityValue(Noticeboard.reasonLabel(reason))
            .accessibilityIdentifier("reportReason")
        }
        VStack(alignment: .leading, spacing: 6) {
            Text("Details (optional)").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwTextMuted)
            TextField("Anything that helps an admin understand what happened.", text: $details, axis: .vertical)
                .lineLimit(3...8)
                .fieldStyle()
                .accessibilityIdentifier("reportDetails")
        }
        if let failure {
            Label { Text(failure).font(Font.pw.footnote) } icon: {
                Image(systemName: "exclamationmark.circle").font(Font.pw.footnote)
            }
            .foregroundStyle(Color.pwText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("reportFailure")
        }
    }

    private var foot: some View {
        Button {
            if sent { dismiss() } else { submit() }
        } label: {
            Group {
                if busy { ProgressView().tint(Color.pwOnAccent) }
                else { Text(sent ? "Done" : "Submit report").font(Font.pw.headline) }
            }
            .frame(maxWidth: .infinity, minHeight: 28)
            .foregroundStyle(busy ? Color.pwTextMuted : Color.pwOnAccent)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.pwAccent)
        .controlSize(.large)
        .disabled(busy)
        .accessibilityIdentifier(sent ? "reportDone" : "reportSubmit")
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func submit() {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await api.report(target.kind, id: target.id, reason: reason, details: details)
                withAnimation { sent = true }
            } catch APIError.unauthenticated {
                session.signedOut()
                dismiss()
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "Could not submit report.")
            }
        }
    }
}
