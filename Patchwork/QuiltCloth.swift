// SPDX-License-Identifier: MPL-2.0
import QuartzCore
import UIKit

/// The quilt's cloth: the lattice tiles are cut on, the gap they stand apart
/// by, and the weave on them. The client's copy of quiltCloth.js and
/// quiltGap.js, drawn the way the web draws it by default ("lean", web ADR
/// 2026-12-11): no bevel, no raking light, no folds, and edges that run
/// straight between corners the lattice has moved.
///
/// The rule the geometry turns on is that a boundary belongs to the two tiles
/// that share it. Both read one lattice and each steps back from it by half
/// the gap, so neighbours cannot overlap and the gap follows the wobble.
enum QuiltCloth {
    /// Drift of each grid intersection and bow of each one-cell edge, in cells.
    static let amp = 0.02
    static let bow = 0.008
    /// How far the warp eases back to the rigid square toward a tile's middle.
    static let pull = 0.65
    /// Cloth drawn toward each fold, in cells, and the folds' wavelength.
    static let sag = 0.06
    static let foldScale = 3.25
    /// Swatch repeat, in cells, and the weave's strength before the
    /// correction for each fabric's lightness.
    static let weaveScale = 0.2
    static let weaveDepth = 0.15

    // The two details that only exist close up, by a cell's size on screen.
    // The web states them as zoom multiples (1.2 and 2) over a cell a phone
    // makes 30 px, which is what these are.
    static let weaveFromCell: CGFloat = 36
    static let stitchFromCell: CGFloat = 59

    // MARK: The gap

    /// The gap between two tiles in screen points, the cell size it holds to,
    /// and how it grows past that (web ADR 2026-12-14).
    static let gap: CGFloat = 5
    static let gapGrowsFromCell: CGFloat = 90
    /// The cell size a phone opens at: a tier is this times a power of two,
    /// so the quilt opens at exactly `gap`.
    static let openingCell: CGFloat = QuiltBadges.minPx + 8

    /// The cell size the gap is cut for. An inset is world geometry and a
    /// zoom is a transform, so the fabric is cut again only when the scale
    /// crosses into another tier; inside one the gap drifts between about
    /// 0.7 and 1.4 times its width.
    static func tier(cell: CGFloat) -> CGFloat {
        guard cell > 0 else { return openingCell }
        return openingCell * pow(2, (log2(cell / openingCell)).rounded())
    }
    /// Half the gap as a share of a cell, at a tier.
    static func inset(tier: CGFloat) -> CGFloat {
        let grown = gap * max(1, (tier / gapGrowsFromCell).squareRoot())
        return grown / 2 / tier
    }

    // MARK: Noise

    /// Integer hash to [0,1), bit for bit the web's, so a quilt laid out the
    /// same way wobbles the same way here as on the site.
    static func hash(_ x: Int, _ y: Int, _ s: Int) -> Double {
        let sum = Int64(x) * 374_761_393 + Int64(y) * 668_265_263 + Int64(s) * 1_442_695_041
        var h = UInt32(truncatingIfNeeded: sum)
        h = (h ^ (h >> 13)) &* 1_274_126_177
        h ^= h >> 16
        return Double(h % 1_000_000) / 1_000_000
    }
    static func noise(_ x: Double, _ y: Double, _ s: Int) -> Double {
        let xi = Int(x.rounded(.down)), yi = Int(y.rounded(.down))
        let xf = x - Double(xi), yf = y - Double(yi)
        let u = xf * xf * (3 - 2 * xf), v = yf * yf * (3 - 2 * yf)
        let top = hash(xi, yi, s) * (1 - u) + hash(xi + 1, yi, s) * u
        let bottom = hash(xi, yi + 1, s) * (1 - u) + hash(xi + 1, yi + 1, s) * u
        return top * (1 - v) + bottom * v
    }
    private static func fractal(_ x: Double, _ y: Double, _ s: Int, _ octaves: Int) -> Double {
        var sum = 0.0, amp = 0.5, frequency = 1.0
        for i in 0..<octaves {
            sum += amp * (noise(x * frequency, y * frequency, s + i * 37) * 2 - 1)
            amp *= 0.5; frequency *= 2
        }
        return sum
    }
    /// The cloth's height field, in cells. Only its slope is used: a fold
    /// pulls the lattice toward its ridge.
    static func height(_ gx: Double, _ gy: Double) -> Double {
        let x = gx / foldScale, y = gy / foldScale
        let wx = fractal(x * 0.7, y * 0.7, 5, 2)
        let wy = fractal(x * 0.7 + 5.2, y * 0.7 + 1.3, 91, 2)
        return fractal(x + wx * 0.9, y + wy * 0.9, 173, 3)
    }

