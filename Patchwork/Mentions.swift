// SPDX-License-Identifier: MPL-2.0

import SwiftUI

// "@username" in a notice, a reply or a proposal's comment (web ADR
// 2026-12-08, `mentions.js`, `MentionField.svelte`). The server alone
// decides who is mentioned: it sends the body with "@username" in it and,
// beside it, the people those really are. A handle not among them is just
// text somebody typed.

struct Mention: Decodable, Hashable {
    let username: String
    var displayName: String? = nil
    var label: String {
        let name = (displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "@" + (name.isEmpty ? username : name)
    }
}

enum Mentions {
    /// A username after an "@", as the server's own rule has it.
    private static let handle = try! NSRegularExpression(pattern: "@([a-z0-9][a-z0-9-]{1,28}[a-z0-9])")
    private static func isWord(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) || c == "_" }

    /// Where the listed people are named in `text`, as character offsets.
    static func places(in text: String, _ mentions: [Mention]) -> [(range: Range<Int>, who: Mention)] {
        guard !mentions.isEmpty, text.contains("@") else { return [] }
        let byName = Dictionary(mentions.map { ($0.username, $0) }) { first, _ in first }
        return handle.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let whole = Range(match.range, in: text), let name = Range(match.range(at: 1), in: text),
                  let who = byName[String(text[name])] else { return nil }
            if whole.lowerBound > text.startIndex {
                let before = text[text.index(before: whole.lowerBound)]
                if isWord(before) || before == "@" || before == "/" { return nil }
            }
            if whole.upperBound < text.endIndex, isWord(text[whole.upperBound]) { return nil }
            let start = text.distance(from: text.startIndex, to: whole.lowerBound)
            return (start..<(start + text.distance(from: whole.lowerBound, to: whole.upperBound)), who)
        }
    }

    /// The people named become their names, each a link to their profile. A
    /// handle inside a link or code is left alone, as the web leaves it.
    static func link(_ text: inout AttributedString, _ mentions: [Mention], base: URL?) {
        for place in places(in: String(text.characters), mentions).reversed() {
            let from = text.index(text.startIndex, offsetByCharacters: place.range.lowerBound)
            let to = text.index(from, offsetByCharacters: place.range.count)
            let inside = text[from..<to].runs.contains {
                $0.link != nil || $0.inlinePresentationIntent?.contains(.code) == true
            }
            guard !inside else { continue }
            var name = AttributedString(place.who.label)
            let face: Font? = text[from..<to].runs.first?.font
            if let face { name.font = face }
            name.link = profile(place.who.username, base: base)
            name.underlineStyle = .single
            text.replaceSubrange(from..<to, with: name)
        }
    }

    static func profile(_ username: String, base: URL?) -> URL? {
        URL(string: "/users/\(username)", relativeTo: base)?.absoluteURL
    }

    /// The username a `/users/{username}` link on this quilt names.
    static func person(_ url: URL, on quilt: URL) -> String? {
        guard url.host()?.lowercased() == quilt.host()?.lowercased() else { return nil }
        let parts = url.path().split(separator: "/").map(String.init)
        guard parts.count == 2, parts[0] == "users" else { return nil }
        return parts[1].removingPercentEncoding ?? parts[1]
    }

    // MARK: Typing one

    /// Where the last edit ended, as a character offset into the new text:
    /// a field on iOS 17 does not say where its caret is, and the end of
    /// what was just typed is where it stands.
    static func caret(old: String, new: String) -> Int {
        let a = Array(old), b = Array(new)
        var tail = 0
        while tail < a.count, tail < b.count, a[a.count - 1 - tail] == b[b.count - 1 - tail] { tail += 1 }
        return b.count - tail
    }

    /// The handle being typed at `caret`: where its "@" is, and what has
    /// been typed after it.
    static func typing(in text: String, caret: Int) -> (start: Int, query: String)? {
        let before = Array(text.prefix(caret))
        guard let at = before.lastIndex(of: "@") else { return nil }
        let query = before[(at + 1)...]
        guard !query.isEmpty, query.count <= 30,
              query.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) || $0 == "-" }) else { return nil }
        if at > 0, isWord(before[at - 1]) || before[at - 1] == "/" { return nil }
        return (at, String(query).lowercased())
    }

    /// The text with the handle being typed finished as `username`.
    static func completing(_ text: String, start: Int, query: String, with username: String) -> String {
        let characters = Array(text)
        let end = min(characters.count, start + 1 + query.count)
        return String(characters[..<start]) + "@\(username) " + String(characters[end...])
    }
}

