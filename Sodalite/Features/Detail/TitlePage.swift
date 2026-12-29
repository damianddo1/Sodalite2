#if os(tvOS)
import SwiftUI

enum TitlePageRest: Equatable {
    case hero
    /// The people, or whatever else comes first below the first screen.
    case firstRow
}

/// The frame every title page shares (DESIGN.md, "Title page"): full-screen artwork fading into near
/// black, one screen of facts and buttons over it, and the rows below.
struct TitlePage<Hero: View, Rows: View>: View {
    let backdropURL: URL?
    /// Gives the page its colour where there is no backdrop.
    let posterURL: URL?
    /// Where focus is, as far as the page's own resting places go.
    let rest: TitlePageRest?
    /// The page has moved down to its rows, so what is above them is off screen.
    var onDeep: (Bool) -> Void = { _ in }
    var onLight: (ArtworkLight) -> Void = { _ in }
    @ViewBuilder let hero: () -> Hero
    @ViewBuilder let rows: () -> Rows

    @State private var stage = ArtworkStage()
    @State private var isDeep = false
    @State private var isScrolled = false
    @State private var position = ScrollPosition()
    @State private var pageHeight: CGFloat = 0
    @State private var rowsHeight: CGFloat = 0
    @State private var hasSettled = false

    private struct RestKey: Equatable {
        let rest: TitlePageRest?
        let isScrolled: Bool
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                hero()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .overlay(alignment: .bottom) {
                        ScrollHintChevron(isVisible: hasSettled && rowsHeight > 0 && !isScrolled)
                            .padding(.bottom, 10)
                    }
                    .containerRelativeFrame(.vertical)

                VStack(alignment: .leading, spacing: 30) { rows() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
                    // Only with rows above it: room to scroll without anything in it would let the
                    // page drift the moment Play takes focus.
                    .padding(.bottom, rowsHeight > 0 ? 100 : 0)
            }
            .artworkGlowLayer()
        }
        // The margin Home has. The rows still run to the edge of the screen.
        .safeAreaPadding(.horizontal, 80)
        .environment(\.artworkStage, stage)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
            pageHeight = height
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            if isScrolled != (offset > ScrollHintPolicy.hideThreshold) { isScrolled.toggle() }
            guard isDeep != (offset > 240) else { return }
            isDeep.toggle()
            onDeep(isDeep)
        }
        // The system parks a selected button well above the lower edge and a selected photo wherever
        // it fits. This page has two places of its own: all of the first screen, and the people with
        // the logo over them.
        .task(id: RestKey(rest: rest, isScrolled: isScrolled)) {
            guard let rest, isScrolled || rest == .firstRow else { return }
            let opening = !hasSettled
            // A focus write rides on the same turn; this lets the system's own scroll start first.
            if !opening { try? await Task.sleep(for: .milliseconds(40)) }
            guard !Task.isCancelled else { return }
            withAnimation(opening ? nil : .easeOut(duration: 0.35)) {
                switch rest {
                case .hero: position.scrollTo(edge: .top)
                case .firstRow: position.scrollTo(y: pageHeight - 44)
                }
            }
        }
        .background { TitleBackdrop(url: backdropURL, posterURL: posterURL, isDeep: isDeep, onLight: onLight) }
        .task {
            try? await Task.sleep(for: .milliseconds(800))
            hasSettled = true
        }
    }
}

/// One title's backdrop with Home's fades and colour pools. It gives the full picture back while
/// another page covers this one, and keeps a thumbnail of it to come back to.
struct TitleBackdrop: View {
    let url: URL?
    let posterURL: URL?
    let isDeep: Bool
    let onLight: (ArtworkLight) -> Void

    private struct Request: Equatable {
        let url: URL?
        let posterURL: URL?
        let isCovered: Bool
    }

    @Environment(\.dependencies) private var dependencies
    @State private var picture: HomeBackdropPicture?
    @State private var shownURL: URL?
    @State private var isCovered = false

