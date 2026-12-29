import SwiftUI

/// What a card shows, as far as its light is concerned.
struct ArtworkSource {
    /// The pictures the card may be showing, best first (the same list its image view tries).
    var urls: [URL]
    /// The title on the card, for the page behind it; nil on a genre or a provider tile.
    var item: JellyfinItem? = nil

    init(_ urls: URL?..., item: JellyfinItem? = nil) {
        self.urls = urls.compactMap { $0 }
        self.item = item
    }
}

extension View {
    /// Makes this piece of artwork a light source while it is selected: it colours the ring drawn
    /// inside it and, on a page with an `ArtworkStage`, lights the page and the posters around it.
    ///
    /// Goes around the artwork WITH its `MediaFocusRing`, inside the card's lift. Apple TV only.
    @ViewBuilder
    func artworkLight(_ source: ArtworkSource, isFocused: Bool) -> some View {
        #if os(tvOS)
        modifier(ArtworkLightSource(source: source, isFocused: isFocused))
        #else
        self
        #endif
    }

    /// The layer the cards' glow is drawn on: behind these rows, never inside one, because a row is
    /// a scroll view and would cut the light off in a straight line.
    @ViewBuilder
    func artworkGlowLayer() -> some View {
        #if os(tvOS)
        modifier(ArtworkGlowLayer())
        #else
        self
        #endif
    }
}

#if os(tvOS)

/// The light on one page: which title is selected, what it gives off, and what the page shows
/// behind it. A page that wants none of this simply has no stage.
@MainActor @Observable
final class ArtworkStage {

    /// One title's glow. The title being left keeps its own while it fades, so each follows its own
    /// card if the row is still moving.
    @MainActor @Observable
    final class Glow: Identifiable {
        let id: UUID
        let image: CGImage
        let card: CGSize
        var center: CGPoint
        var isOn = false

        init(id: UUID, image: CGImage, card: CGSize, center: CGPoint) {
            self.id = id
            self.image = image
            self.card = card
            self.center = center
        }
    }

    /// The selected card as the posters around it see it. Published once per selection, not per
    /// scrolled frame: a row moves as one, so what its cards are to each other does not change.
    struct Lamp: Equatable {
        let card: UUID
        let frame: CGRect
        let light: ArtworkLight
    }

    /// The selected title, for the page's backdrop.
    struct Selection: Equatable {
        let card: UUID
        let source: ArtworkSource
        let light: ArtworkLight

        static func == (lhs: Selection, rhs: Selection) -> Bool {
            lhs.card == rhs.card && lhs.light == rhs.light && lhs.source.urls == rhs.source.urls
        }
    }

    static let space = NamedCoordinateSpace.named("artworkStage")

    private(set) var glows: [Glow] = []
    private(set) var lamp: Lamp?
    private(set) var selection: Selection?
    @ObservationIgnored private var selectedCard: UUID?

    func select(_ card: UUID) {
        selectedCard = card
    }

    /// The selected card's artwork has been read. Late answers, for a card already left, are dropped.
    func light(_ card: UUID, reading: ArtworkReading, source: ArtworkSource, size: CGSize, frame: CGRect) {
        guard selectedCard == card else { return }
        lamp = Lamp(card: card, frame: frame, light: reading.light)
        selection = Selection(card: card, source: source, light: reading.light)
        guard let image = reading.glow else { return }
        for glow in glows where glow.id != card { glow.isOn = false }
        if let existing = glows.first(where: { $0.id == card }) {
            existing.center = CGPoint(x: frame.midX, y: frame.midY)
            existing.isOn = true
        } else {
            glows.append(Glow(id: card, image: image, card: size, center: CGPoint(x: frame.midX, y: frame.midY)))
        }
    }

    func move(_ card: UUID, to frame: CGRect) {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let glow = glows.first(where: { $0.id == card }), glow.center != center else { return }
        glow.center = center
    }

    func deselect(_ card: UUID) {
        glows.first { $0.id == card }?.isOn = false
        guard selectedCard == card else { return }
        selectedCard = nil
        lamp = nil
        selection = nil
    }

    /// Once a glow has faded out it is only a transparent picture for the GPU to blend.
    func discard(_ card: UUID) {
        glows.removeAll { $0.id == card && !$0.isOn }
    }
}

extension EnvironmentValues {
    @Entry var artworkStage: ArtworkStage?
}

/// How long the light takes to come and go.
enum ArtworkLightTiming {
    static let glow: TimeInterval = 0.42
    /// A card has to hold focus this long before anything is drawn for it, so a held arrow key does
    /// no work for the titles it passes.
    static let rest: Duration = .milliseconds(60)
}

private struct ArtworkLightSource: ViewModifier {
    let source: ArtworkSource
    let isFocused: Bool

    /// Holds the frame without redrawing anything for it: a scroll reports here on every frame.
    private final class FrameBox {
        var frame = CGRect.zero
        var size = CGSize.zero
        /// Still lit or still fading, so its glow has to keep up with it.
        var tracks = false
    }

