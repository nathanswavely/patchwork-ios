// SPDX-License-Identifier: MPL-2.0
import SwiftUI
import UIKit

struct QuiltCanvas: UIViewRepresentable {
    let tiles: [QuiltLayout.Tile]
    let patches: [Patch]
    var tagMotifs: [String: String] = [:]
    /// The register the tiles are cut in. It rides along so a change to it is
    /// a change to this view's value, which is what makes `updateUIView` run
    /// and the tiles recut; the mode is otherwise invisible to SwiftUI.
    var colorMode: ColorMode = .standard
    /// What the reader is to each patch, by slug: the role mark's star or heart.
    var roles: [String: MembershipRole] = [:]
    let select: (Patch) -> Void
    func makeUIView(context: Context) -> CanvasView { CanvasView() }
    func updateUIView(_ view: CanvasView, context: Context) {
        QuiltTheme.colorMode = colorMode
        view.update(tiles: tiles, patches: patches, tagMotifs: tagMotifs, colorMode: colorMode, roles: roles, select: select)
    }
}

/// The ink the quilt is drawn with, and the sizes that hold still on screen.
/// Seam ink and marks are screen pixels — a stitch is a mark on a map and
/// must not fatten as you approach — while the fabric is world units. Colours
/// follow the web's textile tokens (textile.css, app.css) in both themes.
enum QuiltInk {
    /// World points per grid unit.
    static let unit: CGFloat = 76
    /// The ink along each tile's edge, the offset of the highlight beside it,
    /// and the running stitch that appears close up.
    static let seamWidth: CGFloat = 0.6
    static let ridgeOffset: CGFloat = 0.3
    static let stitchWidth: CGFloat = 1
    static let stitchDash: CGFloat = 4
    /// A corner mark: the square one wants, its inset from the corner, the share
    /// of a tile it may never exceed, and the size below which it is a speck.
    static let markSize: CGFloat = 22
    static let markInset: CGFloat = 6
    static let markShare: CGFloat = 0.3
    static let markMin: CGFloat = 9
    static let markGlyph: CGFloat = markSize * 0.72
    static let markShadowRadius: CGFloat = markSize * 0.6

    static let seam = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.72) : UIColor(red: 28 / 255, green: 24 / 255, blue: 18 / 255, alpha: 0.55) }
    static let ridge = UIColor { UIColor(white: 1, alpha: $0.userInterfaceStyle == .dark ? 0.22 : 0.75) }
    static let stitch = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 226 / 255, green: 220 / 255, blue: 208 / 255, alpha: 0.45) : UIColor(white: 1, alpha: 0.7) }
    static let thread = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#2e3240")! : UIColor(hex: "#c8c0b0")! }
    static let threadHeavy = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#4a5060")! : UIColor(hex: "#7a746a")! }
    static let labelBackground = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.5) : UIColor(red: 250 / 255, green: 246 / 255, blue: 238 / 255, alpha: 0.45) }
    static let labelText = UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: "#e8e6e3")! : UIColor(hex: "#2a2520")! }
    /// Status wears a neutral dark disc, so a tile's own colour never means "unclaimed".
    static let statusDisc = UIColor(white: 0, alpha: 0.55)
    /// The role marks' own colours: belonging is a gold star, a follow a red heart.
    static let star = "#D4A843"
    static let heart = "#C02624"
}

/// The canvas: the scroll view that carries the quilt and its names. A touch
/// on a badge belongs to its patch, while the quilt still pans underneath it.
final class CanvasView: UIView, UIGestureRecognizerDelegate {
    let scroll = CanvasScrollView()
    private var badges: BadgeLayer { scroll.badges }
    private var select: ((Patch) -> Void)?
    private var patchesByID: [String: Patch] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(scroll)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        scroll.frame = bounds
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if badges.badge(at: convert(point, to: badges)) != nil { return scroll }
        return super.hitTest(point, with: event)
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        badges.badge(at: touch.location(in: badges)) != nil
    }
    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        guard scroll.canSelect, let id = badges.badge(at: gesture.location(in: badges)), let patch = patchesByID[id] else { return }
        select?(patch)
    }

    func update(tiles: [QuiltLayout.Tile], patches: [Patch], tagMotifs: [String: String], colorMode: ColorMode, roles: [String: MembershipRole] = [:], select: @escaping (Patch) -> Void) {
        self.select = select
        patchesByID = Dictionary(patches.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        scroll.update(tiles: tiles, patches: patches, tagMotifs: tagMotifs, colorMode: colorMode, roles: roles, select: select)
    }
}

