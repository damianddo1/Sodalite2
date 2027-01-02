#if os(iOS)
import SwiftUI

/// What lights a title's page on the iPhone and where the page stands. It belongs to the page and not to
/// its contents, so the color is there before the title's details are.
@MainActor @Observable
final class PhoneTitleLight {
    private(set) var art: PhoneHomeLight.Art?
    private(set) var light = ArtworkLight.neutral
    /// The picture steps back once the title has gone.
    private(set) var isPastTitle = false
    /// Scrolled far enough for the top edge to need shade.
    private(set) var hasLeftTop = false

    @ObservationIgnored fileprivate var sections: [String: CGFloat] = [:]
    @ObservationIgnored fileprivate var offset: CGFloat = 0
    /// The section that was last at rest under the top of the screen, and how far above the top it began.
    @ObservationIgnored fileprivate var resting: (id: String, distance: CGFloat)?

    fileprivate func scroll(to offset: CGFloat, title: CGFloat) {
        self.offset = offset
        let left = offset > 40, past = offset > title * 0.4
        if hasLeftTop != left { hasLeftTop = left }
        if isPastTitle != past { isPastTitle = past }
    }

    fileprivate func rest() {
        resting = PhonePageAnchor.section(at: offset, in: sections)
    }

    /// `pictures` are the same one, smallest first. What Home has already shown stands at once, so
    /// opening a title is one soft step from its color to its picture.
    fileprivate func show(_ pictures: [URL], lentBy poster: URL?, auth: ImageAuth?) async {
        // Home may have shown the same picture in another size.
        if art == nil, let copy = pictures.lazy.compactMap({ ImageCache.shared.copy(of: $0) }).first {
            art = .init(url: copy.url, image: copy.image)
            await take(light: copy.url)
        }
        for (index, url) in pictures.enumerated() {
            // The small one is only there to be quick.
            if index < pictures.count - 1, let art, art.url != url, PictureCopies.name(of: art.url) == PictureCopies.name(of: url) { continue }
            let isFirst = art == nil, isKnown = ImageCache.shared.image(for: url) != nil
            guard let picture = await PhoneHomeLight.picture(url, auth), !Task.isCancelled else { continue }
            let new = PhoneHomeLight.Art(url: url, image: picture)
            guard new != art else { continue }
            // The sharper copy of the same picture takes its place without a fade.
            if isFirst, !isKnown { withAnimation(.easeInOut(duration: 0.5)) { art = new } } else { art = new }
            await take(light: url)
        }
        // A poster only lends its color. Stretched over the screen it would be a blur.
        if pictures.isEmpty, let poster {
            if art != nil { withAnimation(.easeInOut(duration: 0.5)) { art = nil } }
            _ = await PhoneHomeLight.picture(poster, auth)
            await take(light: poster)
        }
    }

    private func take(light url: URL) async {
        guard let new = await PhoneGlow.reading(of: [url], card: nil)?.light, !Task.isCancelled, new != light else { return }
        if light == .neutral { withAnimation(.easeInOut(duration: 0.6)) { light = new } }
    }
}

/// Behind a title's page: its own picture and its two colors.
struct PhoneTitleGround: View {
    let state: PhoneTitleLight
    var pictures: [URL] = []
    /// Gives the page its color where there is no picture.
    var poster: URL?

    @Environment(\.dependencies) private var dependencies

    var body: some View {
        GeometryReader { geometry in
            PhonePicturedGround(
                art: state.art ?? known, light: state.light, height: PhoneMetrics(size: geometry.size).art,
                isDimmed: state.isPastTitle)
        }
        .ignoresSafeArea()
        .task(id: pictures + [poster].compactMap { $0 }) {
            await state.show(pictures, lentBy: poster, auth: ImageAuth.snapshot(dependencies.sessionRegistry))
        }
    }

    /// The picture another page has already shown, there from the first frame on.
    private var known: PhoneHomeLight.Art? {
        for url in pictures { if let image = ImageCache.shared.image(for: url) { return .init(url: url, image: image) } }
        return pictures.lazy.compactMap { ImageCache.shared.copy(of: $0) }.first.map { .init(url: $0.url, image: $0.image) }
    }
}

/// The room a page has, handed to everything on it.
struct PhonePageSpace: Equatable {
    /// The whole screen, bars included.
    let size: CGSize
    let insets: EdgeInsets
    let metrics: PhoneMetrics

    /// What the clock and the bar take on the right of a folding phone.
    var rail: CGFloat { insets.trailing }

    init(_ geometry: GeometryProxy) { self.init(inside: geometry.size, insets: geometry.safeAreaInsets) }

    init(inside: CGSize, insets: EdgeInsets) {
        self.insets = insets
        size = CGSize(
            width: inside.width + insets.leading + insets.trailing,
            height: inside.height + insets.top + insets.bottom)
        metrics = PhoneMetrics(size: size).clear(of: insets)
    }
}

extension View {
    /// Apple's own scroll bar for a long page, which can be held and dragged. It stands at the right edge of
    /// the cards, clear of a folding phone's side bar, from `top` down to the bar at the bottom. `beside` is the
    /// room something else takes at that edge.
    func phoneScrollBar(_ space: PhonePageSpace, top: CGFloat, beside: CGFloat = 0) -> some View {
        contentMargins(
            .all, EdgeInsets(top: top, leading: 0, bottom: space.insets.bottom + 8, trailing: max(space.rail, beside)),
            for: .scrollIndicators)
    }
}

