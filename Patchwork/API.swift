// SPDX-License-Identifier: MPL-2.0

import Foundation
import UIKit

enum APIError: LocalizedError, Equatable {
    case address, response, status(Int)
    /// The server's own sentence, decoded from an `{"error": …}` body. The
    /// quilt words a refusal better than this client can — "that username is
    /// taken", "that address isn’t an address" — so where it says something,
    /// that is what the person is shown.
    case message(String, status: Int)
    /// A refusal that also names itself: `{"error", "code", …}`. The account
    /// surfaces are where the server started answering with a machine code
    /// beside its sentence — `sudo_required` asks for a fresh proof of
    /// presence, `sole_admin` lists the patches in the way — and a client
    /// that kept only the sentence would have to parse English to know which
    /// door to open. A body with no code stays a `.message`, so every refusal
    /// this client already handled is read exactly as it was — unless it
    /// carries a moved patch's new address, which is a door of its own.
    case refused(Refusal, status: Int)
    /// A 401 from an authenticated call: the session is gone or was never
    /// there. It is a state, not a failure to report — whoever asked clears
    /// the account and carries on reading the public quilt.
    case unauthenticated
    var errorDescription: String? {
        switch self {
        case .address: return "Enter a quilt’s HTTPS address, such as community.example.org, without a page path."
        case .response: return "This address did not return a Patchwork response. Check the address and try again."
        case .status(let status): return "The quilt could not complete the request (HTTP \(status)). Try again shortly."
        case .message(let message, _): return message
        case .refused(let refusal, let status):
            return refusal.error.isEmpty ? APIError.status(status).errorDescription : refusal.error
        case .unauthenticated: return "You are signed out of this quilt."
        }
    }
    /// The server's machine-readable reason, where it gave one.
    var code: String? {
        if case .refused(let refusal, _) = self { return refusal.code }
        return nil
    }
    /// Where a patch that has moved says it went, when the refusal is that
    /// one (web ADR 090's `writeMovedAway`).
    var movedTo: String? {
        if case .refused(let refusal, _) = self { return refusal.movedTo }
        return nil
    }
    /// The patch a suggestion collided with (`POST submissions`' 409), which
    /// the refusal names so a client can offer it as a door.
    var existingSlug: String? {
        if case .refused(let refusal, _) = self { return refusal.existingSlug }
        return nil
    }
    /// How long after a sign-in the quilt lets a person change their passkeys
    /// and recovery codes. Sent only by the routes that change them, where
    /// signing in again is a second way through (web v0.45.0).
    var freshSignInMinutes: Int? {
        if case .refused(let refusal, _) = self { return refusal.freshSignInMinutes }
        return nil
    }
    /// The HTTP status behind a refusal, where there was one.
    var httpStatus: Int? {
        switch self {
        case .status(let status), .message(_, let status), .refused(_, let status): return status
        case .unauthenticated: return 401
        case .address, .response: return nil
        }
    }
    /// A signed-in request refused because the account is suspended (web
    /// v0.43.0): a 403 whose body says `"suspended": true`. It stays an
    /// ordinary `.message` refusal, so every screen that shows the server's
    /// sentence still does; this only lets the session know to ask `auth/me`
    /// again, which is the authority on whether the account is suspended.
    static func saysSuspended(status: Int, data: Data) -> Bool {
        guard status == 403,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return object["suspended"] as? Bool == true
    }
    /// What a non-2xx answer means, read from the body where the body says.
    static func from(status: Int, data: Data) -> APIError {
        if status == 401 { return .unauthenticated }
        if let refusal = try? JSONDecoder().decode(Refusal.self, from: data),
           !(refusal.code ?? "").isEmpty || !(refusal.movedTo ?? "").isEmpty || !(refusal.existingSlug ?? "").isEmpty {
            return .refused(refusal, status: status)
        }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let message = (object["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !message.isEmpty {
            return .message(message, status: status)
        }
        return .status(status)
    }
}

/// A refusal with a name. `error` is the sentence, `code` is what a client
/// branches on, and `patches` is the one list a refusal carries today — the
/// patches that stand between a person and deleting their account, because
/// they are those patches' only admin (web `account_deletion.go`).
///
/// `moved_to` is the other thing a refusal can carry: a patch that has left
/// this quilt answers an outsider's event (or a join) with its sentence and
/// the address of its new home as a field of its own, so a client can offer
/// the address as a link without parsing prose (web ADR 090). It has no
/// `code`, and it is still a refusal with a name — the address is the name.
struct Refusal: Decodable, Equatable {
    struct PatchRef: Decodable, Equatable, Hashable {
        let slug: String
        let name: String
    }
    let error: String
    let code: String?
    let patches: [PatchRef]?
    let movedTo: String?
    /// A suggestion's 409 names the patch it collided with: `existing_slug`.
    let existingSlug: String?
    /// `fresh_signin_minutes`, beside a step-up `code` (web v0.45.0).
    let freshSignInMinutes: Int?
    init(error: String, code: String?, patches: [PatchRef]? = nil, movedTo: String? = nil, existingSlug: String? = nil, freshSignInMinutes: Int? = nil) {
        self.error = error; self.code = code; self.patches = patches; self.movedTo = movedTo; self.existingSlug = existingSlug
        self.freshSignInMinutes = freshSignInMinutes
    }
    private enum CodingKeys: String, CodingKey {
        case error, code, patches, movedTo = "moved_to", existingSlug = "existing_slug", freshSignInMinutes = "fresh_signin_minutes"
    }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        error = ((try? container.decodeIfPresent(String.self, forKey: .error)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        code = (try? container.decodeIfPresent(String.self, forKey: .code)) ?? nil
        patches = (try? container.decodeIfPresent([PatchRef].self, forKey: .patches)) ?? nil
        movedTo = ((try? container.decodeIfPresent(String.self, forKey: .movedTo)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        existingSlug = ((try? container.decodeIfPresent(String.self, forKey: .existingSlug)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        freshSignInMinutes = (try? container.decodeIfPresent(Int.self, forKey: .freshSignInMinutes)) ?? nil
    }
}

struct PatchworkAPI {
    let base: URL
    /// The name of the session cookie the server sets (HttpOnly, Secure,
    /// SameSite=Lax). There is no bearer token anywhere in this contract.
    static let sessionCookie = "patchwork_session"
    /// One session for the app, and it keeps cookies.
    ///
    /// This used to be `.ephemeral` with `httpShouldSetCookies = false`, which
    /// was the honest shape of a client that could not sign in. Now that it
    /// can, the session cookie has to survive a relaunch, so the storage is
    /// `HTTPCookieStorage.shared` — the system's own jar, private to this app,
    /// shared with nothing and no web view.
    ///
    /// Cookies are host-scoped by the cookie standard itself, so a reader
    /// signed in to two saved quilts keeps two separate sessions with no
    /// bookkeeping here at all: a request to `a.example` is never sent
    /// `b.example`'s cookie, and clearing one quilt's session cannot touch the
    /// other's. That is why nothing in this client indexes sessions by quilt.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .onlyFromMainDocumentDomain
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        // The quilt names each signed-in session after its user agent
        // (Security → Signed-in devices), and the system's default says
        // nothing a person would recognise. This one says the device.
        config.httpAdditionalHeaders = ["User-Agent": userAgent(
            model: UIDevice.current.model,
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        )]
        return URLSession(configuration: config)
    }()
    /// `Patchwork/1.0 (iPhone)`: the app, its version, and the device the
    /// way the server's `osFamily` reads it — it looks for "iPhone" or "iPad"
    /// in the string, so the model goes in as the system spells it.
    static func userAgent(model: String, version: String?) -> String {
        let version = version?.trimmingCharacters(in: .whitespaces)
        return "Patchwork/\(version?.isEmpty == false ? version! : "dev") (\(model))"
    }
    private static var isPreview: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--preview")
        #else
        return false
        #endif
    }
    private static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
    func get<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        #if DEBUG
        if Self.isPreview { return try previewing { try PreviewData.response(path, query: query) } }
        #endif
        return try Self.decode(try await json(path, query: query))
    }
    /// A read that also hands back the bytes it was decoded from, for the one
    /// answer kept on disk between launches (QuiltKeep). Preview has no bytes
    /// to keep, so it hands back none and nothing of it is ever stored.
    func getKeeping<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> (T, Data?) {
        #if DEBUG
        if Self.isPreview { return (try previewing { try PreviewData.response(path, query: query) }, nil) }
        #endif
        let data = try await json(path, query: query)
        return (try Self.decode(data), data)
    }
    #if DEBUG
    /// A fixture's answer, with the fixtures' suspended refusal announced
    /// the way `refusal(status:data:)` announces the network's.
    private func previewing<T>(_ answer: () throws -> T) throws -> T {
        do { return try answer() }
        catch let error as APIError where error == PreviewData.suspendedRefusal {
            Self.announceSuspension(host: base.host())
            throw error
        }
    }
    #endif
    static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try decoder().decode(T.self, from: data) }
        catch { throw APIError.response }
    }
    private func json(_ path: String, query: [URLQueryItem]) async throws -> Data {
        var parts = URLComponents(url: base.appendingPathComponent("api/v1/" + path), resolvingAgainstBaseURL: false)!
        parts.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: parts.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.response }
        guard (200..<300).contains(http.statusCode) else { throw refusal(status: http.statusCode, data: data) }
        return data
    }
    /// A write. Three of them exist — ask for a code, answer it, and let go —
    /// and every one of them needs the two headers the server refuses a
    /// request without: `X-Patchwork-Request` (the quilt's own CSRF gate) and
    /// a JSON content type. A body is encoded snake_case, the way the server
    /// spells its fields.
    func post<T: Decodable>(_ path: String, body: some Encodable) async throws -> T {
        let data = try await postData(path, body: body)
        do { return try Self.decoder().decode(T.self, from: data) }
        catch { throw APIError.response }
    }
    /// The same write where the answer is not read: logging out.
    func postVoid(_ path: String, body: some Encodable) async throws { _ = try await postData(path, body: body) }
    func postVoid(_ path: String) async throws { try await postVoid(path, body: NoBody()) }
    private func postData(_ path: String, body: some Encodable) async throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try await write("POST", path, payload: try encoder.encode(body))
    }
    /// The other two verbs, which arrived with the notifications list: marking
    /// one read is a `PATCH`, dismissing one and clearing the lot are
    /// `DELETE`s. They are the same write as a `POST` in every way that
    /// matters — the quilt's CSRF gate refuses a request without
    /// `X-Patchwork-Request` whatever the method is — so they share its body
    /// rather than growing a second one that could drift out of step with it.
    /// Neither carries a body: the path is the whole of what they say.
    func patchVoid(_ path: String) async throws { _ = try await write("PATCH", path, payload: nil) }
    func deleteVoid(_ path: String) async throws { _ = try await write("DELETE", path, payload: nil) }
    /// A write in any verb that carries a body and reads one back — the
    /// account's `PATCH auth/me` and `DELETE users/me`, whose answers are the
    /// user and a status. The same road as `post`, for the same reason.
    func send<T: Decodable>(_ method: String, _ path: String, body: some Encodable) async throws -> T {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let data = try await write(method, path, payload: try encoder.encode(body))
        do { return try Self.decoder().decode(T.self, from: data) }
        catch { throw APIError.response }
    }
    /// The same write where the answer is not read — a ballot, whose echo
    /// counts what was sent rather than what was stored.
    func sendVoid(_ method: String, _ path: String, body: some Encodable) async throws {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        _ = try await write(method, path, payload: try encoder.encode(body))
    }
    /// A `POST` whose body is already JSON, sent as it is. WebAuthn's fields
    /// are spelled `rawId` and `clientDataJSON`, and the snake-case encoder
    /// every other write uses would rename them into something the server's
    /// parser refuses; the answer comes back raw for the same reason.
    func postJSON(_ path: String, json: Data?) async throws -> Data {
        try await write("POST", path, payload: json ?? Data("{}".utf8))
    }
    /// An answer decoded the way every other answer is, for the callers of
    /// `postJSON` whose answer is an ordinary snake-case object.
    static func decodeAnswer<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try decoder().decode(T.self, from: data) }
        catch { throw APIError.response }
    }
    func patch<T: Decodable>(_ path: String, body: some Encodable) async throws -> T { try await send("PATCH", path, body: body) }
    func put<T: Decodable>(_ path: String, body: some Encodable) async throws -> T { try await send("PUT", path, body: body) }
    func delete<T: Decodable>(_ path: String, body: some Encodable) async throws -> T { try await send("DELETE", path, body: body) }
    /// One request for every non-GET this client makes.
    private func write(_ method: String, _ path: String, payload: Data?) async throws -> Data {
        #if DEBUG
        if Self.isPreview { return Data(try previewing { try PreviewData.write(method, path, body: payload) }.utf8) }
        #endif
        var request = URLRequest(url: Self.requestURL(base: base, path: path))
        request.httpMethod = method
        request.httpBody = payload
        request.setValue("true", forHTTPHeaderField: "X-Patchwork-Request")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.response }
        guard (200..<300).contains(http.statusCode) else { throw refusal(status: http.statusCode, data: data) }
        return data
    }
    /// A non-2xx answer as an error. A suspended account's refusal is also
    /// announced, for the session that holds this quilt's account (see
    /// `QuiltSession.suspensionReported`).
    func refusal(status: Int, data: Data) -> APIError {
        if APIError.saysSuspended(status: status, data: data) { Self.announceSuspension(host: base.host()) }
        return APIError.from(status: status, data: data)
    }
    static func announceSuspension(host: String?) {
        NotificationCenter.default.post(name: .patchworkSuspended, object: nil, userInfo: ["host": host ?? ""])
    }
    /// A write's address. The path may arrive already percent-encoded — a
    /// reaction's emoji rides it as `%E2%9D%A4%EF%B8%8F` — and
    /// `appendingPathComponent` would encode the percent signs a second
    /// time, so the path is set as encoded text: anything already escaped
    /// stays as it is, and anything that still needs escaping is escaped.
    static func requestURL(base: URL, path: String) -> URL {
        let escaped = path.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.union(CharacterSet(charactersIn: "%"))) ?? path
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            return base.appendingPathComponent("api/v1/" + path)
        }
        var prefix = parts.percentEncodedPath
        while prefix.hasSuffix("/") { prefix.removeLast() }
        parts.percentEncodedPath = prefix + "/api/v1/" + escaped
        return parts.url ?? base.appendingPathComponent("api/v1/" + path)
    }
    /// Whether this quilt's host has a session cookie in the jar.
    ///
    /// This is what keeps a signed-out launch signed out: `auth/me` is the one
    /// authenticated read this client makes, and asking it with no cookie
    /// would be a 401 round trip announcing to every quilt that the app
    /// opened. The storage is injectable so the host scoping can be checked
    /// without touching the shared jar.
    func hasSession(in storage: HTTPCookieStorage = .shared) -> Bool {
        #if DEBUG
        if Self.isPreview { return PreviewData.signedIn }
        #endif
        return Self.hasSession(for: base, in: storage)
    }
    /// The same check as a value: is there a `patchwork_session` cookie this
    /// URL would be sent? `cookies(for:)` applies the cookie's own domain,
    /// path and Secure rules, so a cookie set by one quilt is invisible here
    /// to every other.
    static func hasSession(for url: URL, in storage: HTTPCookieStorage) -> Bool {
        (storage.cookies(for: url) ?? []).contains { $0.name == sessionCookie }
    }
    /// Forget this quilt's session, and only this quilt's.
    func clearSession(in storage: HTTPCookieStorage = .shared) {
        #if DEBUG
        if Self.isPreview { PreviewData.signOut(); return }
        #endif
        Self.clearSession(for: base, in: storage)
    }
    static func clearSession(for url: URL, in storage: HTTPCookieStorage) {
        for cookie in storage.cookies(for: url) ?? [] { storage.deleteCookie(cookie) }
    }
    /// The same feed with bounds already resolved to instants — what the date
    /// presets produce. `from`/`to` travel as instants, never bare dates: the
    /// server compares `starts_at` as text, so a bare date as `to` would drop
    /// the day it names.
    func events(slug: String? = nil, after: String? = nil, limit: Int = 30, fromInstant: String?, toInstant: String? = nil, scope: String? = nil) async throws -> EventPage {
        var query = Self.eventsQuery(slug: slug, after: after, limit: limit, scope: scope)
        if let fromInstant, !fromInstant.isEmpty { query.append(URLQueryItem(name: "from", value: fromInstant)) }
        if let toInstant, !toInstant.isEmpty { query.append(URLQueryItem(name: "to", value: toInstant)) }
        return try await get("events", query: query)
    }
    func events(slug: String? = nil, after: String? = nil, limit: Int = 30, from: Date? = nil, to: Date? = nil, includePast: Bool = false, scope: String? = nil) async throws -> EventPage {
        try await get("events", query: Self.eventsQuery(slug: slug, after: after, limit: limit, from: from, to: to, includePast: includePast, scope: scope))
    }
    /// The events query, built apart from the request so the gates a patch's
    /// calendar turns on can be checked without a network. `from` keeps a
    /// section headed "Upcoming" from holding last month; `include_past`
    /// drops that bound, and `to` is what turns the dropped bound into a
    /// deliberate request for what already happened. The server orders
    /// events oldest first and pages forward, so asking for the whole
    /// calendar at once hands a busy venue its own history before tonight —
    /// which is why the two halves are asked for separately. `scope` is the
    /// quilt's lens (`my` while the reader is in My Quilt) and travels only
    /// when asked for, so every public read stays exactly what it was.
    static func eventsQuery(slug: String?, after: String? = nil, limit: Int = 30, from: Date? = nil, to: Date? = nil, includePast: Bool = false, scope: String? = nil) -> [URLQueryItem] {
        var query = [URLQueryItem(name: "limit", value: String(limit))]
        if let slug { query.append(URLQueryItem(name: "node_slug", value: slug)) }
        if let from { query.append(URLQueryItem(name: "from", value: ISO8601DateFormatter().string(from: from))) }
        if let to { query.append(URLQueryItem(name: "to", value: ISO8601DateFormatter().string(from: to))) }
        if includePast { query.append(URLQueryItem(name: "include_past", value: "true")) }
        if let after, !after.isEmpty { query.append(URLQueryItem(name: "after", value: after)) }
        if let scope, !scope.isEmpty { query.append(URLQueryItem(name: "scope", value: scope)) }
        return query
    }
    /// The same feed, narrowed to the patches the reader actually holds an
    /// active row on. It is the first read this client makes that is *about*
    /// the reader rather than about the quilt, which is why it carries
    /// `scope=my` and why nothing asks for it while signed out.
    func myEvents(from: Date, limit: Int = 20) async throws -> EventPage {
        try await get("events", query: Self.myEventsQuery(from: from, limit: limit))
    }
    /// Built apart from the request, like every other query here, so the one
    /// this client sends about a person can be checked without a network.
    /// `from` travels as an instant for the same reason every other bound
    /// does: the server compares `starts_at` as text.
    static func myEventsQuery(from: Date, limit: Int = 20) -> [URLQueryItem] {
        [
            URLQueryItem(name: "scope", value: "my"),
            URLQueryItem(name: "from", value: ISO8601DateFormatter().string(from: from)),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
    }
    /// One event as a calendar file, exactly as the quilt serves it to the
    /// web. Nothing here parses it — it is handed straight to a share sheet.
    func eventCalendar(_ id: String) async throws -> Data {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview") { return PreviewData.calendarFile(id) }
        #endif
        return try await data("events/\(id)/event.ics")
    }
    /// A patch's standing calendar, for a reader who wants every night rather
    /// than one: `webcal:` hands the subscription to the Calendar app, and the
    /// RSS feed is for everybody else's reader.
    func subscriptionURL(slug: String) -> URL? {
        guard var parts = URLComponents(url: base.appendingPathComponent("api/v1/nodes/\(slug)/events.ics"), resolvingAgainstBaseURL: false) else { return nil }
        parts.scheme = "webcal"
        return parts.url
    }
    func feedURL(slug: String) -> URL { base.appendingPathComponent("api/v1/nodes/\(slug)/events.rss") }
    func webURL(_ path: String) -> URL { base.appendingPathComponent(path) }
    /// A public API address, for the feeds a reader hands to another app.
    func apiURL(_ path: String) -> URL { base.appendingPathComponent("api/v1/" + path) }
    /// The same address a calendar app subscribes to. `webcal` is what hands
    /// an ICS feed to Calendar rather than downloading it once.
    func subscriptionURL(_ path: String) -> URL? {
        var parts = URLComponents(url: apiURL(path), resolvingAgainstBaseURL: false)
        parts?.scheme = "webcal"
        return parts?.url
    }
    /// Raw bytes, for the quilt's icon. Preview data serves one image, the
    /// quilt's own, so the tab bar looks the same over fixtures as over a quilt.
    func data(_ path: String) async throws -> Data {
        #if DEBUG
        if Self.isPreview {
            if path == "instance/icon" { return PreviewData.icon() }
            throw APIError.status(404)
        }
        #endif
        let (data, response) = try await Self.session.data(for: URLRequest(url: base.appendingPathComponent("api/v1/" + path)))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw APIError.response }
        return data
    }
    /// Raw bytes with the headers they came with, for the two files a reader
    /// takes away — the personal export and the member seamrip. The quilt
    /// names each file in `Content-Disposition`, and the name is the one
    /// thing the bytes cannot say about themselves. A refusal is read the way
    /// every other one is, so a 401 is still the signed-out state.
    func download(_ path: String) async throws -> Download {
        #if DEBUG
        if Self.isPreview { return try previewing { try PreviewData.download(path) } }
        #endif
        var request = URLRequest(url: base.appendingPathComponent("api/v1/" + path))
        // A seamrip is a whole quilt; the request timeout is not its budget.
        request.timeoutInterval = 120
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.response }
        guard (200..<300).contains(http.statusCode) else { throw refusal(status: http.statusCode, data: data) }
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let key = key as? String, let value = value as? String { headers[key.lowercased()] = value }
        }
        return Download(data: data, headers: headers)
    }
}