final class CanvasScrollView: UIScrollView, UIScrollViewDelegate {
    /// The quilt's names, pinned to their tiles (QuiltBadges.swift).
    let badges = BadgeLayer()
    private let board = UIView()
    private let weave = WeaveLayer()
    private let ridge = CAShapeLayer()
    private let seams = CAShapeLayer()
    private let stitch = CAShapeLayer()
    private let lattice = QuiltCloth.Lattice()
    /// The cell size the gap was last cut for, and the re-cut waiting on a
    /// zoom to come to rest.
    private var cutTier = QuiltCloth.openingCell
    private var settling: DispatchWorkItem?
    private weak var fading: UIView?
    private var tileViews: [String: QuiltTileView] = [:]
    private var current: [QuiltLayout.Tile] = []
    private var currentPatches: [Patch] = []
    private var currentMotifs: [String: String] = [:]
    private var currentColorMode = QuiltTheme.colorMode
    private var currentRoles: [String: MembershipRole] = [:]
    private var needsFit = true
    private var lastBounds = CGSize.zero
    private var suppressSelectionUntil = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _: UITraitCollection) in
            view.applyTheme()
        }
        delegate = self
        minimumZoomScale = 0.3
        maximumZoomScale = 6
        // The quilt hangs on the textile canvas — raw cotton, raw denim —
        // not on iOS grouped grey (Palette.swift).
        backgroundColor = .pwGround
        contentInsetAdjustmentBehavior = .never
        if #available(iOS 26.0, *) { topEdgeEffect.isHidden = true; bottomEdgeEffect.isHidden = true }
        board.backgroundColor = .clear
        addSubview(board)
        weave.zPosition = 1
        weave.contentsScale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        board.layer.addSublayer(weave)
        for layer in [ridge, seams, stitch] {
            layer.fillColor = nil
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.zPosition = 2
            board.layer.addSublayer(layer)
        }
        // Above the board and outside it: scrolled with the quilt, never scaled.
        addSubview(badges)
        badges.onTypeChange = { [weak self] in self?.planBadges(fade: false) }
        applyTheme()
        accessibilityIdentifier = "quiltCanvas"
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let scale = window?.screen.scale, weave.contentsScale != scale { weave.contentsScale = scale; weave.setNeedsDisplay() }
    }
    override func touchesShouldCancel(in view: UIView) -> Bool { true }
    var canSelect: Bool {
        !isZooming && !isDragging && !isDecelerating && Date.timeIntervalSinceReferenceDate >= suppressSelectionUntil
    }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        suppressSelectionUntil = .infinity
        settling?.cancel()
        fading?.removeFromSuperview()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stitch.isHidden = true
        CATransaction.commit()
    }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        suppressSelectionUntil = Date.timeIntervalSinceReferenceDate + 0.25
        settling?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.settleCloth(fade: true) }
        settling = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { board }
    /// A zoom is the only gesture that re-plans the names, live through the
    /// pinch; a pan carries them along with the quilt and only asks whether
    /// any new ones need making as views.
    func scrollViewDidZoom(_ scrollView: UIScrollView) { applyZoom(); planBadges(fade: true) }
    func scrollViewDidScroll(_ scrollView: UIScrollView) { badges.reveal(convert(bounds, to: badges)) }

    /// Everything that holds still on screen while the quilt scales.
    private func applyZoom() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        seams.lineWidth = QuiltInk.seamWidth / zoomScale
        ridge.lineWidth = QuiltInk.seamWidth / zoomScale
        let offset = QuiltInk.ridgeOffset / zoomScale
        ridge.transform = CATransform3DMakeTranslation(offset, offset, 0)
        for tile in tileViews.values { tile.apply(zoom: zoomScale) }
        CATransaction.commit()
        if !isZooming { applyDetail() }
    }

    /// The detail that only exists close up. The running stitch is dashes
    /// measured in screen points, which would be re-dashed over the whole
    /// quilt on every tick, so it stands down for a pinch and comes back when
    /// the quilt is at rest.
    private func applyDetail() {
        guard !repacking else { return }
        let cell = QuiltInk.unit * zoomScale
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        weave.isHidden = cell < QuiltCloth.weaveFromCell
        stitch.isHidden = cell < QuiltCloth.stitchFromCell
        if !stitch.isHidden {
            let dash = NSNumber(value: Double(QuiltInk.stitchDash / zoomScale))
            stitch.lineWidth = QuiltInk.stitchWidth / zoomScale
            stitch.lineDashPattern = [dash, dash]
        }
        CATransaction.commit()
    }

    /// The quilt has come to rest at a new scale. If that scale belongs to
    /// another tier the fabric is cut again for it, under a fading picture of
    /// the quilt as it stood: every edge moving in one frame reads as the
    /// quilt jumping just after it stopped (web ADR 2026-12-14).
    private func settleCloth(fade: Bool) {
        settling?.cancel(); settling = nil
        if QuiltCloth.tier(cell: QuiltInk.unit * zoomScale) != cutTier {
            if fade, !UIAccessibility.isReduceMotionEnabled, let still = snapshotView(afterScreenUpdates: false) {
                fading?.removeFromSuperview()
                still.isUserInteractionEnabled = false
                still.accessibilityElementsHidden = true
                still.frame = bounds
                addSubview(still)
                fading = still
                UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction],
                               animations: { still.alpha = 0 }, completion: { _ in still.removeFromSuperview() })
            }
            cutCloth()
        }
        applyDetail()
    }

    /// Cuts every tile's fabric for the current tier, and the ink and weave
    /// that lie on it. Tiles stand a gap apart, so each has an edge of its own
    /// and nothing is shared or stroked twice.
    private func cutCloth() {
        cutTier = QuiltCloth.tier(cell: QuiltInk.unit * zoomScale)
        let inset = QuiltCloth.inset(tier: cutTier)
        let minX = current.map(\.x).min() ?? 0, minY = current.map(\.y).min() ?? 0
        let edges = CGMutablePath()
        var woven: [WeaveLayer.Cut] = []
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for tile in current {
            guard let view = tileViews[tile.id] else { continue }
            let cell = QuiltLayout.Tile(id: tile.id, x: tile.x - minX, y: tile.y - minY, size: tile.size)
            view.cut(cell, on: lattice, inset: inset)
            guard view.patchName != nil else { continue }
            let toBoard = CGAffineTransform(translationX: CGFloat(cell.x) * QuiltInk.unit + Self.pad, y: CGFloat(cell.y) * QuiltInk.unit + Self.pad)
                .scaledBy(x: CGFloat(cell.size) * QuiltInk.unit, y: CGFloat(cell.size) * QuiltInk.unit)
            edges.addPath(view.outline, transform: toBoard)
            for fabric in view.fabrics {
                let path = CGMutablePath()
                path.addPath(fabric.path, transform: toBoard)
                woven.append(.init(path: path, bounds: path.boundingBoxOfPath, swatch: QuiltCloth.weave(for: fabric.hex),
                                   alpha: CGFloat(QuiltCloth.weaveDepth * QuiltCloth.grain(fabric.hex))))
            }
        }
        for layer in [ridge, seams, stitch] { layer.path = edges }
        weave.frame = CGRect(origin: .zero, size: board.bounds.size)
        weave.set(woven, cell: QuiltInk.unit)
        CATransaction.commit()
    }

    private func applyTheme() {
        ridge.strokeColor = QuiltInk.ridge.resolvedColor(with: traitCollection).cgColor
        seams.strokeColor = QuiltInk.seam.resolvedColor(with: traitCollection).cgColor
        stitch.strokeColor = QuiltInk.stitch.resolvedColor(with: traitCollection).cgColor
    }
    // The ink is dynamic colour resolved by hand, so a change of appearance
    // resolves it again (registered in `init`).

    /// Plans the names over the whole quilt at the current zoom. The badge
    /// layer takes the board's frame, so a tile's frame in it is the tile at
    /// this zoom; fillers are left out.
    func planBadges(fade: Bool) {
        guard bounds.width > 0 else { return }
        badges.frame = board.frame
        let candidates: [QuiltBadges.Candidate] = current.compactMap { tile in
            guard let tileView = tileViews[tile.id], let name = tileView.patchName else { return nil }
            return QuiltBadges.Candidate(id: tile.id, name: name, rect: board.convert(tileView.frame, to: badges),
                                         motif: tileView.motif, unclaimed: tileView.unclaimed)
        }
        badges.plan(candidates, visible: convert(bounds, to: badges), fade: fade)
        // A tile whose name is up carries its motif inside the badge.
        for (id, tile) in tileViews { tile.isNamed = badges.named.contains(id) }
    }

    /// The canvas runs under the bars, so fitting and centring use the safe
    /// area. On a phone the fit is floored so the smallest tile still clears
    /// the badge threshold: a quilt fitted whole into a phone screen is
    /// anonymous confetti, and it is better to start legible and let the
    /// person pan.
    override func layoutSubviews() {
        super.layoutSubviews()
        let visible = bounds.inset(by: safeAreaInsets)
        if visible.size != lastBounds { needsFit = true; lastBounds = visible.size }
        if needsFit && visible.width > 0 && board.bounds.width > 0 {
            needsFit = false
            let fit = min(visible.width / board.bounds.width, visible.height / board.bounds.height)
            let floor = visible.width <= 700 ? (QuiltBadges.minPx + 8) / QuiltInk.unit : minimumZoomScale
            setZoomScale(min(2.4, max(floor, fit)), animated: false)
            centre(in: visible)
            contentOffset = CGPoint(x: max(0, (contentSize.width - visible.width) / 2) - contentInset.left,
                                    y: max(0, (contentSize.height - visible.height) / 2) - contentInset.top)
            applyZoom()
            settleCloth(fade: false)
            planBadges(fade: false)
        }
        centre(in: visible)
        badges.reveal(convert(bounds, to: badges))
    }
    private func centre(in visible: CGRect) {
        let horizontal = max(0, (visible.width - board.frame.width) / 2)
        let vertical = max(0, (visible.height - board.frame.height) / 2)
        contentInset = UIEdgeInsets(top: safeAreaInsets.top + vertical, left: safeAreaInsets.left + horizontal,
                                    bottom: safeAreaInsets.bottom + vertical, right: safeAreaInsets.right + horizontal)
    }

    func update(tiles: [QuiltLayout.Tile], patches: [Patch], tagMotifs: [String: String], colorMode: ColorMode, roles: [String: MembershipRole] = [:], select: @escaping (Patch) -> Void) {
        guard current != tiles || currentPatches != patches || currentMotifs != tagMotifs
                || currentColorMode != colorMode else {
            // A follow or a join changes a mark, never the quilt.
            if currentRoles != roles { currentRoles = roles; applyRoles() }
            return
        }
        currentRoles = roles
        currentPatches = patches
        currentMotifs = tagMotifs
        currentColorMode = colorMode
        let animate = !current.isEmpty && !UIAccessibility.isReduceMotionEnabled
        current = tiles
        let unit = QuiltInk.unit, pad = Self.pad
        let minX = tiles.map(\.x).min() ?? 0, minY = tiles.map(\.y).min() ?? 0
        let maxX = tiles.map { $0.x + $0.size }.max() ?? 1, maxY = tiles.map { $0.y + $0.size }.max() ?? 1
        let ids = Set(tiles.map(\.id))
        for id in Array(tileViews.keys) where !ids.contains(id) { tileViews.removeValue(forKey: id)?.removeFromSuperview() }
        let lookup = Dictionary(patches.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let changes = {
            self.board.bounds = CGRect(x: 0, y: 0, width: CGFloat(maxX - minX) * unit + 2 * pad, height: CGFloat(maxY - minY) * unit + 2 * pad)
            self.board.frame.origin = .zero
            for tile in tiles {
                let patch = lookup[tile.id]
                guard patch != nil || tile.id.hasPrefix("filler-") else { continue }
                let view = self.tileViews[tile.id] ?? QuiltTileView()
                if self.tileViews[tile.id] == nil {
                    self.tileViews[tile.id] = view
                    self.board.addSubview(view)
                }
                if let patch {
                    view.configure(patch: patch, tagMotifs: tagMotifs, colorMode: colorMode)
                    view.removeAction(identifiedBy: UIAction.Identifier("open"), for: .touchUpInside)
                    // `select` is captured by name: inside this closure,
                    // `canvas.select` would be UIResponder's `select(_:)` edit
                    // action, which a scroll view does not implement.
                    view.addAction(UIAction(identifier: UIAction.Identifier("open")) { [weak canvas = self] _ in
                        guard let canvas, canvas.canSelect else { return }
                        select(patch)
                    }, for: .touchUpInside)
                } else {
                    view.configure(filler: Int(tile.id.dropFirst("filler-".count)) ?? 0, colorMode: colorMode)
                }
                view.frame = CGRect(x: CGFloat(tile.x - minX) * unit + pad, y: CGFloat(tile.y - minY) * unit + pad,
                                    width: CGFloat(tile.size) * unit, height: CGFloat(tile.size) * unit)
                view.apply(zoom: self.zoomScale)
            }
            self.contentSize = self.board.frame.size
        }
        let settle = {
            self.repacking = false
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.ridge.isHidden = false
            self.seams.isHidden = false
            CATransaction.commit()
            self.applyDetail()
        }
        settling?.cancel(); settling = nil
        fading?.removeFromSuperview()
        if animate {
            // The ink and the weave are laid over the whole quilt, not carried
            // by a tile, so they wait for the tiles to land.
            for layer in [weave, ridge, seams, stitch] { layer.isHidden = true }
            repacking = true
            repack += 1
            let mine = repack
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: changes) { _ in
                if mine == self.repack { settle() }
            }
            cutCloth()
        } else { repack += 1; changes(); cutCloth(); settle() }
        applyRoles()
        needsFit = true
        planBadges(fade: false)
        setNeedsLayout()
    }

    private func applyRoles() {
        let slugs = Dictionary(currentPatches.map { ($0.id, $0.slug) }, uniquingKeysWith: { a, _ in a })
        for (id, tile) in tileViews { tile.role = slugs[id].flatMap { currentRoles[$0] } }
    }
    private static let pad: CGFloat = 16
    /// Counts repacks, so an interrupted one does not show the ink early.
    private var repack = 0
    private var repacking = false
}

