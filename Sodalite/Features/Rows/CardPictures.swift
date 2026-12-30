#if os(tvOS)
import SwiftUI

/// The marks on a card, each drawn once by the same views the other pages use and kept as a picture.
@MainActor
enum CardPictures {
    struct Style: Hashable {
        let posterWidth: CGFloat
        let scale: CGFloat
        let theme: ResolvedAppearanceTheme

        func fitting(_ card: RowCard) -> Style {
            card.hasOwnSize ? Style(posterWidth: posterWidth, scale: 1, theme: theme) : self
        }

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
        case progress(RowCard.Progress, CGFloat), rank(Int, CGSize), tile(String, CGSize), ground(CGSize, Bool)
        case library(String, String?, CGSize), server(String)
        case status(SeerrMediaStatus), initials(String, CGFloat)
        case providerShade(CGSize), providerName(String, CGSize), wideShade(CGSize)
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
    static func ground(size: CGSize, isTinted: Bool = false, _ style: Style) -> UIImage? {
        picture(.ground(size, isTinted), style, margin: 0) {
            Group {
                if isTinted {
                    let tint = style.theme.palette.control.color
                    LinearGradient(
                        colors: [tint.opacity(0.5), tint.opacity(0.2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                } else {
                    ArtworkTileSurface()
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    static func status(_ status: SeerrMediaStatus, _ style: Style) -> UIImage? {
        picture(.status(status), style) { SeerrStatusBadge(status: status, compact: true).fixedSize() }
    }

    /// Where someone has no portrait.
    static func initials(_ initials: String, diameter: CGFloat, _ style: Style) -> UIImage? {
        picture(.initials(initials, diameter), style, margin: 0) {
            Text(verbatim: initials)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .frame(width: diameter, height: diameter)
                // What the old thin glass made of a dark page.
                .background(Circle().fill(.black.opacity(0.1)))
        }
    }

    /// The same for a library: its icon, and its name where nothing else will say it.
    static func library(symbol: String, name: String?, size: CGSize, _ style: Style) -> UIImage? {
        picture(.library(symbol, name, size), style, margin: 0) {
            ZStack {
                ArtworkTileSurface()
                Image(systemName: symbol)
                    .font(.system(size: size.height * 0.22))
                    .foregroundStyle(.tint)
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if let name { ArtworkTileLabel(title: name) }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    static func server(_ name: String, _ style: Style) -> UIImage? {
        picture(.server(name), style) { ArtworkTileServerBadge(name: name).fixedSize() }
    }

    /// Darker than a genre's, so that a logo reads on a bright picture.
    static func providerShade(size: CGSize, _ style: Style) -> UIImage? {
        picture(.providerShade(size), style) {
            LinearGradient(colors: [.black.opacity(0.55), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .edged(size)
        }
    }

    static func providerName(_ name: String, size: CGSize, _ style: Style) -> UIImage? {
        picture(.providerName(name, size), style) {
            Text(verbatim: name)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .frame(width: size.width, height: size.height)
        }
    }

    /// Under the words on a wide card.
    static func wideShade(size: CGSize, _ style: Style) -> UIImage? {
        picture(.wideShade(size), style) {
            LinearGradient(
                stops: [.init(color: .black.opacity(0), location: 0.30), .init(color: .black.opacity(0.82), location: 1)],
                startPoint: .top, endPoint: .bottom
            )
            .edged(size)
        }
    }

    /// A tile's shade, name and faint edge, with the tile's own corners.
    static func tile(_ title: String, size: CGSize, _ style: Style) -> UIImage? {
        picture(.tile(title, size), style) {
            ZStack {
                LinearGradient(
                    colors: [.black.opacity(0.15), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                ArtworkTileLabel(title: title)
            }
            .edged(size)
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

private extension View {
    /// A picture's corners and its faint edge.
    func edged(_ size: CGSize) -> some View {
        frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
            .overlay {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius).strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
    }
}

/// An episode's picture as `spoilerVeil` shows it, blurred once off the main thread and kept.
nonisolated enum VeiledArtwork {
    private final class Key: NSObject {
        let url: URL, width: CGFloat
        init(_ url: URL, _ width: CGFloat) { (self.url, self.width) = (url, width) }
        override var hash: Int { url.hashValue }
        override func isEqual(_ object: Any?) -> Bool {
            (object as? Key).map { $0.url == url && $0.width == width } ?? false
        }
    }

    nonisolated(unsafe) private static let known: NSCache<Key, UIImage> = {
        let cache = NSCache<Key, UIImage>()
        cache.countLimit = 100
        return cache
    }()
    private static let context = CIContext(options: [.cacheIntermediates: false])
    /// Nothing sharp is left, so a quarter of the points is plenty.
    private static let share: CGFloat = 0.25
    /// Core Image blurs a little less at the same number than SwiftUI does.
    private static let strength = SpoilerVeilStyle.image.blurRadius * 1.3

    static func known(_ urls: [URL], size: CGSize) -> UIImage? {
        urls.lazy.compactMap { known.object(forKey: Key($0, size.width)) }.first
    }

    @concurrent
    static func make(_ urls: [URL], size: CGSize, auth: ImageAuth) async -> UIImage? {
        guard let image = await CardArtwork.load(urls, auth: auth), let source = image.cgImage,
              let veiled = blurred(source, size: size) else { return nil }
        if let url = urls.first { known.setObject(veiled, forKey: Key(url, size.width)) }
        return veiled
    }

    static func blurred(_ source: CGImage, size: CGSize) -> UIImage? {
        let small = CGRect(x: 0, y: 0, width: (size.width * share).rounded(), height: (size.height * share).rounded())
        let scale = max(small.width / CGFloat(source.width), small.height / CGFloat(source.height))
        let filled = CIImage(cgImage: source).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let result = filled
            .transformed(by: CGAffineTransform(
                translationX: (small.width - filled.extent.width) / 2, y: (small.height - filled.extent.height) / 2))
            .applyingGaussianBlur(sigma: strength * share)
        return context.createCGImage(result, from: small).map { UIImage(cgImage: $0) }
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