extension Notification.Name {
    /// Some quilt refused a request because the account is suspended. The
    /// `host` in its user info says which quilt.
    static let patchworkSuspended = Notification.Name("patchworkSuspended")
}

/// A file the quilt handed over, and what it said about it.
struct Download: Equatable {
    let data: Data
    /// Lowercased names, because HTTP's are case-insensitive and a proxy is
    /// free to respell them.
    let headers: [String: String]
    var filename: String? { headers["content-disposition"].flatMap(Self.filename(fromDisposition:)) }
    /// The name in `attachment; filename="…"`, quoted or bare, with any path
    /// in it thrown away: the name is only ever a file in the app's own
    /// temporary directory, never a place to write to.
    static func filename(fromDisposition value: String) -> String? {
        for part in value.split(separator: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces)
            guard pair.lowercased().hasPrefix("filename=") else { continue }
            var name = String(pair.dropFirst("filename=".count)).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("\""), name.hasSuffix("\""), name.count >= 2 { name = String(name.dropFirst().dropLast()) }
            name = (name as NSString).lastPathComponent
            guard !name.isEmpty, name != ".", name != ".." else { return nil }
            return name
        }
        return nil
    }
}

/// A POST with nothing to say — `auth/logout`.
struct NoBody: Encodable {}