    // MARK: The lattice

    /// The field of drifted grid points one layout is cut on, in cells.
    final class Lattice {
        private struct Edge {
            let a: CGPoint, control: CGPoint, b: CGPoint
            func at(_ along: Double) -> CGPoint {
                let t = CGFloat(along), m = 1 - t, w0 = m * m, w1 = 2 * m * t, w2 = t * t
                return CGPoint(x: a.x * w0 + control.x * w1 + b.x * w2, y: a.y * w0 + control.y * w1 + b.y * w2)
            }
        }
        private var points: [QuiltLayout.Cell: CGPoint] = [:]

        func point(_ c: Int, _ r: Int) -> CGPoint {
            let key = QuiltLayout.Cell(x: c, y: r)
            if let hit = points[key] { return hit }
            let e = 0.25, x = Double(c), y = Double(r)
            let slopeX = (QuiltCloth.height(x + e, y) - QuiltCloth.height(x - e, y)) / (2 * e)
            let slopeY = (QuiltCloth.height(x, y + e) - QuiltCloth.height(x, y - e)) / (2 * e)
            let made = CGPoint(x: x + (QuiltCloth.hash(c, r, 101) - 0.5) * 2 * amp - slopeX * sag,
                               y: y + (QuiltCloth.hash(c, r, 103) - 0.5) * 2 * amp - slopeY * sag)
            points[key] = made
            return made
        }
        private func across(_ c: Int, _ r: Int) -> Edge {
            let a = point(c, r), b = point(c + 1, r)
            let d = (QuiltCloth.hash(c, r, 107) - 0.5) * 4 * bow
            return Edge(a: a, control: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + d), b: b)
        }
        private func down(_ c: Int, _ r: Int) -> Edge {
            let a = point(c, r), b = point(c, r + 1)
            let d = (QuiltCloth.hash(c, r, 109) - 0.5) * 4 * bow
            return Edge(a: a, control: CGPoint(x: (a.x + b.x) / 2 + d, y: (a.y + b.y) / 2), b: b)
        }

        /// A point of a tile's unit square, carried onto the lattice, in cells.
        /// Each cell is a surface through its four shared edges, so a tile's
        /// outer edge is exactly the boundary its neighbour reads.
        private func warp(_ col: Int, _ row: Int, _ size: Int, _ u: Double, _ v: Double) -> CGPoint {
            let gu = u * Double(size), gv = v * Double(size)
            let i = min(size - 1, max(0, Int(gu.rounded(.down)))), j = min(size - 1, max(0, Int(gv.rounded(.down))))
            let lu = gu - Double(i), lv = gv - Double(j)
            let top = across(col + i, row + j), bottom = across(col + i, row + j + 1)
            let left = down(col + i, row + j), right = down(col + i + 1, row + j)
            let t = top.at(lu), b = bottom.at(lu), l = left.at(lv), r = right.at(lv)
            func blend(_ t: Double, _ b: Double, _ l: Double, _ r: Double,
                       _ p00: Double, _ p10: Double, _ p01: Double, _ p11: Double) -> Double {
                let sides: Double = (1 - lv) * t + lv * b + (1 - lu) * l + lu * r
                let upper: Double = (1 - lu) * p00 + lu * p10
                let lower: Double = (1 - lu) * p01 + lu * p11
                return sides - (1 - lv) * upper - lv * lower
            }
            let x = blend(t.x, b.x, l.x, r.x, top.a.x, top.b.x, bottom.a.x, bottom.b.x)
            let y = blend(t.y, b.y, l.y, r.y, top.a.y, top.b.y, bottom.a.y, bottom.b.y)
            // Full weight on the tile's own boundary however hard the middle
            // is pulled straight.
            let weight = 1 - pull * min(u, 1 - u, v, 1 - v) * 2
            let sx = Double(col) + gu, sy = Double(row) + gv
            return CGPoint(x: sx + (x - sx) * weight, y: sy + (y - sy) * weight)
        }

