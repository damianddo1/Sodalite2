#if os(tvOS)
import SwiftUI

/// The places a title page comes to rest at.
enum TitlePageRest: Hashable {
    case hero, episodes, people
    /// A row of titles, by its name.
    case titles(String)
}

/// Where on the page each of them begins. Only read when focus changes, so nothing redraws for it.
@MainActor final class TitlePageAnchors {
    /// A row that knows for itself when focus is in it.
    fileprivate var onFocus: (TitlePageRest, Bool) -> Void = { _, _ in }
    fileprivate var frames: [TitlePageRest: CGRect] = [:]
    fileprivate var pageHeight: CGFloat = 0
    fileprivate var contentHeight: CGFloat = 0
    fileprivate var offset: CGFloat = 0

    /// The seasons and their episodes stand at the foot of the screen, where moving between the two
    /// scrolls nothing. The people stand at the top.
    fileprivate func offset(for rest: TitlePageRest) -> CGFloat? {
        if rest == .hero { return 0 }
        guard let section = frames[rest] else { return nil }
        if case .titles = rest { return min(section.minY - 36, max(0, contentHeight - pageHeight)) }
        let top = section.minY - 44
        return max(0, rest == .episodes ? min(top, section.maxY + 30 - pageHeight) : top)
    }
}

extension EnvironmentValues {
    @Entry fileprivate var titlePageAnchors: TitlePageAnchors?
}

extension View {
    /// Marks the section the page scrolls to when focus enters it.
    func titlePageSection(_ rest: TitlePageRest, isFocused: Bool = false) -> some View {
        modifier(TitlePageSection(rest: rest, isFocused: isFocused))
    }
}

private struct TitlePageSection: ViewModifier {
    let rest: TitlePageRest
    let isFocused: Bool
    @Environment(\.titlePageAnchors) private var anchors

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: ArtworkStage.space) } action: {
            anchors?.frames[rest] = $0
        }
        .onChange(of: isFocused) { _, isFocused in anchors?.onFocus(rest, isFocused) }
    }
}

/// The frame every title page shares (DESIGN.md, "Title page"): full-screen artwork fading into near
/// black, one screen of facts and buttons over it, and the rows below.
struct TitlePage<Hero: View, Rows: View>: View {
    let backdropURL: URL?
    /// Gives the page its colour where there is no backdrop.
    let posterURL: URL?
    /// Where focus is, as far as the page's own resting places go.
    let rest: TitlePageRest?
    /// How much of the first row shows under the first screen.
    var peek: CGFloat = 0
    /// The page has moved down to its rows, so what is above them is off screen.
    var onDeep: (Bool) -> Void = { _ in }
    var onLight: (ArtworkLight) -> Void = { _ in }
    @ViewBuilder let hero: () -> Hero
    @ViewBuilder let rows: () -> Rows