/// The people a half-typed "@" could name, under the field it is typed in:
/// the patch's members list, searched, and nobody else. Picking one writes
/// "@username"; a name typed whole works the same without it.
struct MentionSuggestions: View {
    @Binding var text: String
    /// The patch whose people these are. Nil offers nobody.
    let slug: String?
    let api: PatchworkAPI
    @State private var typing: Typing?
    @State private var people: [PatchMember] = []

    private struct Typing: Equatable { let start: Int; let query: String }

    var body: some View {
        // A stack that is always there, so the watching never stops.
        VStack(alignment: .leading, spacing: 0) {
            if typing != nil {
                ForEach(people) { person in
                    Button { pick(person) } label: {
                        HStack(spacing: 6) {
                            Text(person.name).font(Font.pw.subheadlineMedium).foregroundStyle(Color.pwText)
                            Text("@\(person.username ?? "")").font(Font.pw.footnote).foregroundStyle(Color.pwTextMuted)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mention \(person.name)")
                    .accessibilityIdentifier("mention-\(person.username ?? "")")
                }
            }
        }
        .onChange(of: text) { old, new in
            let found = Mentions.typing(in: new, caret: Mentions.caret(old: old, new: new))
            typing = found.map { Typing(start: $0.start, query: $0.query) }
            if found == nil { people = [] }
        }
        .task(id: typing) { await look() }
    }

    private func look() async {
        guard let typing, let slug else { return }
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard !Task.isCancelled else { return }
        let page: MemberPage? = try? await api.get("nodes/\(slug)/members", query: [
            URLQueryItem(name: "search", value: typing.query), URLQueryItem(name: "limit", value: "6"),
        ])
        guard !Task.isCancelled else { return }
        // A quilt that does not search yet answers its first page whole.
        people = (page?.items ?? []).filter { person in
            guard let username = person.username, !username.isEmpty else { return false }
            return username.contains(typing.query) || person.name.lowercased().contains(typing.query)
        }
    }

    private func pick(_ person: PatchMember) {
        guard let typing, let username = person.username else { return }
        text = Mentions.completing(text, start: typing.start, query: typing.query, with: username)
        self.typing = nil
        people = []
    }
}

// MARK: - Reactions

/// The six reactions, on a comment, a notice or a reply. Somebody who may
/// not react sees only the ones in use, and cannot press them.
struct ReactionChips: View {
    let reactions: [Reaction]?
    let canReact: Bool
    let busy: (String) -> Bool
    let toggle: (Discussion.Chip) -> Void
    var body: some View {
        let chips = Discussion.chips(reactions, canReact: canReact)
        if !chips.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(chips, id: \.emoji) { chip in
                    Button { toggle(chip) } label: {
                        HStack(spacing: 4) {
                            Text(chip.emoji)
                            if chip.count > 0 {
                                Text("\(chip.count)").font(Font.pw.footnoteSemibold).foregroundStyle(Color.pwText)
                            }
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .background(chip.me ? Color.pwAccent.opacity(0.14) : Color.pwGround, in: Capsule())
                        .overlay(Capsule().strokeBorder(chip.me ? Color.pwAccent : Color.pwBorder, lineWidth: 1))
                        .opacity(busy(chip.emoji) ? 0.5 : 1)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canReact || busy(chip.emoji))
                    .accessibilityLabel("\(Discussion.name(chip.emoji)), \(chip.count)")
                    .accessibilityValue(chip.me ? "Yours" : "")
                    .accessibilityIdentifier("reaction-\(chip.emoji)")
                }
            }
        }
    }
}