extension EnvironmentValues {
    @Entry fileprivate var phoneTitleLight: PhoneTitleLight?
}

/// The frame every title, person and collection page shares on the iPhone: what it is, then rows, over a
/// ground that stands still. The system's own bar keeps its Back button, and with it the swipe back.
struct PhoneTitlePage<Hero: View, Rows: View>: View {
    static var space: String { "phoneTitle" }

    let state: PhoneTitleLight
    @ViewBuilder let hero: (PhonePageSpace) -> Hero
    @ViewBuilder let rows: (PhonePageSpace) -> Rows

    @State private var position = ScrollPosition()
    @State private var heroHeight: CGFloat = 500
    @State private var ahead = PhonePicturesAhead()
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    hero(space)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heroHeight = $0 }
                    rows(space)
                }
                .frame(width: space.size.width, alignment: .leading)
                .padding(.bottom, space.metrics.bottom + space.insets.bottom)
                .coordinateSpace(.named(Self.space))
            }
            .scrollPosition($position)
            // The page draws its own shade, without the system's blur.
            .scrollEdgeEffectHidden(true, for: .top)
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: {
                state.scroll(to: $1, title: heroHeight)
                ahead.offset = $1
            }
            .onScrollPhaseChange { _, phase in if phase == .idle { state.rest() } }
            .onChange(of: space.size.height, initial: true) { ahead.height = $1 }
            .onChange(of: space.size) { _, _ in hold(bar: space.metrics.isPad ? 80 : space.metrics.shape == .openTall ? 60 : 0) }
            .overlay(alignment: .top) { PhoneTopShade(isShown: state.hasLeftTop, metrics: space.metrics, isStrong: true) }
        }
        .foregroundStyle(.white)
        .environment(\.phoneTitleLight, state)
        .environment(\.phonePicturesAhead, ahead)
        .onAppear { ahead.start(ImageAuth.snapshot(dependencies.sessionRegistry)) }
        .onDisappear { ahead.rest() }
        .keepsPhoneMarks()
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        // Menus and alerts of the system, which would take the app's accent.
        .tint(.white)
    }

    /// Opened, closed or turned: what was at the top of the screen stays there.
    private func hold(bar: CGFloat) {
        let resting = state.resting
        Task {
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(60))
                if let resting {
                    guard let offset = PhonePageAnchor.offset(of: resting, in: state.sections, bar: bar) else { return }
                    position.scrollTo(y: offset)
                } else {
                    position.scrollTo(edge: .top)
                }
            }
            state.resting = resting
        }
    }
}

extension View {
    /// Marks a part of the page that keeps its place when the phone is opened or closed.
    func phoneSection(_ id: String) -> some View { modifier(PhoneSection(id: id)) }
}

private struct PhoneSection: ViewModifier {
    let id: String
    @Environment(\.phoneTitleLight) private var state

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("phoneTitle")).minY } action: {
                state?.sections[id] = $0
            }
            .onDisappear { state?.sections[id] = nil }
    }
}

/// A sideways row under its title. Cards fade out before they reach the clock and the bar.
struct PhoneStrip<Content: View>: View {
    var title: Text?
    let space: PhonePageSpace
    var alignment = VerticalAlignment.top
    /// The card the row begins at.
    var start: String?
    /// One for each card, to be loaded before the cards come on screen.
    var pictures: [URL?] = []
    /// The place of the card the row begins at, and how wide a card is where it is no poster.
    var first = 0
    var card: CGFloat?
    @ViewBuilder let content: () -> Content

    @State private var position = ScrollPosition(idType: String.self)
    @State private var row = UUID()
    @Environment(\.phonePicturesAhead) private var ahead

    var body: some View {
        let metrics = space.metrics, pitch = (card ?? metrics.poster.width) + metrics.spacing
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                title
                    .phoneText(.rowTitle)
                    .lineLimit(1)
                    .padding(.leading, metrics.margin)
                    .padding(.trailing, metrics.margin + space.rail)
                    .padding(.top, 22)
                    .accessibilityAddTraits(.isHeader)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: alignment, spacing: metrics.spacing, content: content)
                    .scrollTargetLayout()
                    .padding(.top, PhoneMetrics.above)
                    .padding(.bottom, PhoneMetrics.below)
            }
            .contentMargins(.horizontal, metrics.margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollPosition($position, anchor: .leading)
            .modifier(PhoneRowEnd(rail: space.rail))
            .onScrollGeometryChange(for: Int.self) { Int(max(0, $0.contentOffset.x + $0.contentInsets.leading) / pitch) } action: { _, index in
                ahead?.set(row) { $0.first = index }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("phoneTitle")).minY } action: { top in
            ahead?.set(row) { $0.top = top }
        }
        .onChange(of: pictures, initial: true) { old, new in
            ahead?.set(row) {
                if $0.pictures.isEmpty { $0.first = first }
                $0.pictures = new
                $0.visible = Int((space.size.width - space.rail) / pitch) + 1
            }
        }
        .onDisappear { ahead?.remove(row) }
        .onChange(of: start, initial: true) { old, new in
            guard let new else { return }
            // Once the row has its cards.
            Task {
                try? await Task.sleep(for: .milliseconds(old == new ? 30 : 60))
                position.scrollTo(id: new, anchor: .leading)
            }
        }
    }
}

struct PhoneRowEnd: ViewModifier {
    let rail: CGFloat

    func body(content: Content) -> some View {
        content
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                }
            }
            .padding(.trailing, rail)
    }
}
#endif
