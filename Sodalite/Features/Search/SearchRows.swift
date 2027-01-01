#if !os(macOS)
import SwiftUI

/// What was found, as rows of cards. The group's own name is the row's.
@MainActor
struct SearchRows {
    let results: SearchResults
    let cards: RowCardMaker

    static func id(_ group: SearchGroup) -> String { "search-\(group.rawValue)" }

    static func group(_ id: String) -> SearchGroup? { SearchGroup.allCases.first { Self.id($0) == id } }

    /// The library's own titles stay on top.
    var rows: [CardRow] {
        [
            CardRow(id: Self.id(.library), title: String(localized: "search.section.library"), cards: library),
            CardRow(id: Self.id(.people), title: String(localized: "search.section.people"), cards: people),
            CardRow(id: Self.id(.about), title: String(localized: "search.section.about"), cards: about),
            CardRow(
                id: Self.id(.outside), title: String(localized: "discovery.mark.notInLibrary"), cards: outside,
                heading: .quiet),
        ].filter { !$0.cards.isEmpty }
    }

    private var policy: SpoilerPolicy { cards.dependencies.spoilerPolicy(userID: cards.userID) }
    private var images: JellyfinImageService { cards.dependencies.jellyfinImageService }

    private var library: [RowCard] {
        let policy = policy
        return results.library.map { item in
            let picture = images.imageURL(
                itemID: item.id, serverID: item.serverID, imageType: .primary, tag: item.imageTags?.primary,
                maxWidth: ImageWidth.card)
            var card = cards.poster(item, id: item.originKey, picture: picture, policy: policy)
            card.hasMenu = true
            return card
        }
    }

    private static var portraitWidth: Int {
        #if os(tvOS)
        LayoutMetrics.tv.castImageWidth
        #else
        ImageWidth.card
        #endif
    }

    private var people: [RowCard] {
        results.people.map { person in
            RowCard(
                id: person.id, kind: .person(initials: person.name.profileInitials), title: person.name,
                subtitle: person.role ?? "", pictures: [person.portrait(images, width: Self.portraitWidth)].compactMap { $0 })
        }
    }

    private var about: [RowCard] {
        let artwork = DiscoveryArtwork(images: images), policy = policy
        return results.about.map { cards.entry($0, artwork: artwork, policy: policy) }
    }

    private var outside: [RowCard] {
        let artwork = DiscoveryArtwork(images: images), policy = policy
        return results.outside.map { title in
            switch title {
            case .discovery(let entry): cards.entry(entry, artwork: artwork, policy: policy)
            case .catalog(let media): RowCardMaker.media(media, id: title.id, asked: cards.dependencies.requestStore)
            }
        }
    }
}
#endif