/// One tile: its block, cut from its palette onto the quilt's lattice, and
/// the corner marks it wears. The block lives in a unit-square layer scaled
/// to the tile, so a repack that resizes the tile animates as one transform.
final class QuiltTileView: UIControl {
    struct Fabric { let hex: String; let path: CGPath }

    private(set) var patchName: String?
    private(set) var motif = ""
    private(set) var unclaimed = false
    /// The fabric as last cut and the edge it was cut to, in the unit square.
    private(set) var fabrics: [Fabric] = []
    private(set) var outline: CGPath = CGMutablePath()
    /// Whether this tile's name badge is up. The badge carries the motif, and
    /// two copies of one mark on one tile is noise.
    var isNamed = false { didSet { if isNamed != oldValue { showMarks() } } }
    /// What the reader is to this patch.
    var role: MembershipRole? { didSet { if role != oldValue { drawRole() } } }

    private let block = CALayer()
    private var shapes: [CAShapeLayer] = []
    private var pieces: [QuiltBlocks.Cut] = []
    private var cutAs: (tile: QuiltLayout.Tile, inset: CGFloat)?
    private var motifMark: CornerMark?
    private var roleMark: CornerMark?
    private var zoom: CGFloat = 1
    private var rotation = 0
    private var identity: (id: String, appearance: Appearance?, motif: String?, filler: Int?, colorMode: ColorMode)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        block.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        layer.addSublayer(block)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(patch: Patch, tagMotifs: [String: String], colorMode: ColorMode) {
        let key = Motifs.key(for: patch, tagMotifs: tagMotifs)
        patchName = patch.name
        motif = key
        unclaimed = patch.communityListing
        isUserInteractionEnabled = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = patch.name
        accessibilityHint = "Opens patch details"
        accessibilityIdentifier = "quiltTile-\(patch.slug)"
        describe()
        guard identity?.id != patch.id || identity?.appearance != patch.appearance || identity?.motif != key
                || identity?.filler != nil || identity?.colorMode != colorMode else { return }
        identity = (id: patch.id, appearance: patch.appearance, motif: key, filler: nil, colorMode: colorMode)
        rotation = QuiltBlocks.rotation(id: patch.id, appearance: patch.appearance)
        block.opacity = 1
        pieces = QuiltBlocks.cuts(id: patch.id, appearance: patch.appearance, palette: QuiltTheme.palette(for: patch))
        cutAs = nil
        motifMark?.removeFromSuperlayer()
        let mark = CornerMark(corner: .topLeft, glyph: Motifs.glyph(key, color: .white),
                              shadow: QuiltMarks.needsShadow(glyph: "#ffffff", on: QuiltMarks.fabrics(under: .topLeft, of: pieces, rotation: rotation)))
        layer.addSublayer(mark)
        motifMark = mark
        drawRole()
        setNeedsLayout()
    }

