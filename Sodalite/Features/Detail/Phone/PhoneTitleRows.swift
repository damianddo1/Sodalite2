#if os(iOS)
import SwiftUI

/// The people of a title: tall photos in groups, as on Apple TV.
struct PhoneCastRow: View {
    let groups: [CreditGroup]
    let light: ArtworkLight
    let space: PhonePageSpace
    let onSelect: (CreditPerson) -> Void

    var body: some View {
        let size = space.metrics.poster
        PhoneStrip(title: Text("detail.cast"), space: space, pictures: groups.flatMap(\.people).map(\.photos.first)) {
            ForEach(groups) { group in
                if group.id != groups.first?.id {
                    PhoneGroupMark(name: group.kind.label(count: group.people.count), height: size.height)
                }
                ForEach(group.people) { person in
                    PhoneCreditCard(person: person, group: group, light: light, size: size) { onSelect(person) }
                }
            }
        }
        .phoneSection("cast")
    }
}

/// Between two groups: a faint line as tall as the photos, and the next group's name on its side.
private struct PhoneGroupMark: View {
    let name: String
    let height: CGFloat

    var body: some View {
        HStack(spacing: 7) {
            Rectangle().fill(.white.opacity(0.24)).frame(width: 1)
            Text(verbatim: name)
                .phoneText(.facts)
                .fontWeight(.semibold)
                .opacity(0.78)
                .fixedSize()
                .rotationEffect(.degrees(-90))
                .frame(width: 20)
        }
        .frame(height: height)
        .padding(.leading, 5)
        // Every card says which group it belongs to.
        .accessibilityHidden(true)
    }
}

private struct PhoneCreditCard: View {
    let person: CreditPerson
    let group: CreditGroup
    let light: ArtworkLight
    let size: CGSize
    let onSelect: () -> Void

    var body: some View {
        let caption = person.caption(in: group.kind)
        let shape = RoundedRectangle(cornerRadius: PhoneMetrics.posterCorner)
        Button(action: onSelect) {
            VStack(spacing: 0) {
                AsyncCachedImage(url: person.photos.first, fallbackURL: person.photos.dropFirst().first) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    PersonTile(light: light, iconSize: size.width * 0.36)
                }
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
                Text(verbatim: person.name).phoneText(.cardTitle).padding(.top, 8)
                Text(verbatim: caption ?? " ")
                    .phoneText(.cardDetail).foregroundStyle(.white.opacity(0.7)).padding(.top, 2)
            }
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .frame(width: size.width)
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text(verbatim: label(caption)))
        .accessibilityAction(.default, onSelect)
    }

    /// The group is named too, unless the caption says the same.
    private func label(_ caption: String?) -> String {
        let kind = group.kind.label(count: 1)
        return [person.name, caption, kind == caption ? nil : kind].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Titles from the discovery service, those in the library and those that are not in one row. On a
/// person's page each carries what that person did in it.
struct PhoneShelfRow: View {
    var title = Text("detail.similar")
    let shelf: DiscoveryShelf
    var roles: [String: String]?
    let space: PhonePageSpace
    let onSelect: (DiscoveryEntry) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        PhoneStrip(title: title, space: space, pictures: shelf.entries.map { card($0, maker, artwork, policy).pictures.first }) {
            ForEach(shelf.entries) { entry in
                PhoneCard(card: card(entry, maker, artwork, policy), metrics: space.metrics, open: { onSelect(entry) }) { card in
                    if let request = card.request {
                        return RequestMenu.menu(for: request, dependencies) { onSelect(entry) }
                    }
                    return card.item.map { RowCardMenu.menu(for: $0, dependencies, ways: .init(open: { _ in onSelect(entry) })) }
                }
            }
        }
        .phoneSection(shelf.id)
        .enrichesPosterBadges(shelf.entries.filter(\.item.isInLibrary).map(\.card))
        .task(id: dependencies.discoveryStore.libraryRevision) { await dependencies.discoveryStore.fillIn(shelf) }
    }

    private func card(
        _ entry: DiscoveryEntry, _ maker: RowCardMaker, _ artwork: DiscoveryArtwork, _ policy: SpoilerPolicy
    ) -> RowCard {
        var card = maker.entry(entry, artwork: artwork, policy: policy)
        if let roles { card.subtitle = roles[entry.id] ?? "" }
        return card
    }
}

