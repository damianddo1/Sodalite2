import SwiftUI

enum MediaCardStyle: Sendable {
    case poster    // Vertical 2:3 (movies, series)
    case landscape // Horizontal 16:9 (episodes, continue watching)
    case square    // 1:1 (album / music covers)

}

struct MediaCard: View {
    let item: JellyfinItem
    let imageURL: URL?
    /// Tried when `imageURL` is nil or fails (e.g. series Thumb to backdrop/episode still for Continue Watching).
    let fallbackURL: URL?
    let style: MediaCardStyle

    /// Passed explicitly because tvOS's `@Environment(\.isFocused)` doesn't propagate reliably through Button labels; caller forwards from `FocusableCard` or a `@FocusState` match.
    let isFocused: Bool

    /// Sodalite#66. Set where the row paints show-level art (Continue Watching on Backdrop or
    /// Thumb): a series backdrop is marketing art, so the spoiler veil stays off the image.
    let showsSeriesArtwork: Bool
    /// Server name for a same-name collection or playlist from another server (Sodalite#85).
    let serverLabel: String?
    /// See `ArtworkSource.backdropURL`.
    let backdropURL: URL?
    /// A size the row chose for itself, in place of the tier's and of the larger-cards factor.
    let fixedSize: CGSize?

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState
    @Environment(\.horizontalSizeClass) private var hSizeClass

    /// Enlarge factor from Appearance settings (1.0 normal), applied to every style so rows stay proportional.
    private var scale: CGFloat { fixedSize == nil ? dependencies.appearancePreferences.cardScale : 1 }

    private var cardSize: CGSize {
        if let fixedSize { return fixedSize }
        let base = LayoutMetrics.current(hSizeClass).size(for: style)
        return CGSize(width: base.width * scale, height: base.height * scale)
    }
    private var cardWidth: CGFloat { cardSize.width }

    /// Off the tier's poster width, not this card's, so a landscape card wears the same pill as the
    /// poster beside it (Sodalite#79). The watched badge opposite reads the same width (Sodalite#89).
    private var tierPosterWidth: CGFloat { LayoutMetrics.current(hSizeClass).posterSize.width }

    private var badgeFontSize: CGFloat {
        PosterBadgeMetrics.fontSize(posterWidth: tierPosterWidth, scale: scale)
    }
    private var cardHeight: CGFloat { cardSize.height }