    /// A neutral cell bridging a gap: a ghost block at low opacity, never
    /// tappable, never named.
    func configure(filler index: Int, colorMode: ColorMode) {
        patchName = nil
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityIdentifier = nil
        guard identity?.filler != index || identity?.colorMode != colorMode else { return }
        identity = (id: "filler-\(index)", appearance: nil, motif: nil, filler: index, colorMode: colorMode)
        rotation = 0
        block.opacity = 0.15
        let palette = QuiltTheme.ghost(index)
        pieces = QuiltBlocks.curated(index).map { piece in
            switch piece.fabric {
            case .primary: return QuiltBlocks.Cut(points: piece.points, hex: palette.primary)
            case .secondary: return QuiltBlocks.Cut(points: piece.points, hex: palette.secondary)
            case .bg: return QuiltBlocks.Cut(points: piece.points, hex: palette.bg)
            }
        }
        cutAs = nil
        motifMark?.removeFromSuperlayer(); motifMark = nil
        roleMark?.removeFromSuperlayer(); roleMark = nil
        setNeedsLayout()
    }

    /// Cuts the block onto the lattice at this tile's place in the quilt, a
    /// step back from its boundary. One layer per fabric, every piece cut from
    /// it a subpath: an edge interior to a fabric is then no edge at all, and
    /// the seal stroke that closes the hairline between two fabrics is paid
    /// once per fabric.
    func cut(_ tile: QuiltLayout.Tile, on lattice: QuiltCloth.Lattice, inset: CGFloat) {
        if let cutAs, cutAs.tile == tile, cutAs.inset == inset { return }
        cutAs = (tile, inset)
        let size = CGFloat(tile.size)
        func placed(_ point: CGPoint, _ turn: Int) -> CGPoint {
            let p = lattice.place(point, col: tile.x, row: tile.y, size: tile.size, rotation: turn, inset: inset)
            return CGPoint(x: (p.x - CGFloat(tile.x)) / size, y: (p.y - CGFloat(tile.y)) / size)
        }
        var order: [String] = []
        var paths: [String: CGMutablePath] = [:]
        for piece in pieces where piece.points.count >= 3 {
            let path = paths[piece.hex] ?? { order.append(piece.hex); let p = CGMutablePath(); paths[piece.hex] = p; return p }()
            path.addLines(between: piece.points.map { placed($0, rotation) })
            path.closeSubpath()
        }
        fabrics = order.map { Fabric(hex: $0, path: paths[$0]!) }
        let edge = CGMutablePath()
        edge.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)].map { placed($0, 0) })
        edge.closeSubpath()
        outline = edge

        while shapes.count > fabrics.count { shapes.removeLast().removeFromSuperlayer() }
        while shapes.count < fabrics.count {
            let shape = CAShapeLayer()
            shape.lineJoin = .round
            shape.frame = block.bounds
            block.addSublayer(shape)
            shapes.append(shape)
        }
        for (shape, fabric) in zip(shapes, fabrics) {
            let color = (UIColor(hex: fabric.hex) ?? .systemGray).cgColor
            shape.path = fabric.path
            shape.fillColor = color
            shape.strokeColor = color
        }
        apply(zoom: zoom)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        block.position = CGPoint(x: side / 2, y: side / 2)
        block.transform = CATransform3DMakeScale(side, side, 1)
        for mark in [motifMark, roleMark].compactMap({ $0 }) { mark.position = mark.corner.point(side: side) }
        CATransaction.commit()
        apply(zoom: zoom)
    }

    /// Hold the marks at a fixed on-screen size and the seal at a hairline,
    /// whatever the zoom.
    func apply(zoom: CGFloat) {
        self.zoom = zoom
        let side = bounds.width
        guard side > 0 else { return }
        for shape in shapes { shape.lineWidth = 1 / (zoom * side) }
        showMarks()
    }

    /// One size per tile, so its marks appear and vanish together; they
    /// shrink, then go, when the tile is too small to host them. The one
    /// exception is a motif whose tile is wearing it in its badge.
    private func showMarks() {
        let side = bounds.width
        guard side > 0, zoom > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let px = min(QuiltInk.markSize, side * zoom * QuiltInk.markShare)
        let hidden = px < QuiltInk.markMin
        let scale = px / QuiltInk.markSize / zoom
        for mark in [motifMark, roleMark].compactMap({ $0 }) {
            mark.isHidden = hidden || (mark === motifMark && isNamed)
            mark.transform = CATransform3DMakeScale(scale, scale, 1)
        }
        CATransaction.commit()
    }

    /// A gold star where the reader belongs, a red heart where they follow.
    private func drawRole() {
        roleMark?.removeFromSuperlayer()
        roleMark = nil
        describe()
        guard let role, patchName != nil else { return }
        let hex = role == .follower ? QuiltInk.heart : QuiltInk.star
        let color = UIColor(hex: hex) ?? .label
        let mark = CornerMark(corner: .bottomRight, glyph: role == .follower ? Motifs.heartGlyph(color: color) : Motifs.glyph("star", color: color),
                              shadow: QuiltMarks.needsShadow(glyph: hex, on: QuiltMarks.fabrics(under: .bottomRight, of: pieces, rotation: rotation)))
        mark.position = mark.corner.point(side: bounds.width)
        layer.addSublayer(mark)
        roleMark = mark
        showMarks()
    }

    /// The marks and the badge's dashes, said for somebody who can't see them.
    private func describe() {
        guard patchName != nil else { accessibilityValue = nil; return }
        var said: [String] = unclaimed ? ["Unclaimed"] : []
        switch role {
        case .admin?: said.append("You're an admin here")
        case .member?: said.append("You're a member here")
        case .follower?: said.append("You follow this patch")
        case nil: break
        }
        accessibilityValue = said.isEmpty ? nil : said.joined(separator: ", ")
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.65 : 1 }
    }
}

