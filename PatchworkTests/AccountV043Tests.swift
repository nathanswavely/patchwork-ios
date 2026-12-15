// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import Patchwork

/// The account half of web v0.43.0 (and the link refusals of v0.40.0 and
/// v0.41.0), checked as values: a suspended account as `auth/me` states it,
/// the refusal every other route answers it with, its one page's words, and
/// a link address answered before it is sent.
final class AccountV043Tests: XCTestCase {
    private func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    // MARK: - The account

    func testTheAccountSaysWhetherItIsSuspended() throws {
        let suspended = try decoder().decode(SignInResponse.self, from: Data(#"""
        {"id":"u1","username":"sam","display_name":"Sam","role":"member","suspended_at":"2026-12-10T15:00:00Z"}
        """#.utf8))
        guard case .signedIn(let user) = try suspended.outcome() else { return XCTFail("a suspended account still signs in") }
        XCTAssertTrue(user.isSuspended)
        XCTAssertEqual(user.suspendedAt, "2026-12-10T15:00:00Z")

        let plain = try decoder().decode(User.self, from: Data(#"{"id":"u1","username":"sam","display_name":null,"bio":null,"avatar_url":null,"role":"member","email":null}"#.utf8))
        XCTAssertFalse(plain.isSuspended, "the field is omitted when the account is not suspended")
        let empty = User(id: "u", username: "u", displayName: nil, bio: nil, avatarUrl: nil, role: nil, email: nil, suspendedAt: "")
        XCTAssertFalse(empty.isSuspended)
    }

    // MARK: - The refusal

    func testASuspendedRefusalIsNamedAndStaysTheServersSentence() {
        let body = Data(#"{"error":"Your account has been suspended","suspended":true}"#.utf8)
        XCTAssertTrue(APIError.saysSuspended(status: 403, data: body))
        XCTAssertEqual(APIError.from(status: 403, data: body), .message("Your account has been suspended", status: 403),
                       "every screen that shows the server's sentence still shows it")
        XCTAssertFalse(APIError.saysSuspended(status: 403, data: Data(#"{"error":"insufficient permissions"}"#.utf8)))
        XCTAssertFalse(APIError.saysSuspended(status: 401, data: body), "only a 403 is the suspended refusal")
        XCTAssertFalse(APIError.saysSuspended(status: 403, data: Data(#"{"error":"Your account has been suspended"}"#.utf8)),
                       "the admin gate's refusal carries no flag, and is not this one")
        XCTAssertFalse(APIError.saysSuspended(status: 403, data: Data("not json".utf8)))
    }

    // MARK: - Its page

    func testTheSuspensionDecodesWithNullsAndWithAnAppeal() throws {
        let none = try decoder().decode(Suspension.self, from: Data(#"{"suspended_at":null,"appeal":null}"#.utf8))
        XCTAssertNil(none.suspendedAt)
        XCTAssertNil(none.appeal)

        let waiting = try decoder().decode(Suspension.self, from: Data(#"""
        {"suspended_at":"2026-12-10T15:00:00Z","appeal":{"status":"pending","body":"Please look again.","reply":"",
         "created_at":"2026-12-11T09:00:00Z","updated_at":"2026-12-11T09:00:00Z"}}
        """#.utf8))
        XCTAssertEqual(waiting.suspendedAt, "2026-12-10T15:00:00Z")
        XCTAssertEqual(waiting.appeal?.waiting, true)

        let answered = Suspension.Appeal(status: "answered", reply: "")
        XCTAssertFalse(answered.waiting)
        XCTAssertEqual(SuspensionRules.reply(answered), "They read your appeal and closed it.")
        XCTAssertEqual(SuspensionRules.reply(Suspension.Appeal(status: "answered", reply: "It stands.")), "It stands.")
    }

    func testThePagesWords() {
        XCTAssertEqual(SuspensionRules.subtitle(since: "Dec 10, 2026"),
                       "Since Dec 10, 2026. You can't post or see members-only pages until it's lifted.")
        XCTAssertEqual(SuspensionRules.subtitle(since: nil), "You can't post or see members-only pages until it's lifted.")
        XCTAssertEqual(SuspensionRules.fieldLabel(answered: false), "Ask the stewards to reconsider")
        XCTAssertEqual(SuspensionRules.fieldLabel(answered: true), "Write again")
        let long = String(repeating: "é", count: 4005)
        XCTAssertEqual(SuspensionRules.clip(long).unicodeScalars.count, 4000, "clipped in runes, as the server counts")
        XCTAssertEqual(SuspensionRules.clip("short"), "short")
    }

    // MARK: - Link addresses

    func testALinkWithAnotherSchemeIsAnsweredBeforeItIsSent() {
        XCTAssertNil(LinkAddress.problem(""))
        XCTAssertNil(LinkAddress.problem("example.org"), "the server adds https:// to an address typed without one")
        XCTAssertNil(LinkAddress.problem("https://x"))
        XCTAssertNil(LinkAddress.problem("HTTP://example.org"))
        XCTAssertNil(LinkAddress.problem("localhost:8080"), "a host and a port is not a scheme")
        XCTAssertNil(LinkAddress.problem("example.org:8443/path"))
        XCTAssertEqual(LinkAddress.problem("mailto:a@b"), "That doesn't look like a link. It should start with https://")
        XCTAssertEqual(LinkAddress.problem("javascript:x"), LinkAddress.refusal)
        XCTAssertEqual(LinkAddress.problem("  ftp://files.example.org "), LinkAddress.refusal)
    }

    /// `POST nodes/{slug}/join` now refuses a body that is not JSON
    /// (v0.43.0); the app's empty body is an empty object.
    func testAnEmptyBodyIsAnEmptyObject() throws {
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(NoBody()), as: UTF8.self), "{}")
    }

    func testARefusalIsSentenceCased() {
        XCTAssertEqual(sentenceCased("that doesn't look like a link. It should start with https://"),
                       "That doesn't look like a link. It should start with https://")
    }
}
