import SwiftUI

/// The app's loading sign. On Apple TV and iPhone the Nexus logo fills with orange light, holds and
/// empties again; iPad and Mac keep the system spinner this stands in for, tint and size included.
///
/// Everything that moves is handed to Core Animation once, so it keeps moving while the main thread
/// is busy, and no SwiftUI view is evaluated per frame.
struct NexusLoader: View {

    enum Style: Equatable {
        /// The opening screen, at the size of the still logo it stands in for.
        case splash
        /// A page with nothing on it yet.
        case page
        /// The player, starting or buffering.
        case player
        /// Part of a screen: a sheet, a panel, a tile of several.
        case section
        /// Beside a line of text, or at the end of a row or list. The crystal alone.
        case inline
        /// In a button that is working, on the ground the button gives it. The crystal alone.
        case button(Ground = .dark)
    }

    /// What the loader stands on, which decides how its empty state is drawn.
    enum Ground: Equatable {
        case dark
        /// White or nearly white.
        case light
        /// Filled with the accent, where orange would disappear: drawn like the button's label.
        case accent
        /// Filled with another strong colour under a white label, like a red button.
        case filled
    }

    @Environment(\.appearanceTheme) private var appearanceTheme
    private let style: Style
    /// False keeps it in place and at rest, for a caller that fades it instead of removing it.
    private let isActive: Bool

    init(_ style: Style = .page, isActive: Bool = true) {
        self.style = style
        self.isActive = isActive
    }

    var body: some View {
        #if os(macOS)
        ProgressView()
        #else
        if Self.isDrawn { logo } else { ProgressView() }
        #endif
    }

    #if !os(macOS)
    private static var isDrawn: Bool {
        #if os(tvOS)
        true
        #else
        PhoneLayout.isOn
        #endif
    }

    private var logo: some View {
        let metrics = style.metrics
        return LoaderSurface(
            metrics: metrics,
            accentLabelIsWhite: appearanceTheme.palette.foreground == .white,
            isActive: isActive
        )
            .frame(width: metrics.side, height: metrics.side)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(Text("common.loading"))
            .accessibilityAddTraits(.updatesFrequently)
    }
    #endif
}

#if !os(macOS)
import Accelerate
import UIKit

extension NexusLoader.Style {
    struct Metrics: Equatable {
        /// The square the logo is drawn in, in points.
        let side: CGFloat
        let ground: NexusLoader.Ground
        /// How long it stays unseen, so a wait that ends at once shows nothing at all.
        let delay: TimeInterval

        /// Below 50 pt the two hands of the logo turn to specks.
        var isCrystalOnly: Bool { side < 50 }
        var hasGlow: Bool { side >= 100 }
    }

    /// The side of the system's spinner on Apple TV, which `.inline` and `.button` keep, so no row
    /// or button changes its size.
    static let spinnerSide: CGFloat = 40

    var metrics: Metrics {
        #if os(iOS)
        phoneMetrics(PhoneMetrics.shape(of: PhoneLayout.screen))
        #else
        tvMetrics
        #endif
    }

    /// By the space there is: a small screen gets a smaller logo, an open folding phone a larger one.
    func phoneMetrics(_ shape: PhoneMetrics.Shape) -> Metrics {
        switch self {
        case .splash:
            let side: CGFloat = switch shape { case .short: 128; case .tall: 150; case .openTall: 180; case .openWide, .padTall, .padWide: 190 }
            return Metrics(side: side, ground: .dark, delay: 0)
        case .page: return Metrics(side: 118, ground: .dark, delay: 0.3)
        case .player: return Metrics(side: shape == .openWide || shape == .padTall || shape == .padWide ? 140 : 110, ground: .dark, delay: 0.3)
        case .section: return Metrics(side: 78, ground: .dark, delay: 0.3)
        case .inline: return Metrics(side: 24, ground: .dark, delay: 0.3)
        case .button(let ground): return Metrics(side: 24, ground: ground, delay: 0)
        }
    }