    var body: some View {
        ZStack {
            Color(cgColor: HomeBackdrop.base)
            if let picture {
                HomeBackdropLayer(picture: picture, isDeep: isDeep)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { isCovered = false }
        .onDisappear { isCovered = true }
        .task(id: Request(url: url, posterURL: url == nil ? posterURL : nil, isCovered: isCovered)) { await update() }
    }

    private func update() async {
        if isCovered {
            // Past the push's own animation, during which this page is still in sight.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, let full = picture else { return }
            let small = await full.thumbnail()
            guard !Task.isCancelled else { return }
            picture = small
            return
        }
        let auth = ImageAuth.snapshot(dependencies.sessionRegistry)
        let source = url ?? posterURL
        if let source { await HomeBackdropPicture.load(source, auth: auth) }
        guard !Task.isCancelled else { return }
        // A poster only lends its colours. Stretched over the screen it would be a blur.
        var light: ArtworkLight?
        if url == nil, let posterURL { light = await ArtworkReadings.reading(of: [posterURL], card: nil)?.light }
        let made = await HomeBackdropPicture.make(art: url, light: light)
        guard !Task.isCancelled else { return }
        onLight(made.light)
        if picture != nil, shownURL == url {
            picture = made
        } else {
            withAnimation(.easeInOut(duration: 0.35)) { picture = made }
        }
        shownURL = url
    }
}

/// The first screen: what the file is across the top, the poster at lower left, the title and its
/// buttons beside it. Everything is measured from the bottom, so a fact that arrives late grows
/// upward and never moves a button.
struct TitleHero<Logo: View, Buttons: View>: View {
    var scores = TitleScores()
    /// Video, audio and size, or what else belongs in that line.
    var details: [String] = []
    let posterURL: URL?
    var posterIcon = "film"
    /// Year, rating and length, under the poster.
    var facts: [String] = []
    /// A line over the story: the show an episode belongs to, or where a title stands.
    var eyebrow: String?
    var story: String?
    var storyItem: JellyfinItem?
    var credits: [TitleCreditLine] = []
    var focus: FocusState<DetailAction?>.Binding
    let onStory: () -> Void
    @ViewBuilder let logo: () -> Logo
    @ViewBuilder let buttons: () -> Buttons

    static var inset: CGFloat { LayoutMetrics.tv.rowInset }
    private static var poster: CGSize { CGSize(width: 300, height: 450) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TitleDetailsLine(scores: scores, details: details)
                .padding(.top, 56)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 56) {
                posterColumn
                VStack(alignment: .leading, spacing: 18) {
                    logo()
                        .frame(maxWidth: 1250, alignment: .leading)
                        .padding(.bottom, 6)
                    if let eyebrow {
                        Text(verbatim: eyebrow)
                            .font(AppType.meta)
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                    if let story, !story.isEmpty {
                        TitleStory(text: story, spoilerItem: storyItem, action: onStory)
                            .focused(focus, equals: .story)
                            .focusSuppressed(focus.wrappedValue == nil)
                    }
                    if !credits.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(credits) { line in
                                HStack(alignment: .firstTextBaseline, spacing: 14) {
                                    Text(verbatim: line.label).foregroundStyle(.white.opacity(0.55))
                                    Text(verbatim: line.names).foregroundStyle(.white.opacity(0.92))
                                }
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .font(AppType.meta)
                        .lineLimit(1)
                        .frame(maxWidth: 1250, alignment: .leading)
                    }
                    buttons()
                        .padding(.top, 14)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Self.inset)
        .padding(.bottom, 104)
    }

    private var posterColumn: some View {
        VStack(spacing: 18) {
            AsyncCachedImage(url: posterURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                ZStack {
                    Rectangle().fill(.white.opacity(0.08))
                    Image(systemName: posterIcon)
                        .font(.system(size: 60))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
            .frame(width: Self.poster.width, height: Self.poster.height)
            .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
            .overlay {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius).strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
            .accessibilityHidden(true)

            // A blank keeps the poster where it will be once the facts are known.
            Text(verbatim: facts.isEmpty ? " " : facts.joined(separator: "  ·  "))
                .font(AppType.font(size: 24, weight: AppType.Weight.control))
                .foregroundStyle(.white.opacity(0.80))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: Self.poster.width)
    }
}

/// "Director  Jane Doe": the label dimmer than the names.
struct TitleCreditLine: Identifiable, Equatable {
    let label: String
    let names: String
    var id: String { label }

    /// Who made it and who is in it, for the space between the story and the buttons.
    static func lines(for groups: [CreditGroup]) -> [TitleCreditLine] {
        var lines: [TitleCreditLine] = []
        if let makers = groups.first(where: { $0.kind == .directors || $0.kind == .creators }) {
            lines.append(TitleCreditLine(
                label: makers.kind.label(count: makers.people.count),
                names: makers.people.prefix(3).map(\.name).joined(separator: ", ")))
        }
        if let cast = groups.first(where: { $0.kind == .cast }) {
            lines.append(TitleCreditLine(
                label: String(localized: "detail.starring"),
                names: cast.people.prefix(4).map(\.name).joined(separator: ", ")))
        }
        return lines
    }
}

/// A few lines of the story. Selected, it opens in full.
private struct TitleStory: View {
    let text: String
    let spoilerItem: JellyfinItem?
    let action: () -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    var body: some View {
        let isHidden = spoilerItem.map {
            SpoilerReveal.isHidden($0, dependencies: dependencies, appState: appState)
        } ?? false
        Button(action: action) {
            Text(verbatim: text)
                .font(AppType.body)
                .foregroundStyle(.white.opacity(0.90))
                .lineSpacing(4)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .shadow(color: .black.opacity(0.5), radius: 8, y: 1)
                .spoilerVeil(isHidden: isHidden, style: .text)
                .frame(maxWidth: 1150, alignment: .leading)
        }
        .buttonStyle(TitleStoryStyle())
    }
}

/// Text at rest; a faint plate behind it while it is selected.
struct TitleStoryStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius)
                    .fill(.white.opacity(isFocused ? 0.14 : 0))
                    .padding(.horizontal, -20)
                    .padding(.vertical, -12)
            }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(FocusResponse.card.animation, value: isFocused)
    }
}

/// The top line: scores with their source's mark, then what the file is.
struct TitleDetailsLine: View {
    let scores: TitleScores
    let details: [String]

