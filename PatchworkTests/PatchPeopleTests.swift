// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import Patchwork

/// A patch's locations, its invitations, and a person's own settings in it.
final class PatchPeopleTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: Data(json.utf8))
    }
    private func object<T: Encodable>(_ value: T) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    // MARK: Locations

    func testTheListBesideTheNodeIsThePatchsPlaces() throws {
        let answer: PatchResponse = try decode(#"""
        {"node":{"id":"p","name":"Studio","slug":"studio","address":"12 Example Street"},"is_unclaimed":false,
         "locations":[{"id":"","label":"","address":"12 Example Street","latitude":40.0,"longitude":-76.3},
                      {"id":"b","label":"Kiln shed","address":"","latitude":null,"longitude":null}]}
        """#)
        XCTAssertEqual(answer.patch.places.map(\.name), ["12 Example Street", "Kiln shed"])
        XCTAssertEqual(answer.patch.places.map(\.detail), ["On the map", "Not on the map"])
    }

    func testAnOlderQuiltsOneAddressIsOnePlace() throws {
        let answer: PatchResponse = try decode(#"{"node":{"id":"p","name":"Studio","slug":"studio","address":"12 Example Street"},"is_unclaimed":false}"#)
        XCTAssertEqual(answer.patch.places.count, 1)
        XCTAssertNil(answer.patch.locations, "so the form keeps its one address field")
        let bare: PatchResponse = try decode(#"{"node":{"id":"p","name":"Studio","slug":"studio"},"is_unclaimed":false}"#)
        XCTAssertTrue(bare.patch.places.isEmpty)
    }

    func testTheListSentKeepsIdsAndStatesBothHalvesOfAMissingMarker() throws {
        let body = try object(LocationsBody([
            PatchLocation(id: "", label: " Studio ", address: "12 Example Street", latitude: 40, longitude: -76),
            PatchLocation(id: "b", label: "Shed", address: "40 Example Lane"),
        ]))
        let rows = try XCTUnwrap(body["locations"] as? [[String: Any]])
        XCTAssertNil(rows[0]["id"], "the first has no row of its own")
        XCTAssertEqual(rows[0]["label"] as? String, "Studio")
        XCTAssertEqual(rows[1]["id"] as? String, "b")
        XCTAssertTrue(rows[1]["latitude"] is NSNull)
        XCTAssertTrue(rows[1]["longitude"] is NSNull)
    }

    func testChangingTheListIsNotAnEditToTheAddress() throws {
        let answer: PatchResponse = try decode(#"{"node":{"id":"p","name":"Studio","slug":"studio","address":"A"},"is_unclaimed":false,"locations":[{"id":"","label":"","address":"A","latitude":null,"longitude":null}]}"#)
        let original = PatchDraft(editing: answer.patch)
        var draft = original
        XCTAssertNil(draft.locationChange(from: original))
        draft.locations?.append(PatchLocation(label: "Shed", address: "B"))
        XCTAssertEqual(draft.locationChange(from: original)?.count, 2)
    }

    // MARK: Invitations

    func testAddressesPastedFromAMailAppAreSentOnceEach() {
        XCTAssertEqual(PatchInvites.addresses("Ana@example.org, bo@example.org;\nana@example.org  "), ["ana@example.org", "bo@example.org"])
        XCTAssertEqual(PatchInvites.addresses(" \n"), [])
    }

    func testOnlyThisQuiltsJoinLinkIsRead() {
        let token = { PatchInvites.token($0, quiltHost: "quilt.example.org") }
        XCTAssertEqual(token(" https://quilt.example.org/join/abc_1 "), "abc_1")
        XCTAssertEqual(token("quilt.example.org/join/abc"), "abc")
        XCTAssertNil(token("https://elsewhere.example.org/join/abc"))
        XCTAssertNil(token("https://quilt.example.org/patches/abc"))
        XCTAssertNil(token("https://quilt.example.org/join/"))
    }

    func testTheOpeningSentenceCountsOneMember() throws {
        let one: PatchInvitation = try decode(#"{"invited_by":"Rowan","node":{"slug":"s","name":"Studio","member_count":1},"viewer_standing":""}"#)
        XCTAssertEqual(one.opening(quilt: "Our Quilt"), "Rowan invited you. Studio is a patch on Our Quilt with 1 member.")
        let many: PatchInvitation = try decode(#"{"node":{"slug":"s","name":"Studio","member_count":4}}"#)
        XCTAssertEqual(many.opening(quilt: "Our Quilt"), "Studio is a patch on Our Quilt with 4 members.")
    }

    // MARK: A person in a patch

    func testAMembershipCarriesTheNameAndTitleHere() throws {
        let row: Membership = try decode(#"""
        {"id":"m","node_id":"p","role":"member","status":"active","visible":true,"node_name":"Studio","node_slug":"studio",
         "patch_name":"Bee","title":"Booking","title_declined":false}
        """#)
        XCTAssertEqual(row.patchName, "Bee")
        XCTAssertEqual(row.title, "Booking")
    }

    func testAProfileRowsTitleIsNotThePatchsName() throws {
        let row: PersonMembership = try decode(#"{"node_id":"p","node_slug":"studio","node_name":"Studio","role":"admin","joined_at":"","title":"Booking"}"#)
        XCTAssertEqual(row.title, "Studio")
        XCTAssertEqual(row.label, "Booking")
    }
}