    @Environment(\.artworkStage) private var stage
    @State private var id = UUID()
    @State private var box = FrameBox()
    @State private var light = ArtworkLight.neutral

    func body(content: Content) -> some View {
        content
            // The faint edge every picture has, a little brighter along the top.
            .overlay {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius)
                    .strokeBorder(
                        LinearGradient(
                            stops: [.init(color: .white.opacity(0.24), location: 0), .init(color: .white.opacity(0.08), location: 0.12)],
                            startPoint: .top, endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                    .allowsHitTesting(false)
            }
            .environment(\.artworkLight, light)
            .overlay {
                if let stage { NeighborLight(stage: stage, id: id) { box.frame } }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { box.size = $0 }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: ArtworkStage.space) } action: { frame in
                box.frame = frame
                if box.tracks { stage?.move(id, to: frame) }
            }
            .task(id: isFocused) { await follow(isFocused) }
            .onDisappear {
                stage?.deselect(id)
                stage?.discard(id)
            }
    }

    private func follow(_ isFocused: Bool) async {
        guard isFocused else {
            guard box.tracks else { return }
            stage?.deselect(id)
            try? await Task.sleep(for: .seconds(ArtworkLightTiming.glow + 0.1))
            guard !Task.isCancelled else { return }
            box.tracks = false
            stage?.discard(id)
            return
        }
        box.tracks = true
        stage?.select(id)
        let card = stage == nil ? nil : box.size
        var reading = source.urls.lazy.compactMap { ArtworkReadings.known($0, card: card) }.first
        if reading == nil {
            try? await Task.sleep(for: ArtworkLightTiming.rest)
            guard !Task.isCancelled else { return }
            reading = await ArtworkReadings.reading(of: source.urls, card: card)
        }
        guard let reading, !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { light = reading.light }
        stage?.light(id, reading: reading, source: source, size: box.size, frame: box.frame)
    }
}

/// The little light a poster catches on the side facing the selected one, gone by 420 points.
private struct NeighborLight: View {
    let stage: ArtworkStage
    let id: UUID
    let frame: () -> CGRect

    var body: some View {
        let caught = Self.caught(by: frame(), from: stage.lamp, self: id)
        ZStack {
            if let caught {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius)
                    .strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: caught.color.opacity(caught.strength), location: 0),
                                .init(color: caught.color.opacity(caught.strength * 0.25), location: 0.22),
                                .init(color: caught.color.opacity(0), location: 0.5),
                            ],
                            startPoint: caught.side, endPoint: caught.farSide
                        ),
                        lineWidth: 5
                    )
                    .blur(radius: 1.5)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: ArtworkLightTiming.glow), value: caught)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    struct Caught: Equatable {
        let color: Color
        let strength: Double
        let side: UnitPoint
        let farSide: UnitPoint
    }

    static func caught(by frame: CGRect, from lamp: ArtworkStage.Lamp?, self id: UUID) -> Caught? {
        guard let lamp, lamp.card != id, frame.width > 0 else { return nil }
        let gapX = max(lamp.frame.minX - frame.maxX, 0, frame.minX - lamp.frame.maxX)
        let gapY = max(lamp.frame.minY - frame.maxY, 0, frame.minY - lamp.frame.maxY)
        let distance = hypot(gapX, gapY)
        guard distance <= 420 else { return nil }
        let dx = lamp.frame.midX - frame.midX, dy = lamp.frame.midY - frame.midY
        let length = max(hypot(dx, dy), 1)
        let side = UnitPoint(x: 0.5 + 0.5 * dx / length, y: 0.5 + 0.5 * dy / length)
        return Caught(
            color: lamp.light.one.color,
            strength: 0.78 * exp(-distance / 130),
            side: side,
            farSide: UnitPoint(x: 1 - side.x, y: 1 - side.y)
        )
    }
}

private struct ArtworkGlowLayer: ViewModifier {
    @Environment(\.artworkStage) private var stage

    func body(content: Content) -> some View {
        content
            .background(alignment: .topLeading) {
                if let stage { GlowField(stage: stage) }
            }
            .coordinateSpace(ArtworkStage.space)
    }
}

private struct GlowField: View {
    let stage: ArtworkStage

    var body: some View {
        Color.clear.overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(stage.glows) { GlowView(glow: $0) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Its own view, so a scrolling row moves one picture and redraws nothing else.
private struct GlowView: View {
    let glow: ArtworkStage.Glow
    /// The first frame is drawn dark, or there would be nothing to fade in from.
    @State private var hasAppeared = false

    var body: some View {
        let width = glow.card.width + 2 * ArtworkGlow.reach
        let height = glow.card.height + 2 * ArtworkGlow.reach
        Image(decorative: glow.image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: width, height: height)
            .opacity(glow.isOn && hasAppeared ? 0.95 : 0)
            .animation(.linear(duration: ArtworkLightTiming.glow), value: glow.isOn && hasAppeared)
            .offset(x: glow.center.x - width / 2, y: glow.center.y - height / 2)
            .onAppear {
                hasAppeared = true
                glow.isOn = true
            }
    }
}
#endif