    private var tvMetrics: Metrics {
        switch self {
        case .splash: Metrics(side: 257, ground: .dark, delay: 0)
        case .page: Metrics(side: 240, ground: .dark, delay: 0.3)
        case .player: Metrics(side: 280, ground: .dark, delay: 0.3)
        case .section: Metrics(side: 96, ground: .dark, delay: 0.3)
        case .inline: Metrics(side: Self.spinnerSide, ground: .dark, delay: 0.3)
        // The button has already taken its label away by now, so waiting would leave it blank.
        case .button(let ground): Metrics(side: Self.spinnerSide, ground: ground, delay: 0)
        }
    }
}

private struct LoaderSurface: UIViewRepresentable {
    let metrics: NexusLoader.Style.Metrics
    let accentLabelIsWhite: Bool
    let isActive: Bool

    func makeUIView(context: Context) -> NexusLoaderView { NexusLoaderView(metrics: metrics) }

    func updateUIView(_ view: NexusLoaderView, context: Context) {
        view.metrics = metrics
        view.accentLabelIsWhite = accentLabelIsWhite
        view.isActive = isActive
    }
}

/// An empty logo with a filled one on top, seen through a soft-edged band that travels from below
/// the logo to above it. Both ends of the travel are clear of the logo, so the loop has no seam.
final class NexusLoaderView: UIView {

    var metrics: NexusLoader.Style.Metrics {
        willSet { if newValue.hasGlow != metrics.hasGlow { leave() } }
        didSet { if metrics != oldValue { drawnSize = .zero; setNeedsLayout() } }
    }
    /// The dark accents carry a white label, the light ones a dark one.
    var accentLabelIsWhite = false {
        didSet { if accentLabelIsWhite != oldValue, metrics.ground == .accent { drawnSize = .zero; setNeedsLayout() } }
    }
    var isActive = true {
        didSet { if isActive != oldValue { restart() } }
    }

    static let period: CFTimeInterval = 2.4
    /// Rises until 42% of the loop, holds full until 54%, then leaves through the top.
    static let keyTimes: [NSNumber] = [0, 0.42, 0.54, 1]
    private static let easing = CAMediaTimingFunction(controlPoints: 0.45, 0.05, 0.4, 1)

    /// Parts of the logo's height: the soft edge of the band, and how far past the logo it starts,
    /// covers and ends, which is as far as the glow reaches.
    private static let softEdge: CGFloat = 0.24
    private static let overshoot: CGFloat = 0.12

    /// Fades in after the delay. Holds everything below.
    private let stage = CALayer()
    private let emptyLogo = CALayer()
    /// The filled logo and its glow, masked by the band.
    private let filled = CALayer()
    private let glow = CALayer()
    private let fullLogo = CALayer()
    private let band = CAGradientLayer()
    private var drawnSize: CGSize = .zero

    /// When this one starts to show. Nil while it is off screen.
    private(set) var start: CFTimeInterval?
    private let handover: Handover

    /// What the large loaders know of each other: a page that opens on another's loader carries on with
    /// it, where a wait of its own would be a blink.
    final class Handover {
        static let shared = Handover()
        /// How long after the last one left a new one still carries on.
        private static let reach: CFTimeInterval = 0.5
        /// Held weakly: one can go together with its window and never say so.
        private let up = NSHashTable<NexusLoaderView>.weakObjects()
        private var last: (start: CFTimeInterval, seen: CFTimeInterval)?

        func arrive(_ view: NexusLoaderView, now: CFTimeInterval, delay: CFTimeInterval) -> CFTimeInterval {
            var begin = now + delay
            if let last, last.start <= now,
               now - last.seen < Self.reach || up.allObjects.contains(where: { $0.window != nil }) {
                begin = last.start
            }
            last = (begin, now)
            up.add(view)
            return begin
        }

        func leave(_ view: NexusLoaderView) {
            up.remove(view)
            last?.seen = CACurrentMediaTime()
        }
    }

    private func arrive() -> CFTimeInterval {
        if let start { return start }
        let now = CACurrentMediaTime()
        let begin = metrics.hasGlow ? handover.arrive(self, now: now, delay: metrics.delay) : now + metrics.delay
        start = begin
        return begin
    }