/// Which fabrics a corner mark can land on, and whether it reads on them
/// (quiltMarks.js). A mark is a bare glyph on the cloth; it earns a soft dark
/// spot behind it only where the fabric would swallow it.
enum QuiltMarks {
    /// How far into the tile a glyph can ever reach, as a share of its side.
    static let reach = (QuiltInk.markInset + (QuiltInk.markSize + QuiltInk.markGlyph) / 2) / QuiltInk.markSize * QuiltInk.markShare
    private static let samples = 5
    private static let minContrast = 3.0
    /// The shadow's strength at its centre, under the glyph's edge, and gone.
    static let shadowStops: [(CGFloat, CGFloat)] = [(0, 0.42), (0.55, 0.28), (1, 0)]

    static func fabrics(under corner: CornerMark.Corner, of pieces: [QuiltBlocks.Cut], rotation: Int) -> Set<String> {
        var found = Set<String>()
        let anchor = corner.anchor
        for i in 0..<samples { for j in 0..<samples {
            let dx = reach * (CGFloat(i) + 0.5) / CGFloat(samples), dy = reach * (CGFloat(j) + 0.5) / CGFloat(samples)
            let x = anchor.x == 0 ? dx : 1 - dx, y = anchor.y == 0 ? dy : 1 - dy
            // Back from the tile to the block as it was drawn, unturned.
            let point: CGPoint
            switch rotation {
            case 90: point = CGPoint(x: y, y: 1 - x)
            case 180: point = CGPoint(x: 1 - x, y: 1 - y)
            case 270: point = CGPoint(x: 1 - y, y: x)
            default: point = CGPoint(x: x, y: y)
            }
            if let top = pieces.last(where: { contains(point, $0.points) }) { found.insert(top.hex) }
        } }
        return found
    }