    var body: some View {
        HStack(spacing: 30) {
            if let imdb = scores.imdb {
                HStack(spacing: 10) {
                    Text(verbatim: "IMDb")
                        .font(AppType.font(size: 19, weight: 850))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color(red: 0.96, green: 0.77, blue: 0.09)))
                    Text(verbatim: imdb.formatted(.number.precision(.fractionLength(1))))
                }
                .accessibilityElement(children: .combine)
            }
            if let star = scores.star {
                HStack(spacing: 8) {
                    Image(systemName: "star.fill").font(.system(size: 21)).foregroundStyle(.yellow)
                    Text(verbatim: star.formatted(.number.precision(.fractionLength(1))))
                }
                .accessibilityElement(children: .combine)
            }
            if let tomatoes = scores.tomatoes {
                RottenTomatoesLabel(score: tomatoes, iconHeight: 28)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "Rotten Tomatoes \(tomatoes) %"))
            }
            ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                Text(verbatim: detail)
            }
        }
        .font(AppType.meta)
        .foregroundStyle(.white.opacity(0.92))
        .lineLimit(1)
        .shadow(color: .black.opacity(0.7), radius: 8)
        // The line keeps its height while it is empty.
        .frame(height: 36)
    }
}

/// More Like This from the discovery service: what the library has and what it does not in one row.
struct TitleSimilarRow: View {
    let shelf: DiscoveryShelf
    let onSelect: (DiscoveryEntry) -> Void

    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let metrics = LayoutMetrics.tv
        VStack(alignment: .leading, spacing: 12) {
            Text("detail.similar")
                .rowTitleStyle()
                .padding(.horizontal, metrics.rowInset)
            RowScrollView(leading: metrics.rowInset, trailing: metrics.rowInset, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    ForEach(shelf.entries) { entry in
                        DiscoveryCardButton(entry: entry, artwork: artwork, onSelect: onSelect)
                    }
                }
            }
            .focusSectionCompat()
            .enrichesPosterBadges(shelf.entries.filter(\.item.isInLibrary).map(\.card))
        }
        .task(id: dependencies.discoveryStore.libraryRevision) {
            await dependencies.discoveryStore.fillIn(shelf)
        }
    }
}
#endif
