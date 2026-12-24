// SPDX-License-Identifier: MPL-2.0

#if DEBUG
import Foundation

/// The sample quilt's help requests, on a `--preview-help` launch alone, so
/// that no other launch's profiles grow a section. The Repair Cafe, where
/// the reader is a member, has asked them to help with one; with
/// `--preview-admin` the Film Club has a request and a volunteer waiting on
/// them; Common Thread takes volunteers from anybody.
enum HelpPreviewData {
    static let on = ProcessInfo.processInfo.arguments.contains("--preview-help")
    private static let me = "demo-user"
    static func takes(_ slug: String) -> Bool { on && ["extra-6", "extra-7", "common-thread"].contains(slug) }

    private static let areas = [["id": "area-north", "name": "North side"], ["id": "area-south", "name": "South side"]]
    private static let kind: [String: Any] = [
        "id": "kind-errands", "name": "Errands and lifts", "description": "A trip to the shop, or a lift to an appointment.",
        "guidelines_ask": "Ask at least two days ahead if you can.", "guidelines_volunteer": "You need your own way of getting about.",
        "active": true, "questions": [["id": "q-when", "prompt": "When are you usually free?", "required": true]],
    ]
    private static func person(_ id: String, _ name: String, accepted: Bool = false, given: Bool = false) -> [String: Any] {
        ["user_id": id, "username": id, "display_name": name, "accepted": accepted, "given": given]
    }

    private struct Request {
        let id: String
        let slug: String
        var description: String
        var address = ""
        var areaName: String? = nil
        var wantedAt: String? = nil
        var hands = 1
        /// Nil is the patch's own; "me" is the reader's.
        var who: String? = nil
        var contact = ""
        var mine = false
        var state = "received"
        var declined = ""
        var helpers: [(id: String, name: String, accepted: Bool, given: Bool)] = []
    }
    private static var serial = 0
    private static var requests = [
        Request(id: "help-lift", slug: "extra-6", description: "A lift to the clinic and back.", address: "12 Sample Street", areaName: "North side",
                wantedAt: "2027-01-12", who: "Imani Osei", contact: "555 0100", state: "open", helpers: [(me, "Sample Reader", false, false)]),
        Request(id: "help-shop", slug: "extra-7", description: "A weekly shop while I’m on crutches.", address: "4 Example Row", areaName: "South side",
                who: "Rowan Hale", contact: "rowan@example.org"),
    ]
    private static var asks: [String: [String: Any]] = [
        "extra-6": ["kind_id": "kind-errands", "kind_name": "Errands and lifts", "closed": false, "paused": false,
                    "areas": [["id": "va-1", "area_id": "area-north", "area_name": "North side", "status": "active"]],
                    "answers": [["question_id": "q-when", "prompt": "When are you usually free?", "answer": "Weekday mornings."]]],
    ]
    private static var queue: [[String: Any]] = ["North side", "South side"].enumerated().map { index, area in
        ["id": "va-dee-\(index)", "kind_id": "kind-errands", "kind_name": "Errands and lifts", "area_id": index == 0 ? "area-north" : "area-south",
         "area_name": area, "status": "pending", "user_id": "deemarsh", "username": "deemarsh", "display_name": "Dee Marsh", "is_member": false,
         "paused": false, "kind_closed": false, "declined_before": false,
         "answers": [["question_id": "q-when", "prompt": "When are you usually free?", "answer": "Most evenings."]]]
    }