        /// The same, for a block turned by `rotation` degrees and stepped back
        /// from its boundary by `inset` cells on every side.
        func place(_ p: CGPoint, col: Int, row: Int, size: Int, rotation: Int, inset: CGFloat) -> CGPoint {
            var u = Double(p.x), v = Double(p.y)
            switch rotation {
            case 90: (u, v) = (1 - v, u)
            case 180: (u, v) = (1 - u, 1 - v)
            case 270: (u, v) = (v, 1 - u)
            default: break
            }
            let step = Double(inset) / Double(size)
            return warp(col, row, size, step + u * (1 - 2 * step), step + v * (1 - 2 * step))
        }
    }

    // MARK: The weave

    /// Weave over a fabric is a proportion of its own lightness, or a dark
    /// piece looks dusty and a pale one bare.
    static func grain(_ hex: String) -> Double {
        guard let c = QuiltTheme.components(hex) else { return 1 }
        return 0.55 + 0.75 * (1 - (0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b))
    }
    /// Which of the three swatches a fabric wears; one fabric always wears one.
    static func weave(for hex: String) -> Int {
        var h: Int32 = 0
        for unit in hex.utf16 { h = (h ^ Int32(unit)) &* 16_777_619 }
        return Int(abs(Int64(h)) % 3)
    }
    /// The swatches — plain, twill and slub — baked once as light and shadow.
    static let swatches: [CGImage] = (0..<3).compactMap(bake)
    private static func bake(_ kind: Int) -> CGImage? {
        let thread = 6, side = 8 * thread
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side { for x in 0..<side {
            let tx = x / thread, ty = y / thread
            var value: Double
            switch kind {
            case 0: value = (tx + ty) % 2 == 1 ? 0.55 : -0.55
            case 1: value = (tx + ty) % 4 < 2 ? 0.5 : -0.5
            default: value = (noise(Double(x) * 0.3, Double(y) * 0.12, 61) - 0.5) * 2
            }
            value += (hash(tx, ty, 401) - 0.5) * 0.5
            value *= 0.55 + 0.45 * sin(.pi * (Double(x % thread) + 0.5) / Double(thread))
                * sin(.pi * (Double(y % thread) + 0.5) / Double(thread))
            let alpha = UInt8((min(1, abs(value)) * 0.5 * 255).rounded())
            let i = (y * side + x) * 4
            // Premultiplied: white where the thread is lit, black where not.
            let light = value > 0 ? alpha : 0
            pixels[i] = light; pixels[i + 1] = light; pixels[i + 2] = light; pixels[i + 3] = alpha
        } }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The weave, over every tile's fabric and never over the gaps. It is drawn
/// in tiles off the main thread and kept as images, so a pan or a pinch moves
/// pictures rather than filling patterns, which is the cost the web stands
/// its weave down to avoid.
final class WeaveLayer: CATiledLayer {
    struct Cut { let path: CGPath; let bounds: CGRect; let swatch: Int; let alpha: CGFloat }
    /// Read by the drawing threads, replaced by the main one.
    private let lock = NSLock()
    private var cuts: [Cut] = []
    private var swatchSide: CGFloat = 1

    override class func fadeDuration() -> CFTimeInterval { 0.22 }
    override init() {
        super.init()
        tileSize = CGSize(width: 1024, height: 1024)
        // From half size up to eight times, which covers the zoom range.
        levelsOfDetail = 5
        levelsOfDetailBias = 3
    }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func set(_ cuts: [Cut], cell: CGFloat) {
        lock.lock()
        self.cuts = cuts
        swatchSide = cell * QuiltCloth.weaveScale
        lock.unlock()
        contents = nil
        setNeedsDisplay()
    }

    override func draw(in ctx: CGContext) {
        lock.lock()
        let cuts = self.cuts, side = swatchSide
        lock.unlock()
        let area = ctx.boundingBoxOfClipPath
        for cut in cuts where cut.bounds.intersects(area) && cut.swatch < QuiltCloth.swatches.count {
            ctx.saveGState()
            ctx.addPath(cut.path)
            ctx.clip()
            ctx.setAlpha(cut.alpha)
            ctx.rotate(by: CGFloat(cut.swatch) * 31 * .pi / 180)
            ctx.draw(QuiltCloth.swatches[cut.swatch], in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
            ctx.restoreGState()
        }
    }
}