/// Titles straight from the library, where the discovery service has no answer.
struct PhoneLibraryRow: View {
    let id: String
    let title: Text
    let items: [JellyfinItem]
    var isWide = false
    let space: PhonePageSpace
    let onSelect: (JellyfinItem) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    var body: some View {
        let images = dependencies.jellyfinImageService
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        let picture = { (item: JellyfinItem) in isWide ? images.episodeThumbnailURL(for: item) : images.posterURL(for: item) }
        PhoneStrip(
            title: title, space: space, pictures: items.map(picture), card: isWide ? space.metrics.wide.width : nil
        ) {
            ForEach(items) { item in
                let picture = picture(item)
                PhoneCard(
                    card: card(maker.poster(item, id: item.id, picture: picture, policy: policy, style: isWide ? .landscape : .poster)),
                    metrics: space.metrics, open: { onSelect(item) }
                ) { card in
                    card.item.map { RowCardMenu.menu(for: $0, dependencies, ways: .init(open: onSelect)) }
                }
            }
        }
        .phoneSection(id)
        .enrichesPosterBadges(items)
    }

    private func card(_ card: RowCard) -> RowCard {
        var card = card
        card.hasMenu = true
        return card
    }
}

/// Titles Seerr names, where the discovery service has no answer.
struct PhoneSeerrRow: View {
    let id: String
    let title: Text
    let items: [SeerrMedia]
    let space: PhonePageSpace
    let onSelect: (SeerrMedia) -> Void

    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let pictures = items.map { RowCardMaker.media($0, id: $0.stableKey, asked: dependencies.requestStore).pictures.first }
        PhoneStrip(title: title, space: space, pictures: pictures) {
            ForEach(items, id: \.stableKey) { media in
                PhoneCard(
                    card: RowCardMaker.media(media, id: media.stableKey, asked: dependencies.requestStore),
                    metrics: space.metrics, open: { onSelect(media) }
                ) { card in
                    card.request.map { RequestMenu.menu(for: $0, dependencies) { onSelect(media) } }
                }
            }
        }
        .phoneSection(id)
    }
}

/// Trailers and extras. A tap plays one.
struct PhoneExtrasRow: View {
    var id = "extras"
    var title: Text?
    var localTrailers: [JellyfinItem] = []
    var youTubeTrailers: [YouTubeTrailer] = []
    let extras: [JellyfinItem]
    /// In the place of an extra's own picture.
    let backdrop: URL?
    let space: PhonePageSpace
    let play: (JellyfinItem) -> Void
    let playYouTube: (YouTubeTrailer) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.openURL) private var openURL

    var body: some View {
        let hasTrailers = !localTrailers.isEmpty || !youTubeTrailers.isEmpty
        PhoneStrip(
            title: title ?? Text(TrailersAndExtrasRow.title(hasTrailers: hasTrailers, hasExtras: !extras.isEmpty)),
            space: space,
            pictures: localTrailers.map(picture) + youTubeTrailers.map(\.thumbnailURL) + extras.map(picture),
            card: space.metrics.wide.width
        ) {
            ForEach(localTrailers, id: \.originKey) { card($0) }
            ForEach(youTubeTrailers) { trailer in
                PhoneCard(
                    card: RowCard(
                        id: trailer.id, size: space.metrics.wide, title: trailer.title ?? String(localized: "detail.trailer"),
                        subtitle: "YouTube", pictures: [trailer.thumbnailURL, trailer.fallbackThumbnailURL], symbol: "play.rectangle"),
                    metrics: space.metrics, open: { playYouTube(trailer) }, menu: { _ in nil })
                    .contextMenu {
                        Button("detail.trailer.openInYouTube", systemImage: "arrow.up.forward.app") { openURL(trailer.watchURL) }
                    }
            }
            ForEach(extras, id: \.originKey) { card($0) }
        }
        .phoneSection(id)
    }

    private func picture(_ item: JellyfinItem) -> URL? { dependencies.jellyfinImageService.episodeThumbnailURL(for: item) ?? backdrop }

    private func card(_ item: JellyfinItem) -> some View {
        let length = item.runTimeTicks.flatMap { $0 > 0 ? $0.ticksToDurationDisplay : nil }
        return PhoneCard(
            card: RowCard(
                id: item.originKey, size: space.metrics.wide, title: item.name, subtitle: length ?? "",
                pictures: [dependencies.jellyfinImageService.episodeThumbnailURL(for: item), backdrop].compactMap { $0 },
                symbol: "play.rectangle"),
            metrics: space.metrics, open: { play(item) }, menu: { _ in nil })
    }
}
#endif
