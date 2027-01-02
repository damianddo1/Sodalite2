import SwiftUI

/// A title that is not in the library: its artwork, its facts and what it is about.
struct DiscoveryTitleView: View {
    let entry: DiscoveryEntry
    /// What is asked for here, where the list it came from knew more of it than the entry can say.
    var request: RequestTitle?

    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSizeClass

    private var item: DiscoveryItem { entry.item }

    var body: some View {
        #if os(tvOS)
        DiscoveryTitlePage(entry: entry, title: request)
        #elseif os(iOS)
        if PhoneLayout.isOn { PhoneDiscoveryPage(entry: entry, title: request) } else { simplePage }
        #else
        simplePage
        #endif
    }

    @ViewBuilder
    private var simplePage: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let inset = LayoutMetrics.current(hSizeClass).rowInset
        ZStack(alignment: .bottomLeading) {
            DetailBackdrop(imageURL: artwork.backdrop(entry), posterFallbackURL: artwork.poster(entry))
                .ignoresSafeArea()
            LinearGradient(
                stops: [.init(color: .black.opacity(0), location: 0.25), .init(color: .black.opacity(0.85), location: 1)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            HStack(alignment: .bottom, spacing: 48) {
                poster(artwork.poster(entry))
                VStack(alignment: .leading, spacing: 18) {
                    Text(verbatim: item.title)
                        .font(Self.titleFont)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    if !facts.isEmpty {
                        Text(verbatim: facts.joined(separator: "  ·  "))
                            .cardTitleStyle()
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    if let overview = item.overview, !overview.isEmpty {
                        Text(verbatim: overview)
                            .font(Self.bodyFont)
                            .foregroundStyle(.white.opacity(0.88))
                            .lineSpacing(4)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: 1100, alignment: .leading)
                    }
                    backButton
                        .padding(.top, 14)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, inset)
            .padding(.vertical, 40)
        }
        .hidesToolbarBackground()
        .hidesShellTabBar()
    }

    private func poster(_ url: URL?) -> some View {
        AsyncCachedImage(url: url) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Rectangle().fill(Color.Theme.surface)
                Image(systemName: item.type == .movie ? "film" : "tv")
                    .font(.system(size: 60))
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(width: 340, height: 510)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .accessibilityHidden(true)
    }

    /// Also what gives the remote's Back something to leave from: a page with nothing to select
    /// would close the app instead.
    @ViewBuilder
    private var backButton: some View {
        #if os(tvOS)
        Button { dismiss() } label: { Label("common.back", systemImage: "chevron.left") }
            .buttonStyle(HomeHeroButtonStyle())
        #else
        Button("common.back") { dismiss() }
        #endif
    }

    /// The mark leads, since it is why this page and not the usual one opened.
    private var facts: [String] {
        var parts: [String] = []
        if let mark = DiscoveryMark.text(for: item) { parts.append(mark) }
        if let year = item.year { parts.append(String(year)) }
        if let rating = item.certification, !rating.isEmpty { parts.append(rating) }
        if let minutes = item.runtimeMinutes, minutes > 0 {
            parts.append((Int64(minutes) * 60 * 10_000_000).ticksToDurationDisplay)
        }
        if !item.genres.isEmpty { parts.append(item.genres.prefix(3).joined(separator: ", ")) }
        if let score = item.imdb?.score, score > 0 {
            parts.append("IMDb " + score.formatted(.number.precision(.fractionLength(1))))
        }
        return parts
    }

    private static var titleFont: Font {
        #if os(tvOS)
        AppType.display
        #else
        .largeTitle.bold()
        #endif
    }

    private static var bodyFont: Font {
        #if os(tvOS)
        AppType.body
        #else
        .body
        #endif
    }
}