    @State private var stage = ArtworkStage()
    @State private var isDeep = false
    @State private var isScrolled = false
    @State private var position = ScrollPosition()
    @State private var anchors = TitlePageAnchors()
    @State private var focusedRow: TitlePageRest?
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
                        ScrollHintChevron(isVisible: hasSettled && rowsHeight > 0 && !isScrolled && peek == 0)
                            .padding(.bottom, 10)
                    }
                    .containerRelativeFrame(.vertical) { height, _ in max(0, height - peek) }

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
        .environment(\.titlePageAnchors, anchors)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGSize.self) {
            CGSize(width: $0.containerSize.height, height: $0.contentSize.height)
        } action: { _, heights in
            anchors.pageHeight = heights.width
            anchors.contentHeight = heights.height
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            anchors.offset = offset
            if isScrolled != (offset > ScrollHintPolicy.hideThreshold) { isScrolled.toggle() }
            guard isDeep != (offset > 240) else { return }
            isDeep.toggle()
            onDeep(isDeep)
        }
        // The system parks a selected button well above the lower edge and a selected photo wherever
        // it fits. This page has two places of its own: all of the first screen, and the people with
        // the logo over them.
        .onAppear {
            // Only the one value, not the page: the anchors belong to the page, so holding it here
            // would keep every closed page in memory.
            let focusedRow = $focusedRow
            anchors.onFocus = { row, isFocused in
                if isFocused {
                    focusedRow.wrappedValue = row
                } else if focusedRow.wrappedValue == row {
                    focusedRow.wrappedValue = nil
                }
            }
        }
        .task(id: RestKey(rest: rest ?? focusedRow, isScrolled: isScrolled)) {
            guard let rest = rest ?? focusedRow, isScrolled || rest != .hero else { return }
            let opening = !hasSettled
            // A focus write rides on the same turn; this lets the system's own scroll start first.
            // The season bar centers its tab a little later than that, and takes the page along.
            if !opening { try? await Task.sleep(for: .milliseconds(rest == .episodes ? 120 : 40)) }
            guard !Task.isCancelled else { return }
            scroll(to: rest, animated: !opening)
            // The system can still be following the focus at that point and win. Look again, twice.
            guard !opening else { return }
            for _ in 0..<2 {
                try? await Task.sleep(for: .milliseconds(420))
                guard !Task.isCancelled else { return }
                if let target = anchors.offset(for: rest), abs(target - anchors.offset) > 8 {
                    scroll(to: rest, animated: true)
                }
            }
        }
        .background { TitleBackdrop(url: backdropURL, posterURL: posterURL, isDeep: isDeep, onLight: onLight) }
        .task {
            try? await Task.sleep(for: .milliseconds(800))
            hasSettled = true
        }
    }

    private func scroll(to rest: TitlePageRest, animated: Bool) {
        guard let target = anchors.offset(for: rest) else { return }
        withAnimation(animated ? .easeOut(duration: 0.35) : nil) {
            if rest == .hero { position.scrollTo(edge: .top) } else { position.scrollTo(y: target) }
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
    /// Between the buttons and the foot of the first screen.
    var bottomInset: CGFloat = 104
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
                            .rowTitleStyle()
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
        .padding(.bottom, bottomInset)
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
struct TitleStory: View {
    let text: String
    let spoilerItem: JellyfinItem?
    var lines = 3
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
                .lineLimit(lines)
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

/// Titles from the discovery service, what the library has and what it does not in one row. On a
/// person's page each carries what that person did in it.
struct TitleSimilarRow: View {
    var title: LocalizedStringKey = "detail.similar"
    let shelf: DiscoveryShelf
    var roles: [String: String] = [:]
    let onSelect: (DiscoveryEntry) -> Void

    @Environment(\.dependencies) private var dependencies
    @FocusState private var focusedID: String?
    /// Where focus was in the row, for coming back to it from below or from above.
    @State private var lastID: String?

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let metrics = LayoutMetrics.tv
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .rowTitleStyle()
                .padding(.horizontal, metrics.rowInset)
            RowScrollView(leading: metrics.rowInset, trailing: metrics.rowInset, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    ForEach(shelf.entries) { entry in
                        DiscoveryCardButton(entry: entry, artwork: artwork, caption: roles[entry.id], onSelect: onSelect)
                            .focused($focusedID, equals: entry.id)
                    }
                }
            }
            .focusSectionCompat()
            .defaultFocus($focusedID, lastID ?? shelf.entries.first?.id, priority: .userInitiated)
            .onChange(of: focusedID) { _, id in if let id { lastID = id } }
            .enrichesPosterBadges(shelf.entries.filter(\.item.isInLibrary).map(\.card))
        }
        .titlePageSection(.titles(shelf.id), isFocused: focusedID != nil)
        .task(id: dependencies.discoveryStore.libraryRevision) {
            await dependencies.discoveryStore.fillIn(shelf)
        }
    }
}
#endif
