#if os(tvOS)
import SwiftUI

/// The marks on a card, each drawn once by the same views the other pages use and kept as a picture.
@MainActor
enum CardPictures {
    struct Style: Hashable {
        let posterWidth: CGFloat
        let scale: CGFloat
        let theme: ResolvedAppearanceTheme

        static func == (lhs: Style, rhs: Style) -> Bool {
            lhs.posterWidth == rhs.posterWidth && lhs.scale == rhs.scale && lhs.theme == rhs.theme
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(posterWidth)
            hasher.combine(scale)
        }
    }

    private enum Subject: Hashable {
        case mark(String), pills([String], Double?), check
        case progress(RowCard.Progress, CGFloat), rank(Int, CGSize), tile(String, CGSize), ground(CGSize)
    }

    private struct Key: Hashable {
        let subject: Subject
        let style: Style
    }

    /// Room around a picture for the shadows in it.
    static let margin: CGFloat = 12
    private static var known: [Key: UIImage] = [:]

    static func mark(_ text: String, _ style: Style) -> UIImage? {
        picture(.mark(text), style) { DiscoveryMarkLabel(text: text) }
    }

    static func pills(_ pills: [String], rating: Double?, _ style: Style) -> UIImage? {
        guard !pills.isEmpty || rating != nil else { return nil }
        return picture(.pills(pills, rating), style) {
            PosterBadgePills(
                pills: pills,
                fontSize: PosterBadgeMetrics.fontSize(posterWidth: style.posterWidth, scale: style.scale),
                rating: rating)
        }
    }

    static func check(_ style: Style) -> UIImage? {
        picture(.check, style) {
            ArtworkStateBadges(isPlayed: true, posterWidth: style.posterWidth, scale: style.scale)
        }
    }

    static func progress(_ progress: RowCard.Progress, width: CGFloat, _ style: Style) -> UIImage? {
        picture(.progress(progress, width), style) {
            ResumeProgressBar(
                fraction: progress.fraction, remaining: progress.remaining,
                posterWidth: style.posterWidth, scale: style.scale
            )
            .frame(width: width)
        }
    }

    static func rank(_ rank: Int, poster: CGSize, _ style: Style) -> UIImage? {
        picture(.rank(rank, poster), style) { RankNumber(rank: rank, poster: poster) }
    }

    /// What a tile stands on until its artwork is there.
    static func ground(size: CGSize, _ style: Style) -> UIImage? {
        picture(.ground(size), style, margin: 0) { ArtworkTileSurface().frame(width: size.width, height: size.height) }
    }

    /// A tile's shade, name and faint edge, with the tile's own corners.
    static func tile(_ title: String, size: CGSize, _ style: Style) -> UIImage? {
        picture(.tile(title, size), style) {
            ZStack {
                LinearGradient(
                    colors: [.black.opacity(0.15), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                ArtworkTileLabel(title: title)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
            .overlay {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius).strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
        }
    }

    private static func picture(
        _ subject: Subject, _ style: Style, margin: CGFloat = margin, _ view: () -> some View
    ) -> UIImage? {
        let key = Key(subject: subject, style: style)
        if let picture = known[key] { return picture }
        let renderer = ImageRenderer(content: view()
            .padding(margin)
            .environment(\.appearanceTheme, style.theme)
            .environment(\.colorScheme, .dark)
            .tint(style.theme.palette.control.color))
        renderer.scale = 2
        let picture = renderer.uiImage
        if known.count > 200 { known.removeAll() }
        known[key] = picture
        return picture
    }
}

/// A card's artwork for the native rows: out of the app's own image cache, and otherwise loaded and
/// decoded off the main thread.
nonisolated enum CardArtwork {
    static func known(_ urls: [URL]) -> UIImage? {
        urls.lazy.compactMap { ImageCache.shared.image(for: $0) }.first
    }

    /// The first of `urls` that loads. Asks three times, like `AsyncCachedImage`.
    @concurrent
    static func load(_ urls: [URL], auth: ImageAuth) async -> UIImage? {
        for attempt in 0..<3 {
            for url in urls {
                await ImageCache.prefetch([url], auth: auth)
                // Another load may have it already under way; that one stores it a moment later.
                for _ in 0..<(attempt + 1) * 4 {
                    if let image = ImageCache.shared.image(for: url) { return image }
                    guard !Task.isCancelled else { return nil }
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
            try? await Task.sleep(for: .milliseconds(250 << attempt))
            if Task.isCancelled { return nil }
        }
        return nil
    }
}
#endif