    private static func json(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// One request as the reader holds it, by the server's own rule.
    private static func shape(_ r: Request, role: String?) -> [String: Any] {
        let helper = r.helpers.first { $0.id == me }
        let closed = ["confirmed", "declined", "withdrawn"].contains(r.state)
        let view = r.mine ? "own" : role == "admin" ? "coordinating"
            : helper?.accepted != true ? "offered" : helper?.given == true || closed ? "helped" : "helping"
        let open = r.state == "open", runs = view == "coordinating"
        var object: [String: Any] = [
            "id": r.id, "view": view, "kind_name": "Errands and lifts", "area_name": r.areaName.map { $0 as Any } ?? NSNull(), "state": r.state,
            "description": r.description, "wanted_at": r.wantedAt.map { $0 as Any } ?? NSNull(), "wanted_until": NSNull(), "hands_wanted": r.hands,
            "erased": false, "for_patch": r.who == nil && !r.mine, "unfilled": r.helpers.filter(\.accepted).count < r.hands,
            "can": ["review": runs && r.state == "received", "decline": runs && (open || r.state == "received"), "assign": runs && open,
                    "accept": helper != nil && helper?.accepted == false && open, "decline_offer": helper != nil && helper?.given == false && open,
                    "mark_given": helper?.accepted == true && helper?.given == false && open,
                    "confirm": r.state == "given" && r.mine, "not_done": r.state == "given" && r.mine,
                    "withdraw": (r.mine || (runs && r.who == nil)) && (open || r.state == "received")],
        ]
        if ["own", "helping", "coordinating"].contains(view) {
            object["address"] = r.address
            object["helpers"] = r.helpers.filter { runs || $0.accepted }.map { person($0.id, $0.name, accepted: $0.accepted, given: $0.given) }
        }
        if ["own", "coordinating"].contains(view) { object["declined_message"] = r.declined }
        if ["helping", "coordinating"].contains(view) {
            object["recipient"] = r.who.map { ["name": $0, "contact": r.contact, "is_member": true] as [String: Any] } ?? NSNull()
        }
        if let helper { object["my_help"] = ["accepted": helper.accepted, "given": helper.given] }
        if runs && open { object["candidates"] = [person("kofi", "Kofi Adu"), person("imani", "Imani Osei")].filter { row in !r.helpers.contains { $0.id == row["user_id"] as? String } } }
        return object
    }

    static func read(_ path: String, query: [URLQueryItem], signedIn: Bool, role: (String) -> String?) throws -> String? {
        let parts = path.split(separator: "/").map(String.init)
        if parts.count == 3, parts[0] == "help", parts[1] == "requests" {
            guard let r = requests.first(where: { $0.id == parts[2] }), reads(r, role(r.slug)) else { throw APIError.message("not found", status: 404) }
            return json(shape(r, role: role(r.slug)))
        }
        guard parts.count >= 3, parts[0] == "nodes", parts[2] == "help" else { return nil }
        let slug = parts[1], role = role(slug)
        guard takes(slug) else { throw APIError.message("not found", status: 404) }
        let member = role == "member" || role == "admin"
        func value(_ name: String) -> String { query.first { $0.name == name }?.value ?? "" }
        switch Array(parts.dropFirst(3)) {
        case []:
            guard role == "admin" else { throw APIError.message("not found", status: 404) }
            return json(["kinds": [kind], "areas": areas])
        case ["volunteering"]:
            return json(["kinds": [kind], "areas": areas, "mine": asks[slug].map { [$0] } ?? [],
                         "viewer": ["signed_in": signedIn, "member": member, "banned": false, "coordinates": role == "admin"]])
        case ["asking"]:
            guard member else { throw APIError.message("This is for members of the patch.", status: 403) }
            return json(["kinds": [kind], "areas": areas, "viewer": ["member": true, "may_ask": true]])
        case ["volunteers"]:
            guard role == "admin" else { throw APIError.message("not found", status: 404) }
            let status = value("status")
            let people = { (state: String) in Set(queue.filter { $0["status"] as? String == state }.compactMap { $0["user_id"] as? String }).count }
            return json(["items": queue.filter { $0["status"] as? String == status }, "next_cursor": "",
                         "counts": ["pending_people": people("pending"), "active_people": people("active")]])
        case ["requests"]:
            guard role == "admin" else { throw APIError.message("not found", status: 404) }
            let here = requests.filter { $0.slug == slug && !$0.mine }, state = value("state")
            var counts: [String: Int] = [:]
            for r in here { counts[r.state, default: 0] += 1 }
            return json(["items": here.filter { state == "all" || $0.state == state }.map { shape($0, role: role) }, "next_cursor": "", "counts": counts])
        case ["requests", "mine"]:
            guard member else { throw APIError.message("This is for members of the patch.", status: 403) }
            let here = requests.filter { $0.slug == slug }
            return json(["asked": here.filter(\.mine).map { shape($0, role: role) },
                         "helping": here.filter { r in r.helpers.contains { $0.id == me } }.map { shape($0, role: "member") }])
        default: throw APIError.status(404)
        }
    }

    private static func reads(_ r: Request, _ role: String?) -> Bool {
        r.mine || role == "admin" || r.helpers.contains { $0.id == me }
    }

    static func write(_ method: String, _ path: String, fields: [String: Any], signedIn: Bool, role: (String) -> String?) throws -> String? {
        let parts = path.split(separator: "/").map(String.init)
        guard on, parts.count >= 3, parts[0] == "help" || (parts[0] == "nodes" && parts[2] == "help") else { return nil }
        guard signedIn else { throw APIError.unauthenticated }
        if parts[0] == "help" {
            guard parts.count == 4, let at = requests.firstIndex(where: { $0.id == parts[2] }), reads(requests[at], role(requests[at].slug)) else {
                throw APIError.message("not found", status: 404)
            }
            let mine = requests[at].helpers.firstIndex { $0.id == me }
            switch parts[3] {
            case "review":
                requests[at].state = fields["action"] as? String == "open" ? "open" : "declined"
                requests[at].declined = (fields["message"] as? String) ?? ""
            case "helpers":
                let ids = (fields["user_ids"] as? [String]) ?? []
                guard ids.count <= requests[at].hands else {
                    throw APIError.message("This request wants \(requests[at].hands), so at most \(requests[at].hands) can be on it.", status: 400)
                }
                let names = ["kofi": "Kofi Adu", "imani": "Imani Osei", me: "Sample Reader"], before = requests[at].helpers
                requests[at].helpers = ids.map { id in before.first { $0.id == id } ?? (id, names[id] ?? id, false, false) }
            case "accept": if let mine { requests[at].helpers[mine].accepted = true }
            case "decline":
                requests[at].helpers.removeAll { $0.id == me }
                return #"{"status":"declined"}"#
            case "given":
                if let mine { requests[at].helpers[mine].given = true }
                requests[at].state = "given"
            case "confirm": requests[at].state = "confirmed"
            case "not-done": requests[at].state = "open"
            case "withdraw": requests[at].state = "withdrawn"
            default: throw APIError.status(404)
            }
            return json(shape(requests[at], role: role(requests[at].slug)))
        }
        let slug = parts[1]
        guard takes(slug) else { throw APIError.message("not found", status: 404) }
        if parts.count == 4, parts[3] == "requests" { return try ask(slug, fields) }
        if parts.count == 6, parts[3] == "volunteer-areas", let at = queue.firstIndex(where: { $0["id"] as? String == parts[4] }) {
            let yes = fields["answer"] as? String == "approve", who = queue[at]["user_id"] as? String
            queue[at]["status"] = yes ? "active" : "declined"
            if yes { for index in queue.indices where queue[index]["user_id"] as? String == who { queue[index]["is_member"] = true } }
            return json(queue[at])
        }
        guard parts.count >= 6, parts[3] == "kinds", parts[5] == "volunteer" else { throw APIError.status(404) }
        if parts.count == 7 {
            guard asks[slug] != nil else { throw APIError.message("not found", status: 404) }
            asks[slug]!["paused"] = fields["paused"] as? Bool == true
            return json(asks[slug]!)
        }
        if method == "DELETE" { asks[slug] = nil; return #"{"status":"stepped_back"}"# }
        let before = (asks[slug]?["areas"] as? [[String: Any]]) ?? []
        let rows = ((fields["area_ids"] as? [String]) ?? []).map { id -> [String: Any] in
            before.first { $0["area_id"] as? String == id }
                ?? ["id": "va-\(id)", "area_id": id, "area_name": areas.first { $0["id"] == id }?["name"] ?? "", "status": "pending"]
        }
        let answers = ((fields["answers"] as? [[String: Any]]) ?? []).map { $0.merging(["prompt": "When are you usually free?"]) { $1 } }
        asks[slug] = ["kind_id": "kind-errands", "kind_name": "Errands and lifts", "closed": false, "paused": asks[slug]?["paused"] as? Bool ?? false,
                      "areas": rows, "answers": answers, "visible": fields["visible"] as? Bool ?? true]
        return json(asks[slug]!)
    }

    private static func ask(_ slug: String, _ fields: [String: Any]) throws -> String {
        guard let words = fields["description"] as? String, !words.isEmpty else { throw APIError.message("say what is needed", status: 400) }
        let who = fields["for"] as? [String: Any], forPatch = fields["for_patch"] as? Bool == true
        let days = (fields["dates"] as? [String]).map { $0.map(Optional.some) } ?? [fields["wanted_at"] as? String]
        let made = days.map { day -> Request in
            serial += 1
            return Request(id: "help-new-\(serial)", slug: slug, description: words, address: (fields["address"] as? String) ?? "",
                           areaName: areas.first { $0["id"] == fields["area_id"] as? String }?["name"], wantedAt: day, hands: (fields["hands_wanted"] as? Int) ?? 1,
                           who: who?["name"] as? String, contact: (who?["contact"] as? String) ?? "", mine: who == nil && !forPatch,
                           state: who == nil && !forPatch ? "received" : "open")
        }
        requests += made
        let shaped = made.map { shape($0, role: $0.mine ? "member" : "admin") }
        return json(shaped.count == 1 ? shaped[0] : ["group_id": "group-\(serial)", "requests": shaped])
    }
}
#endif
