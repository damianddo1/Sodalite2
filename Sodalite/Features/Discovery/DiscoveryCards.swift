import SwiftUI

/// What a title that is not in the library says about itself, in a word or a date.
enum DiscoveryMark {
    /// `asked` knows of a request made or taken back since the service last looked.
    @MainActor
    static func text(for item: DiscoveryItem, asked: RequestStore, now: Date = Date()) -> String? {
        guard !item.owned else { return nil }
        guard let title = RequestTitle(item) else { return text(for: item, now: now) }
        switch asked.status(of: title) {
        case .pending, .processing: return String(localized: "discovery.mark.requested")
        default: return text(for: item, isRequested: false, now: now)
        }
    }

    static func text(for item: DiscoveryItem, isRequested: Bool = true, now: Date = Date()) -> String? {
        guard !item.owned else { return nil }
        switch item.status {
        case .owned: return nil
        case .requested where isRequested: return String(localized: "discovery.mark.requested")
        case .upcoming, .requested:
            if let date = item.releaseDate.flatMap(day(from:)), date > now { return label(for: date, now: now) }
            return String(localized: "discovery.mark.notInLibrary")
        case .available: return String(localized: "discovery.mark.notInLibrary")
        }
    }

    /// Release days carry no time, so they are read and written in one fixed zone. In the viewer's
    /// own, a day could turn into the one before it.
    private static let utc = TimeZone(identifier: "UTC")!

    static func day(from text: String) -> Date? {
        try? Date(String(text.prefix(10)), strategy: Date.ISO8601FormatStyle(timeZone: utc).year().month().day())
    }

    /// "Mar 14", with the year once it is not this one.
    static func label(for date: Date, now: Date, locale: Locale = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        var style = Date.FormatStyle(locale: locale, timeZone: utc).month(.abbreviated).day()
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) { style = style.year() }
        return date.formatted(style)
    }
}

/// A discovery title as a poster: the app's own card, and on one that is not in the library a small mark.
struct DiscoveryCard: View {
    let entry: DiscoveryEntry
    let artwork: DiscoveryArtwork
    let isFocused: Bool
    /// Under the title in place of the year.
    var caption: String?

    @Environment(\.dependencies) private var dependencies

    var body: some View {
        MediaCard(
            item: entry.card,
            imageURL: artwork.poster(entry),
            isFocused: isFocused,
            serverLabel: caption,
            backdropURL: artwork.backdrop(entry, width: 960)
        )
        .overlay(alignment: .topTrailing) {
            if let mark = DiscoveryMark.text(for: entry.item, asked: dependencies.requestStore) {
                DiscoveryMarkLabel(text: mark).padding(10)
            }
        }
    }
}

/// The mark itself, over a poster's upper corner.
struct DiscoveryMarkLabel: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .cardSubtitleStyle()
            .foregroundStyle(.white.opacity(0.9))
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(.black.opacity(0.62)))
    }
}

/// A poster that opens its title: the details page for one in the library, the simple page otherwise.
struct DiscoveryCardButton: View {
    let entry: DiscoveryEntry
    let artwork: DiscoveryArtwork
    var caption: String?
    let onSelect: (DiscoveryEntry) -> Void

    var body: some View {
        let isInLibrary = entry.item.isInLibrary
        let request = RequestTitle(entry.item)
        let card = FocusableCard(opensMenuOnHold: isInLibrary || RequestMenu.isOffered(for: request)) {
            onSelect(entry)
        } content: { isFocused in
            DiscoveryCard(entry: entry, artwork: artwork, isFocused: isFocused, caption: caption)
        }
        if isInLibrary {
            card.mediaContextMenu(for: entry.card) { _ in onSelect(entry) }
        } else {
            card.requestContextMenu(for: request) { onSelect(entry) }
        }
    }
}

/// One row of a discovery page, in the look of Home's other rows.
struct DiscoveryRowView: View {
    let shelf: DiscoveryShelf
    let row: DiscoveryRow
    let onSelect: (DiscoveryEntry) -> Void
    let onOpenList: (DiscoveryListRef) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading
    private var metrics: LayoutMetrics { LayoutMetrics.current(hSizeClass) }
    private var leadingInset: CGFloat { metrics.rowLeading(shellPaysLeading: shellPaysLeading) }
    private var scale: CGFloat { dependencies.appearancePreferences.cardScale }

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: row.title)
                .rowTitleStyle()
                .padding(.leading, leadingInset)
                .padding(.trailing, metrics.rowInset)

            RowScrollView(leading: leadingInset, trailing: metrics.rowInset, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    switch row.style {
                    case .tiles:
                        ForEach(row.tiles) { tile in
                            ArtworkTile(
                                title: tile.title,
                                artworkURL: artwork.tile(tile, serverID: shelf.serverID),
                                size: metrics.tileSize(cardScale: scale)
                            ) {
                                if let rowID = tile.rowId {
                                    onOpenList(DiscoveryListRef(id: rowID, title: tile.title))
                                }
                            } fallback: {
                                ArtworkTileSurface()
                            }
                        }
                    case .ranked:
                        ForEach(Array(shelf.entries.enumerated()), id: \.element.id) { index, entry in
                            HStack(alignment: .top, spacing: -metrics.posterSize.width * scale * 0.06) {
                                RankNumber(rank: index + 1, poster: CGSize(
                                    width: metrics.posterSize.width * scale, height: metrics.posterSize.height * scale))
                                DiscoveryCardButton(entry: entry, artwork: artwork, onSelect: onSelect)
                            }
                        }
                        showAll
                    case .poster:
                        ForEach(shelf.entries) { entry in
                            DiscoveryCardButton(entry: entry, artwork: artwork, onSelect: onSelect)
                        }
                        showAll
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

    @ViewBuilder
    private var showAll: some View {
        if row.hasMore {
            FocusableCard(
                action: { onOpenList(DiscoveryListRef(id: row.id, title: row.title)) },
                exposesButtonSemantics: true
            ) { isFocused in
                ShowAllCard(style: .poster, isFocused: isFocused)
            }
        }
    }
}

/// The place in a Top 10, standing behind the poster's lower corner.
struct RankNumber: View {
    let rank: Int
    let poster: CGSize

    /// How much of a line Inter keeps under its digits.
    private static let descent: CGFloat = 0.24

    var body: some View {
        let size = poster.width * 1.02
        Text(verbatim: String(rank))
            .font(AppType.font(size: size, weight: 850))
            .tracking(-size * 0.07)
            .foregroundStyle(LinearGradient(
                colors: [.white.opacity(0.85), .white.opacity(0.14)], startPoint: .top, endPoint: .bottom))
            .fixedSize()
            .padding(.bottom, -size * Self.descent)
            .frame(height: poster.height, alignment: .bottom)
            .accessibilityHidden(true)
    }
}

/// A row's full list, for the page that shows all of it. A row of the Movies page, or of a genre's,
/// is asked for with that page's type and genre.
nonisolated struct DiscoveryListRef: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    var type: DiscoveryItem.Kind?
    var genre: String?
}