/// The whole of what this client can do with an account: ask a quilt to email
/// a code, answer it, choose a username the first time, read back who that
/// made you, and let go. Every one of them is on the quilt the reader chose;
/// there is no central anything.
extension PatchworkAPI {
    /// "Email me a code." The quilt answers 200 whether or not the address has
    /// an account — it will not tell a stranger who is registered — and 400
    /// only when the address is not an address.
    func requestCode(email: String) async throws {
        try await postVoid("auth/magic-link", body: ["email": email.trimmingCharacters(in: .whitespacesAndNewlines)])
    }
    /// The code, answered. Two 200s mean two different things: a user, or a
    /// handoff to choosing a username.
    func verify(email: String, code: String) async throws -> SignInOutcome {
        let response: SignInResponse = try await post(
            "auth/magic-link/verify",
            body: ["email": email.trimmingCharacters(in: .whitespacesAndNewlines), "code": SignInFlow.normalize(code: code)]
        )
        return try response.outcome()
    }
    /// The second half of a first sign-in.
    func signUp(token: String, username: String, displayName: String) async throws -> User {
        let response: SignInResponse = try await post("auth/signup", body: SignUpBody(token: token, username: username, displayName: displayName))
        guard let user = response.user else { throw APIError.response }
        return user
    }
    /// Who the cookie says this is. 401 — the signed-out answer — arrives as
    /// `APIError.unauthenticated` rather than as a status to report.
    func account() async throws -> User {
        let response: SignInResponse = try await get("auth/me")
        guard let user = response.user else { throw APIError.response }
        return user
    }
    func signOut() async throws { try await postVoid("auth/logout") }
}