    init(
        item: JellyfinItem,
        imageURL: URL?,
        fallbackURL: URL? = nil,
        style: MediaCardStyle = .poster,
        isFocused: Bool = false,
        showsSeriesArtwork: Bool = false,
        serverLabel: String? = nil,
        backdropURL: URL? = nil,
        fixedSize: CGSize? = nil
    ) {
        self.item = item
        self.imageURL = imageURL
        self.fallbackURL = fallbackURL
        self.style = style
        self.isFocused = isFocused
        self.showsSeriesArtwork = showsSeriesArtwork
        self.serverLabel = serverLabel
        self.backdropURL = backdropURL
        self.fixedSize = fixedSize
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            posterImage
            if !Self.captionsInside(style) { itemInfo }
        }
        .frame(width: cardWidth)
        .accessibilityElement(children: .combine)
        .accessibilityValue(accessibilityProgress)
    }

    private var posterImage: some View {
        AsyncCachedImage(url: imageURL, fallbackURL: fallbackURL) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Rectangle()
                    .fill(Color.Theme.surface)
                Image(systemName: Self.symbol(for: item.type))
                    .font(.system(size: 40))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: cardWidth, height: cardHeight)
        // Sodalite#50: before the clip so the blur cannot bleed past the tile edge. No type check
        // here, the policy already passes everything that is not an unseen episode or movie.
        .spoilerVeil(for: item, style: .image, veils: !showsSeriesArtwork)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        // The clip is visual only, so without this the artwork stays TAPPABLE where it is invisible.
        // A fill-scaled image overflows the card on one axis by design: a 16:9 still in a 2:3 card
        // draws 320pt wide inside a 120pt frame, so it reached 100pt past both edges and, being a
        // later sibling in the row, sat on top of the card to its left and answered its taps
        // (measured on device, discussion #98: a tap at x=89 fired the card whose frame is 148..268).
        // Only cards whose artwork aspect matches their style were ever safe, which is why it showed
        // up on one row and not the rest.
        .contentShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .overlay(alignment: .bottom) {
            #if os(tvOS)
            if Self.captionsInside(style) { wideCaption } else { progressOverlay }
            #else
            progressOverlay
            #endif
        }
        .overlay(alignment: .topLeading) {
            // Music cards are excluded: an album has no picture to describe (Sodalite#79).
            if style != .square {
                PosterBadgeOverlay(item: item, fontSize: badgeFontSize)
            }
        }
        .overlay(alignment: .topTrailing) {
            ArtworkStateBadges(
                isPlayed: item.userData?.played == true,
                posterWidth: tierPosterWidth,
                scale: scale
            )
        }
        .overlay(
            MediaFocusRing(
                cornerRadius: ArtworkCorner.radius,
                isFocused: isFocused
            )
        )
        .artworkLight(ArtworkSource(imageURL, fallbackURL, item: item, backdropURL: backdropURL), isFocused: isFocused)
    }

    /// A wide card on Apple TV carries its words on the picture (DESIGN.md), so its row is only as
    /// tall as the artwork. Everything else keeps them underneath.
    static func captionsInside(_ style: MediaCardStyle) -> Bool {
        #if os(tvOS)
        style == .landscape
        #else
        false
        #endif
    }

    #if os(tvOS)
    private var wideCaption: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(wideTitle)
                .font(AppType.wideCardTitle)
            HStack(spacing: 12) {
                Text(wideSubtitle)
                if resumeFraction != nil, let left = item.resumeRemainingTicks?.ticksToDurationDisplay {
                    Spacer(minLength: 0)
                    Text(left).monospacedDigit().layoutPriority(1)
                }
            }
            .font(AppType.cardSubtitle)
            .foregroundStyle(.white.opacity(0.85))
            if let resumeFraction {
                WideCardProgress(fraction: resumeFraction)
                    .padding(.top, 9)
            }
        }
        .foregroundStyle(.white)
        .lineLimit(1)
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .background {
            // The shade alone carries the words: a text shadow is a live blur on every wide card.
            RoundedRectangle(cornerRadius: ArtworkCorner.radius).fill(LinearGradient(
                stops: [.init(color: .black.opacity(0), location: 0.30), .init(color: .black.opacity(0.82), location: 1)],
                startPoint: .top, endPoint: .bottom
            ))
        }
    }

    /// The show leads on an episode, as in the reference; the episode itself is the second line.
    private var wideTitle: String {
        if item.type == .episode, let series = item.seriesName { return series }
        return displayTitle
    }

    private var wideSubtitle: String {
        if let serverLabel { return serverLabel }
        guard item.type == .episode, item.seriesName != nil else { return displaySubtitle ?? " " }
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        return EpisodeMetadataFormatter.label(season: item.parentIndexNumber, episode: item.indexNumber,
                                              title: policy.visibleTitle(of: item))
    }
    #endif

    private var itemInfo: some View {
        // Always render the subtitle slot (even empty) so cards keep equal height; otherwise subtitle-less items stagger title y-positions across the row.
        VStack(alignment: .leading, spacing: 2) {
            Text(displayTitle)
                .cardTitleStyle()
                .lineLimit(1)

            Text(displaySubtitle ?? " ")
                .cardSubtitleStyle()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var displayTitle: String {
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        guard style == .landscape, item.type == .episode else { return policy.displayName(of: item) }
        let label = EpisodeMetadataFormatter.label(season: nil, episode: item.indexNumber,
                                                   title: policy.visibleTitle(of: item))
        return label.isEmpty ? policy.displayName(of: item) : label
    }

    private var displaySubtitle: String? {
        if let serverLabel { return serverLabel }
        if item.type == .episode, let seriesName = item.seriesName {
            // Season only: the episode number is already on the title line above.
            return EpisodeMetadataFormatter.label(seriesName: seriesName,
                                                  season: item.parentIndexNumber,
                                                  episode: nil, title: nil)
        }
        if let year = item.productionYear {
            return String(year)
        }
        return nil
    }

    @ViewBuilder
    private var progressOverlay: some View {
        if let resumeFraction {
            ResumeProgressBar(fraction: resumeFraction,
                              remaining: item.resumeRemainingTicks?.ticksToDurationDisplay,
                              posterWidth: tierPosterWidth,
                              scale: scale)
        }
    }

    /// nil means this card shows no progress at all, which is both the bar and what VoiceOver
    /// reads: one source, so the spoken description cannot describe something that is not drawn.
    private var resumeFraction: Double? {
        ResumeIndicator.cardFraction(
            style: style,
            posterProgressEnabled: dependencies.appearancePreferences.showPosterProgress,
            playedPercentage: item.userData?.playedPercentage,
            isPlayed: item.userData?.played == true,
            playbackPositionTicks: item.userData?.playbackPositionTicks
        )
    }

    /// Progress was purely visual before this, VoiceOver got nothing from the bar at all. Composed
    /// from a percent style and the same compact remaining string the label shows, so it carries no
    /// sentence of its own into 26 languages.
    private var accessibilityProgress: String {
        guard let resumeFraction else { return "" }
        let percent = resumeFraction.formatted(.percent.precision(.fractionLength(0)))
        guard let remaining = item.resumeRemainingTicks?.ticksToDurationDisplay else { return percent }
        return "\(percent), \(remaining)"
    }

    /// In the picture's place until it is there.
    static func symbol(for type: ItemType) -> String {
        switch type {
        case .movie: "film"
        case .series: "tv"
        case .episode: "play.rectangle"
        case .season: "tv"
        case .musicAlbum, .audio: "music.note"
        case .video: "play.rectangle"
        case .folder: "folder"
        default: "photo"
        }
    }
}

#if os(tvOS)
/// How far through a wide card's title the viewer is: white running into the artwork's own colour.
private struct WideCardProgress: View {
    let fraction: Double
    @Environment(\.artworkLight) private var light

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.30))
            .frame(height: 6)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(LinearGradient(colors: [.white, light.one.color], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geometry.size.width * min(max(fraction, 0), 1)))
                }
            }
    }
}
#endif