    /// Only if some fabric falls under the contrast floor, and only if a dark
    /// wash helps: it lifts a pale glyph and sinks a dark one.
    static func needsShadow(glyph: String, on fabrics: Set<String>) -> Bool {
        guard let ink = QuiltTheme.luminance(glyph), !fabrics.isEmpty else { return true }
        var bare = Double.infinity, shaded = Double.infinity
        for hex in fabrics {
            guard let plain = QuiltTheme.luminance(hex),
                  let washed = QuiltTheme.luminance(hex, dim: Double(shadowStops[1].1)) else { return true }
            bare = min(bare, contrast(ink, plain))
            shaded = min(shaded, contrast(ink, washed))
        }
        return bare < minContrast && shaded > bare
    }
    private static func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    private static func contains(_ p: CGPoint, _ polygon: [CGPoint]) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }
}

/// A bare glyph in one corner, anchored on that corner so counter-scaling
/// keeps it inset by the same screen distance at any zoom.
final class CornerMark: CALayer {
    enum Corner {
        case topLeft, bottomRight
        var anchor: CGPoint {
            switch self { case .topLeft: return CGPoint(x: 0, y: 0); case .bottomRight: return CGPoint(x: 1, y: 1) }
        }
        func point(side: CGFloat) -> CGPoint { CGPoint(x: anchor.x * side, y: anchor.y * side) }
    }
    let corner: Corner