private struct SignUpBody: Encodable {
    let token: String
    let username: String
    /// Optional to the person, always sent: the server takes an empty string.
    let displayName: String
}


@MainActor final class QuiltStore: ObservableObject {
    @Published var saved: [Quilt] = []
    @Published var selected: Quilt?
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        if Self.previewing {
            // Preview keeps to its own fictional quilts: the device's saved
            // list is neither read nor written. It never reopens a quilt on
            // its own, except for a launch that resumes the previous one,
            // which is the only way a test can see a cold launch go
            // straight to the quilt.
            if ProcessInfo.processInfo.arguments.contains("--preview-resume"),
               let data = defaults.data(forKey: Self.previewKey) {
                selected = try? JSONDecoder().decode(Quilt.self, from: data)
            }
            return
        }
        #endif
        if let data = defaults.data(forKey: Self.savedKey),
           let quilts = try? JSONDecoder().decode([Quilt].self, from: data) {
            saved = quilts.filter { (try? QuiltAddress.parse($0.url.absoluteString)) != nil }
        }
        // The quilt used last is where the app opens. `saved` is most recent
        // first, so that is its head; with nothing saved, onboarding asks.
        selected = saved.first
    }
    func connect(_ quilt: Quilt) {
        #if DEBUG
        if Self.previewing {
            selected = quilt
            if let data = try? JSONEncoder().encode(quilt) { defaults.set(data, forKey: Self.previewKey) }
            return
        }
        #endif
        // Most recent first: the quilt you just used is the one you will
        // want next time, so it goes to the top rather than the foot.
        saved.removeAll { $0.id == quilt.id }
        saved.insert(quilt, at: 0)
        persist()
        selected = quilt
    }
    /// Onboarding's answer: every quilt the reader picked is kept, in the
    /// order they were offered, and the first of them opens.
    func adopt(_ quilts: [Quilt]) {
        guard let first = quilts.first else { return }
        if !Self.previewing {
            saved.removeAll { quilt in quilts.contains { $0.id == quilt.id } }
            saved.insert(contentsOf: quilts, at: 0)
            persist()
        }
        connect(first)
    }
    /// Forgets a saved quilt. Its session cookie stays the quilt's business
    /// and is not touched; forgetting the open quilt moves to the next saved
    /// one, or back to onboarding when none is left.
    /// A link into a quilt's website, handed over by the system. It opens on
    /// that quilt — switching to it, or keeping it, which a link someone
    /// tapped is reason enough to do — and waits in `incoming` for the quilt's
    /// home to follow it.
    @Published var incoming: URL?
    func receive(_ url: URL) {
        guard let host = url.host()?.lowercased(), let origin = URL(string: "https://\(host)\(url.port.map { ":\($0)" } ?? "")") else { return }
        let known = (saved + Quilt.directory).first { $0.url.host()?.lowercased() == host && $0.url.port == url.port }
        let quilt = known ?? Quilt(url: origin, name: host)
        if selected?.id != quilt.id { connect(quilt) }
        else if !Self.previewing, !saved.contains(where: { $0.id == quilt.id }) { adopt([quilt]) }
        incoming = url
    }
    func forget(_ quilt: Quilt) {
        QuiltKeep.forget(quilt)
        saved.removeAll { $0.id == quilt.id }
        persist()
        if selected?.id == quilt.id { selected = saved.first }
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: Self.savedKey) }
    }
    private static let savedKey = "savedQuilts"
    private static let previewKey = "preview-selected-quilt"
    private static var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("--preview")
        #else
        false
        #endif
    }
}
