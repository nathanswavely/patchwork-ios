// SPDX-License-Identifier: MPL-2.0
import XCTest
@testable import Patchwork

/// The cloth against the web's: the numbers here are node runs of
/// quiltCloth.js and quiltGap.js over a 76-unit cell.
final class QuiltClothTests: XCTestCase {
    func testTheNoiseIsTheWebs() {
        XCTAssertEqual(QuiltCloth.hash(0, 0, 101), 0.007053, accuracy: 1e-9)
        XCTAssertEqual(QuiltCloth.hash(3, 7, 103), 0.951331, accuracy: 1e-9)
        XCTAssertEqual(QuiltCloth.hash(-2, 5, 61), 0.15983, accuracy: 1e-9)
        XCTAssertEqual(QuiltCloth.height(0, 0), 0.21084069265681193, accuracy: 1e-9)
        XCTAssertEqual(QuiltCloth.height(4.25, 7.5), -0.18255388369845704, accuracy: 1e-9)
    }

    func testATileIsCutWhereTheWebCutsIt() {
        let lattice = QuiltCloth.Lattice()
        // col, row, size, rotation, inset, u, v, and where the web puts it.
        let cases: [(Int, Int, Int, Int, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (0, 0, 1, 0, 0, 0, 0, -2.029245621241519, 0.29491007626905336),
            (0, 0, 1, 0, 0, 1, 0, 76.4381642037442, 0.989518117489924),
            (0, 0, 1, 0, 0, 0.5, 0.25, 37.488768042442004, 19.84760925470513),
            (0, 0, 1, 0, 0, 1, 1, 76.74619251558356, 77.03459751704352),
            (3, 5, 2, 90, 2.5, 0, 0, 377.23071101936085, 384.04158826868536),
            (3, 5, 2, 90, 2.5, 1, 0, 379.01347391973366, 529.2922977768667),
            (3, 5, 2, 90, 2.5, 0.5, 0.25, 340.8035275019289, 456.3615961606539),
            (3, 5, 2, 90, 2.5, 1, 1, 229.8302937676248, 530.6954910623583),
            (7, 1, 4, 270, 4, 0, 0, 535.6556187794898, 377.00025898856467),
            (7, 1, 4, 270, 4, 1, 0, 536.0838113209633, 80.54073761116825),
            (7, 1, 4, 270, 4, 0.5, 0.25, 610.5784903944312, 226.7448333135823),
            (7, 1, 4, 270, 4, 1, 1, 832.9811716993838, 79.13268628714603),
        ]
        for c in cases {
            let p = lattice.place(CGPoint(x: c.5, y: c.6), col: c.0, row: c.1, size: c.2, rotation: c.3, inset: c.4 / 76)
            XCTAssertEqual(p.x * 76, c.7, accuracy: 1e-6, "\(c)")
            XCTAssertEqual(p.y * 76, c.8, accuracy: 1e-6, "\(c)")
        }
    }

    func testTheGapOpensAtFivePointsAndGrowsCloseUp() {
        func points(_ cell: CGFloat) -> CGFloat { QuiltCloth.inset(tier: QuiltCloth.tier(cell: cell)) * 2 * cell }
        XCTAssertEqual(points(60), 5, accuracy: 0.001)
        XCTAssertEqual(points(240), 5 * (240.0 / 90).squareRoot(), accuracy: 0.001)
        XCTAssertEqual(QuiltCloth.tier(cell: 70), QuiltCloth.tier(cell: 60), "a small zoom is a transform, not a re-cut")
        XCTAssertNotEqual(QuiltCloth.tier(cell: 120), QuiltCloth.tier(cell: 60))
        for cell in stride(from: CGFloat(23), through: 456, by: 7) { XCTAssertGreaterThan(points(cell), 3) }
    }

    func testNeighboursNeverMeet() {
        let lattice = QuiltCloth.Lattice()
        let inset = QuiltCloth.inset(tier: QuiltCloth.openingCell)
        for row in 0..<20 { for col in 0..<20 {
            let left = lattice.place(CGPoint(x: 1, y: 0.5), col: col, row: row, size: 1, rotation: 0, inset: inset)
            let right = lattice.place(CGPoint(x: 0, y: 0.5), col: col + 1, row: row, size: 1, rotation: 0, inset: inset)
            XCTAssertGreaterThan(right.x - left.x, inset, "\(col),\(row)")
        } }
    }

    func testAFabricAlwaysWearsOneWeave() {
        XCTAssertEqual(QuiltCloth.weave(for: "#a0430a"), 0)
        XCTAssertEqual(QuiltCloth.weave(for: "#ffffff"), 1)
        XCTAssertEqual(QuiltCloth.weave(for: "#E3480B"), 2)
        XCTAssertEqual(QuiltCloth.grain("#151820"), 1.229588823529412, accuracy: 1e-9)
        XCTAssertEqual(QuiltCloth.swatches.count, 3)
    }

    func testAMarkIsShadedOnlyWhereItWouldBeLost() {
        XCTAssertTrue(QuiltMarks.needsShadow(glyph: "#ffffff", on: ["#ffffff"]))
        XCTAssertFalse(QuiltMarks.needsShadow(glyph: "#ffffff", on: ["#151820"]))
        XCTAssertFalse(QuiltMarks.needsShadow(glyph: QuiltInk.heart, on: ["#ffffff"]), "a dark wash sinks a dark glyph")
        // The corner a turned block shows is not the corner it was drawn with.
        let block = [QuiltBlocks.Cut(points: QuiltBlocks.rect(0, 0, 1, 1), hex: "#ffffff"),
                     QuiltBlocks.Cut(points: QuiltBlocks.rect(0, 0, 0.5, 0.5), hex: "#151820")]
        XCTAssertEqual(QuiltMarks.fabrics(under: .topLeft, of: block, rotation: 0), ["#151820"])
        XCTAssertEqual(QuiltMarks.fabrics(under: .topLeft, of: block, rotation: 90), ["#ffffff"])
        XCTAssertEqual(QuiltMarks.fabrics(under: .bottomRight, of: block, rotation: 180), ["#151820"])
    }

    func testARepeatingEventSizesATileOnce() throws {
        let decoder = JSONDecoder(); decoder.keyDecodingStrategy = .convertFromSnakeCase
        func patch(_ json: String) throws -> Patch { try decoder.decode(Patch.self, from: Data(json.utf8)) }
        XCTAssertEqual(try patch(#"{"id":"1","name":"A","slug":"a","follower_count":3,"event_count":30,"sizing_event_count":1}"#).activity, 2)
        XCTAssertEqual(try patch(#"{"id":"1","name":"A","slug":"a","follower_count":3,"event_count":30}"#).activity, 31, "an older quilt sizes as before")
    }
}
