import SwiftUI

/// What a card shows, as far as its light is concerned.
struct ArtworkSource {
    /// The pictures the card may be showing, best first (the same list its image view tries).
    var urls: [URL]
    /// The title on the card, for the page behind it; nil on a genre or a provider tile.
    var item: JellyfinItem? = nil
    /// The picture for the page behind it, where the card already knows it: a title that is not in
    /// the library has its artwork elsewhere.
    var backdropURL: URL? = nil

    init(_ urls: URL?..., item: JellyfinItem? = nil, backdropURL: URL? = nil) {
        self.urls = urls.compactMap { $0 }
        self.item = item
        self.backdropURL = backdropURL
    }

    /// Nothing for the page behind it to show.
    var isEmpty: Bool { urls.isEmpty && item == nil && backdropURL == nil }
}

extension View {
    /// Makes this piece of artwork a light source while it is selected: it colours the ring drawn
    /// inside it and, on a page with an `ArtworkStage`, lights the page around it.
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

    /// The soft neutral light of a tile that never has artwork, such as Show All. The page behind it
    /// stays as it is, and the tile gets no edge.
    @ViewBuilder
    func neutralLight(isFocused: Bool) -> some View {
        #if os(tvOS)
        modifier(ArtworkLightSource(source: ArtworkSource(), isFocused: isFocused, hasEdge: false))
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
    private(set) var selection: Selection?
    @ObservationIgnored private var selectedCard: UUID?
    @ObservationIgnored private var clearing: Task<Void, Never>?
    /// Ready before its card had told where it stands. A glow read earlier is there at once, and shown
    /// then it slid in from the page's corner.
    @ObservationIgnored private var unplaced: (card: UUID, image: CGImage, size: CGSize)?

    func select(_ card: UUID) {
        selectedCard = card
        unplaced = nil
        clearing?.cancel()
    }

    /// The selected card's artwork has been read. Late answers, for a card already left, are dropped.
    /// Without a `frame` the glow waits for the card's first `move`.
    func light(_ card: UUID, reading: ArtworkReading, source: ArtworkSource, size: CGSize, frame: CGRect?) {
        guard selectedCard == card else { return }
        selection = source.isEmpty ? nil : Selection(card: card, source: source, light: reading.light)
        guard let image = reading.glow else { return }
        guard let frame else {
            unplaced = (card, image, size)
            return
        }
        show(image, behind: card, size: size, frame: frame)
    }

    private func show(_ image: CGImage, behind card: UUID, size: CGSize, frame: CGRect) {
        for glow in glows where glow.id != card { glow.isOn = false }
        // One glow and the one it takes over from: each covers most of the screen.
        if let last = glows.last(where: { $0.id != card })?.id {
            glows.removeAll { $0.id != card && $0.id != last }
        }
        if let existing = glows.first(where: { $0.id == card }) {
            existing.center = CGPoint(x: frame.midX, y: frame.midY)
            existing.isOn = true
        } else {
            let glow = Glow(id: card, image: image, card: size, center: CGPoint(x: frame.midX, y: frame.midY))
            glow.isOn = true
            glows.append(glow)
        }
    }

    func move(_ card: UUID, to frame: CGRect) {
        if let waiting = unplaced, waiting.card == card {
            unplaced = nil
            show(waiting.image, behind: card, size: waiting.size, frame: frame)
            return
        }
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let glow = glows.first(where: { $0.id == card }), glow.center != center else { return }
        glow.center = center
    }

    func deselect(_ card: UUID) {
        glows.first { $0.id == card }?.isOn = false
        if unplaced?.card == card { unplaced = nil }
        guard selectedCard == card else { return }
        selectedCard = nil
        // Between two cards nothing is selected for a moment. The page keeps the last title until the
        // selection has really left the cards, so a held arrow key changes nothing behind the rows.
        clearing?.cancel()
        clearing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.selection = nil
        }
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
    /// A card has to hold focus this long before anything is drawn for it, seen before or not, so a
    /// held arrow key does no work for the titles it passes. Longer than the remote's key repeat.
    static let rest: Duration = .milliseconds(150)
}

private struct ArtworkLightSource: ViewModifier {
    let source: ArtworkSource
    let isFocused: Bool
    var hasEdge = true

    /// Holds the frame without redrawing anything for it: a scroll reports here on every frame.
    private final class FrameBox {
        /// Only while the card `tracks`: at any other time the row may have moved since.
        var frame: CGRect?
        var size = CGSize.zero
    }

    @Environment(\.artworkStage) private var stage
    @State private var id = UUID()
    @State private var box = FrameBox()
    @State private var light = ArtworkLight.neutral
    /// Lit or still fading, so its glow has to keep up with it. Only such a card watches its place on
    /// the page: with all of them watching, every frame of a scroll called back once per card.
    @State private var tracks = false

    func body(content: Content) -> some View {
        content
            // The faint edge every picture has. One plain colour: a gradient edge has to be painted by
            // the processor for every card a scroll brings in.
            .overlay {
                if hasEdge {
                    RoundedRectangle(cornerRadius: ArtworkCorner.radius)
                        .strokeBorder(.white.opacity(0.12), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
            .environment(\.artworkLight, light)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { box.size = $0 }
            .background {
                if tracks, stage != nil {
                    Color.clear
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: ArtworkStage.space) } action: { frame in
                            box.frame = frame
                            stage?.move(id, to: frame)
                        }
                }
            }
            .task(id: isFocused) { await follow(isFocused) }
            .onDisappear {
                stopTracking()
                stage?.deselect(id)
                stage?.discard(id)
            }
    }

    private func follow(_ isFocused: Bool) async {
        guard isFocused else {
            stage?.deselect(id)
            guard tracks else { return }
            try? await Task.sleep(for: .seconds(ArtworkLightTiming.glow + 0.1))
            guard !Task.isCancelled else { return }
            stopTracking()
            stage?.discard(id)
            return
        }
        stage?.select(id)
        try? await Task.sleep(for: ArtworkLightTiming.rest)
        guard !Task.isCancelled else { return }
        tracks = true
        let card = stage == nil ? nil : box.size
        var reading = ArtworkReadings.known(source.urls, card: card)
        if reading == nil { reading = await ArtworkReadings.light(of: source.urls, card: card) }
        guard let reading, !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.3)) { light = reading.light }
        stage?.light(id, reading: reading, source: source, size: box.size, frame: box.frame)
    }

    private func stopTracking() {
        tracks = false
        box.frame = nil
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
            // The fade is the picture's alone: without this it also eased the glow's way after its card.
            .geometryGroup()
            .offset(x: glow.center.x - width / 2, y: glow.center.y - height / 2)
            // Only this: switched on here, a glow whose card had already been left stayed for good.
            .onAppear { hasAppeared = true }
    }
}
#endif