    init(corner: Corner, glyph: CGImage?, shadow: Bool) {
        self.corner = corner
        super.init()
        let extent = QuiltInk.markInset + QuiltInk.markSize + QuiltInk.markInset
        bounds = CGRect(x: 0, y: 0, width: extent, height: extent)
        anchorPoint = corner.anchor
        func add(_ image: CGImage?, side: CGFloat) {
            let layer = CALayer()
            layer.contents = image
            layer.contentsGravity = .resizeAspect
            layer.frame = CGRect(x: (extent - side) / 2, y: (extent - side) / 2, width: side, height: side)
            addSublayer(layer)
        }
        if shadow { add(Self.spot, side: QuiltInk.markShadowRadius * 2) }
        add(glyph, side: QuiltInk.markGlyph)
    }
    override init(layer: Any) {
        corner = (layer as? CornerMark)?.corner ?? .topLeft
        super.init(layer: layer)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The soft spot, one image shared by every mark. Black in both themes,
    /// because it falls on fabric and not on the page.
    private static let spot: CGImage? = {
        let radius = QuiltInk.markShadowRadius
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: CGSize(width: radius * 2, height: radius * 2), format: format).image { context in
            let colors = QuiltMarks.shadowStops.map { UIColor(white: 0, alpha: $0.1).cgColor } as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: QuiltMarks.shadowStops.map(\.0)) else { return }
            let centre = CGPoint(x: radius, y: radius)
            context.cgContext.drawRadialGradient(gradient, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: radius, options: [])
        }.cgImage
    }()
}

extension Motifs {
    private static var glyphs: [String: CGImage] = [:]

    /// A motif rendered in one colour at mark size, cached: marks are stamped
    /// once per tile and counter-scaled from there.
    static func glyph(_ key: String, color: UIColor) -> CGImage? {
        render(name: "motif-\(key)", color: color)
    }
    static func heartGlyph(color: UIColor) -> CGImage? { render(name: "mark-heart", color: color) }

    private static func render(name: String, color: UIColor) -> CGImage? {
        let cacheKey = "\(name)|\(color.description)"
        if let hit = glyphs[cacheKey] { return hit }
        guard let image = UIImage(named: name) else { return nil }
        let side = QuiltInk.markGlyph
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let drawn = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            image.withTintColor(color, renderingMode: .alwaysOriginal).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        glyphs[cacheKey] = drawn.cgImage
        return drawn.cgImage
    }
}
