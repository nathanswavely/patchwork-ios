// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// A message to the people who run this quilt (web `Feedback.svelte`, ADRs
// 2026-12-02 and 2026-12-09). Open to anyone, signed in or not, and it works
// whether or not the quilt has a Label.

enum FeedbackTopic: String, CaseIterable, Identifiable {
    case personOrPost = "person_or_post", account, broken, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .personOrPost: return "A person or something posted"
        case .account: return "My account"
        case .broken: return "Something is broken"
        case .other: return "Something else"
        }
    }
}

struct FeedbackBody: Encodable, Equatable {
    static let longest = 4000
    let topic: String
    let body: String
    /// Only from somebody signed out: signed in, an answer reaches them as a
    /// notification, and the server would drop it.
    var replyTo: String? = nil
    /// Only with "Something is broken", and both are shown above Send.
    var page: String? = nil
    var client: String? = nil

    static func make(topic: FeedbackTopic, text: String, replyTo: String, signedIn: Bool, client: String) -> FeedbackBody {
        let address = replyTo.trimmingCharacters(in: .whitespacesAndNewlines)
        return FeedbackBody(topic: topic.rawValue, body: text.trimmingCharacters(in: .whitespacesAndNewlines),
                            replyTo: signedIn || address.isEmpty ? nil : address,
                            page: topic == .broken ? "Seamlet for iOS" : nil, client: topic == .broken ? client : nil)
    }

    /// The app and the system it runs on: no device name, no identifier.
    static var thisApp: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let system = ProcessInfo.processInfo.operatingSystemVersion
        let name = ProcessInfo.processInfo.isiOSAppOnMac ? "macOS" : "iOS"
        return "Seamlet \(version) (\(build)), \(name) \(system.majorVersion).\(system.minorVersion).\(system.patchVersion)"
    }
}

struct FeedbackView: View {
    @EnvironmentObject private var session: QuiltSession
    @State private var topic: FeedbackTopic?
    @State private var text = ""
    @State private var replyTo = ""
    @State private var busy = false
    @State private var sent = false
    @State private var failure: String?

    private var signedIn: Bool { session.me != nil }
    private var left: Int { FeedbackBody.longest - text.unicodeScalars.count }
    private var ready: Bool { !busy && topic != nil && left >= 0 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if sent { thanks } else { form }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.pwGround)
        .navigationTitle("Send feedback").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !sent { SheetFootButton(title: busy ? "Sending…" : "Send", ready: ready, identifier: "feedbackSend", action: send) }
        }
    }

    @ViewBuilder private var thanks: some View {
        Text("Sent. The people who run this quilt will see it.").font(Font.pw.body).foregroundStyle(Color.pwText)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("feedbackSent")
        Button { sent = false } label: { Text("Write another").font(Font.pw.subheadlineMedium).inkAction("square.and.pencil").tapTarget() }
            .buttonStyle(.plain)
    }

    @ViewBuilder private var form: some View {
        Text(signedIn ? "It goes to this quilt’s admins. They can send you one answer, as a notification."
             : "It goes to this quilt’s admins. They can’t reply here, so leave an address if you want an answer.")
            .font(Font.pw.subheadline).foregroundStyle(Color.pwTextMuted)
            .fixedSize(horizontal: false, vertical: true)
        FormField(title: "What is it about?", required: true) {
            Picker("What is it about?", selection: $topic) {
                Text("Choose one").tag(FeedbackTopic?.none)
                ForEach(FeedbackTopic.allCases) { Text($0.title).tag(FeedbackTopic?.some($0)) }
            }
            .pickerStyle(.menu).labelsHidden().tint(Color.pwText)
            .accessibilityIdentifier("feedbackTopic")
        }
        FormField(title: "Your message", required: true, hint: left < 0 ? "\(-left) characters too many" : left < 200 ? "\(left) left" : nil) {
            TextField("Your message", text: $text, axis: .vertical).lineLimit(5...14).fieldStyle()
                .accessibilityIdentifier("feedbackText")
        }
        if !signedIn {
            FormField(title: "An address to answer you at") {
                TextField("you@example.org", text: $replyTo)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().fieldStyle()
                    .accessibilityIdentifier("feedbackAddress")
            }
        }
        if topic == .broken {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sent with your message").font(Font.pw.subheadlineSemibold).foregroundStyle(Color.pwText)
                Text(FeedbackBody.thisApp).font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("feedbackAttached")
        }
        if let failure {
            Label(failure, systemImage: "exclamationmark.circle").font(Font.pw.footnote).foregroundStyle(Color.pwText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("feedbackFailure")
        }
    }

    private func send() {
        guard ready, let topic else { return }
        busy = true
        failure = nil
        let message = FeedbackBody.make(topic: topic, text: text, replyTo: replyTo, signedIn: signedIn, client: FeedbackBody.thisApp)
        Task {
            defer { busy = false }
            do {
                try await session.api.postVoid("label/message", body: message)
                sent = true
                self.topic = nil
                text = ""
                replyTo = ""
            } catch let error as APIError where error.httpStatus == 429 {
                failure = "Too many messages from here just now. Try again in a while."
            } catch let error as APIError where error.httpStatus == 404 {
                failure = "This quilt doesn’t take feedback here yet."
            } catch {
                failure = ProposalDetailView.sentence(error, fallback: "That didn’t send. Try again.")
            }
        }
    }
}