    private func leave() {
        guard start != nil else { return }
        start = nil
        if metrics.hasGlow { handover.leave(self) }
    }

    init(metrics: NexusLoader.Style.Metrics, handover: Handover = .shared) {
        self.handover = handover
        self.metrics = metrics
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        band.colors = [UIColor.clear, .black, .black, .clear].map(\.cgColor)
        filled.addSublayer(glow)
        filled.addSublayer(fullLogo)
        stage.addSublayer(emptyLogo)
        stage.addSublayer(filled)
        layer.addSublayer(stage)
        NotificationCenter.default.addObserver(
            self, selector: #selector(restart), name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != drawnSize, bounds.width > 0 else { return }
        drawnSize = bounds.size
        draw()
        restart()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        restart()
    }

    private func draw() {
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2
        let parts: NexusLogo.Parts = metrics.isCrystalOnly ? .crystal : .all
        let pixels = Int((bounds.width * scale).rounded())
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for part in [stage, emptyLogo, filled, fullLogo] { part.frame = bounds }
        switch metrics.ground {
        case .dark:
            emptyLogo.contents = NexusLogo.image(.glass, parts: parts, pixels: pixels)
            fullLogo.contents = NexusLogo.image(.orange, parts: parts, pixels: pixels)
            emptyLogo.opacity = 0.2
        case .light:
            emptyLogo.contents = NexusLogo.image(.gray, parts: parts, pixels: pixels)
            fullLogo.contents = NexusLogo.image(.orange, parts: parts, pixels: pixels)
            emptyLogo.opacity = 1
        case .accent, .filled:
            let isWhite = accentLabelIsWhite || metrics.ground == .filled
            emptyLogo.contents = NexusLogo.image(isWhite ? .glass : .ink, parts: parts, pixels: pixels)
            fullLogo.contents = emptyLogo.contents
            emptyLogo.opacity = 0.28
        }
        glow.isHidden = !metrics.hasGlow
        if metrics.hasGlow {
            glow.contents = NexusLogo.glow
            glow.opacity = 0.55
            glow.frame = bounds.insetBy(
                dx: -bounds.width * NexusLogo.glowMargin, dy: -bounds.height * NexusLogo.glowMargin
            )
        }
        let height = bounds.height
        let length = 1 + 2 * Self.overshoot + 2 * Self.softEdge
        band.bounds = CGRect(
            x: 0, y: 0, width: bounds.width * (1 + 2 * NexusLogo.glowMargin), height: height * length
        )
        band.locations = [0, Self.softEdge / length, 1 - Self.softEdge / length, 1].map { NSNumber(value: Double($0)) }
        band.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    /// Puts the animations in place when it is on screen, and takes them away when it is not.
    @objc private func restart() {
        for part in [stage, filled, band] { part.removeAllAnimations() }
        guard window != nil, isActive, drawnSize != .zero else { return leave() }
        let start = arrive()

        if start > CACurrentMediaTime() {
            let appear = CABasicAnimation(keyPath: "opacity")
            appear.fromValue = 0
            appear.toValue = 1
            appear.duration = 0.25
            appear.beginTime = stage.convertTime(start, from: nil)
            appear.fillMode = .backwards
            stage.add(appear, forKey: "appear")
        }

        guard !UIAccessibility.isReduceMotionEnabled else {
            filled.mask = nil
            let breathe = CABasicAnimation(keyPath: "opacity")
            breathe.fromValue = 0.45
            breathe.toValue = 1
            breathe.duration = 1.8
            breathe.autoreverses = true
            breathe.repeatCount = .infinity
            breathe.isRemovedOnCompletion = false
            breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            filled.add(breathe, forKey: "breathe")
            return
        }

        filled.mask = band
        let travel = bounds.height * (1 + 2 * Self.overshoot + Self.softEdge)
        let middle = bounds.midY
        let rise = CAKeyframeAnimation(keyPath: "position.y")
        rise.values = [middle + travel, middle, middle, middle - travel]
        rise.keyTimes = Self.keyTimes
        rise.timingFunctions = [Self.easing, Self.easing, Self.easing]
        rise.duration = Self.period
        // The first rise starts as it comes into view, not somewhere in the middle.
        rise.beginTime = band.convertTime(start, from: nil)
        rise.fillMode = .backwards
        rise.repeatCount = .infinity
        rise.isRemovedOnCompletion = false
        band.add(rise, forKey: "rise")
    }
}

/// The Nexus logo as shapes: a crystal with an empty play button in it, held by two hands. Drawn
/// once per size and kept, so it is sharp at any size and costs nothing after the first time.
enum NexusLogo {
    enum Parts: Hashable { case all, crystal }
    enum Finish: Hashable {
        /// White with its shading, for the empty state on a dark ground.
        case glass
        /// The same in a mid gray, for a white button.
        case gray
        case orange
        /// The dark of a label on an accent fill.
        case ink
    }

    private struct Piece {
        let outline: [CGPoint]
        let rounding: CGFloat
        /// Each facet, and how it catches the light: 0 the brightest, 3 the darkest.
        let facets: [(points: [CGPoint], tone: Int)]
        var hole: [CGPoint] = []

        /// The outline with its corners rounded, and the play button cut out.
        var shape: CGPath {
            let body = Self.rounded(outline, by: rounding)
            return hole.isEmpty ? body : body.subtracting(Self.rounded(hole, by: 20))
        }

        static func polygon(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            return path
        }

        private static func rounded(_ points: [CGPoint], by width: CGFloat) -> CGPath {
            let path = polygon(points)
            return path.union(path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10))
        }
    }

    private static func points(_ values: CGFloat...) -> [CGPoint] {
        stride(from: 0, to: values.count, by: 2).map { CGPoint(x: values[$0], y: values[$0 + 1]) }
    }

    private static let crystal = Piece(
        outline: points(640, 86, 788, 286, 640, 528, 492, 286), rounding: 26,
        facets: [
            (points(640, 46, 448, 286, 622, 280), 0), (points(640, 46, 832, 286, 622, 280), 1),
            (points(448, 286, 640, 568, 622, 280), 2), (points(832, 286, 640, 568, 622, 280), 3),
        ],
        hole: points(597, 221.6, 708, 286, 597, 350.4)
    )
    private static let rightBase = Piece(
        outline: points(664, 607, 785, 516, 812, 398, 846, 364, 900, 418, 880, 574, 796, 662, 664, 662), rounding: 14,
        facets: [
            (points(650, 607, 778, 514, 806, 392, 846, 344, 829, 546, 650, 641), 0),
            (points(846, 344, 920, 410, 898, 588, 829, 546), 2),
            (points(898, 588, 800, 685, 650, 685, 650, 641, 829, 546), 3),
        ]
    )
    private static let leftBase = Piece(
        outline: points(616, 607, 495, 516, 468, 398, 434, 364, 380, 418, 400, 574, 484, 662, 616, 662), rounding: 14,
        facets: [
            (points(630, 607, 502, 514, 474, 392, 434, 344, 451, 546, 630, 641), 1),
            (points(434, 344, 360, 410, 382, 588, 451, 546), 0),
            (points(382, 588, 480, 685, 630, 685, 630, 641, 451, 546), 2),
        ]
    )
    private static let drawing: [(shape: CGPath, facets: [(path: CGPath, tone: Int)])] =
        [crystal, rightBase, leftBase].map { piece in
            (piece.shape, piece.facets.map { (Piece.polygon($0.points), $0.tone) })
        }

    /// The square of the drawing that is shown, centred on the shape itself.
    static func frame(of parts: Parts) -> CGRect {
        let shape = drawing.prefix(parts == .crystal ? 1 : 3).reduce(CGRect.null) { $0.union($1.shape.boundingBox) }
        let side: CGFloat = parts == .crystal ? 496 : 752
        return CGRect(x: shape.midX - side / 2, y: shape.midY - side / 2, width: side, height: side)
    }

    private struct Key: Hashable {
        let finish: Finish
        let parts: Parts
        let pixels: Int
    }
    private static var kept: [Key: CGImage] = [:]

    static func image(_ finish: Finish, parts: Parts, pixels: Int) -> CGImage? {
        let key = Key(finish: finish, parts: parts, pixels: pixels)
        if let image = kept[key] { return image }
        let image = render(finish, parts: parts, pixels: pixels, margin: 0)?.makeImage()
        kept[key] = image
        return image
    }

    /// How far the glow's picture reaches past the logo's square, as a part of its side.
    static let glowMargin: CGFloat = 0.2
    /// The orange logo blurred once into a small picture. Nothing in it is sharp, so it is stretched
    /// to any size and there is never a live blur.
    static let glow: CGImage? = {
        let pixels = 140
        guard let context = render(.orange, parts: .all, pixels: pixels, margin: glowMargin), let data = context.data
        else { return nil }
        // Three box blurs come within a few percent of a gaussian of 8.5% of the logo's side.
        let sigma = CGFloat(pixels) / (1 + 2 * glowMargin) * 0.085
        let box = UInt32(sigma * 1.88) | 1
        let side = vImagePixelCount(pixels)
        var source = vImage_Buffer(data: data, height: side, width: side, rowBytes: context.bytesPerRow)
        guard let scratch = malloc(context.bytesPerRow * pixels) else { return nil }
        defer { free(scratch) }
        var target = vImage_Buffer(data: scratch, height: side, width: side, rowBytes: context.bytesPerRow)
        for _ in 0..<3 {
            vImageBoxConvolve_ARGB8888(&source, &target, nil, 0, 0, box, box, nil, vImage_Flags(kvImageEdgeExtend))
            memcpy(data, scratch, context.bytesPerRow * pixels)
        }
        return context.makeImage()
    }()

    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func color(_ hex: UInt32, _ alpha: CGFloat = 1, dimmed: CGFloat = 1) -> CGColor {
        let value = RGBColor(hex: hex)
        return CGColor(srgbRed: value.red * dimmed, green: value.green * dimmed, blue: value.blue * dimmed, alpha: alpha)
    }

    private static func render(_ finish: Finish, parts: Parts, pixels: Int, margin: CGFloat) -> CGContext? {
        guard pixels > 0, let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let square = frame(of: parts)
        let shown = square.insetBy(dx: -square.width * margin, dy: -square.height * margin)
        let scale = CGFloat(pixels) / shown.width
        context.translateBy(x: 0, y: CGFloat(pixels))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -shown.minX, y: -shown.minY)
        for piece in drawing.prefix(parts == .crystal ? 1 : 3) {
            context.saveGState()
            context.addPath(piece.shape)
            context.clip()
            if finish == .orange { drawGradient(in: context) }
            if finish == .ink {
                context.setFillColor(color(NexusPalette.ink))
                context.fill(square)
            }
            for facet in piece.facets {
                let tone = tone(finish, facet.tone)
                context.setFillColor(tone)
                context.addPath(facet.path)
                context.fillPath()
                // Solid facets overlap by a hair, or the ground shows through between them.
                if finish == .glass || finish == .gray {
                    context.setStrokeColor(tone)
                    context.setLineWidth(1.5)
                    context.addPath(facet.path)
                    context.strokePath()
                }
            }
            context.restoreGState()
        }
        return context
    }

    private static func tone(_ finish: Finish, _ tone: Int) -> CGColor {
        let white: [UInt32] = [0xFFFFFF, 0xF1EFEE, 0xD5D1CF, 0xB9B3B0]
        switch finish {
        case .glass: return color(white[tone])
        case .gray: return color(white[tone], dimmed: 0.72)
        case .orange:
            return [color(0xFFDC9A, 0.34), color(0xFFDC9A, 0.08), color(0x000000, 0.10), color(0x000000, 0.27)][tone]
        case .ink: return color(0xFFFFFF, [0.22, 0.12, 0.05, 0][tone])
        }
    }

    private static func drawGradient(in context: CGContext) {
        let colors = [NexusPalette.logoLight, NexusPalette.orange, NexusPalette.ember].map { color($0) } as CFArray
        guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.5, 1]) else { return }
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 440, y: 80), end: CGPoint(x: 860, y: 670),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
}
#endif
