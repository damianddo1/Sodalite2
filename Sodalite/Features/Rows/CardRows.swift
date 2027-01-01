#if !os(macOS)
import SwiftUI

/// One row of cards as `CardRowsPage` draws it. Plain values, worked out before the row is on screen, so
/// nothing has to be looked up while it moves.
struct CardRow: Identifiable, Equatable {
    let id: String
    let title: String
    var cards: [RowCard]
    var heading = Heading.standard

    enum Heading {
        case standard
        /// What the library does not have, on Search.
        case quiet
        /// Catalog's, in the system's own font.
        case large
    }

    /// Whether `new` is this row with nothing but more cards at its end.
    func onlyGrows(into new: CardRow) -> Bool {
        id == new.id && new.cards.count >= cards.count && new.cards.prefix(cards.count).elementsEqual(cards)
    }
}

/// What changes in a row whose cards stay in their order: some leave, and new ones come after those that
/// stay, or before nothing but the last. Nil for anything else.
struct CardRowChange: Equatable {
    let removed: [Int]
    let added: [Int]

    init?(from old: [String], to new: [String]) {
        let was = Set(old), stays = Set(new).intersection(was)
        guard !stays.isEmpty, old.filter(stays.contains) == new.filter(was.contains) else { return nil }
        removed = old.indices.filter { !stays.contains(old[$0]) }
        added = new.indices.filter { !was.contains(new[$0]) }
        guard !removed.isEmpty || !added.isEmpty else { return nil }
        if let first = added.first, first < stays.count - 1 { return nil }
    }
}

/// Everything one card shows.
struct RowCard: Identifiable, Equatable {
    enum Kind: Equatable {
        case poster
        /// A landscape picture with its words on it, as in Continue Watching.
        case wide
        /// With its place in a Top 10 standing behind it.
        case ranked(Int)
        case tile
        /// Its picture usually carries the library's name already.
        case library(showsName: Bool)
        /// A network's logo on a dimmed picture.
        case provider(logo: URL?)
        /// A round portrait, or the initials where there is none, over a name and what they are known for.
        case person(initials: String)
        case showAll

        var isTile: Bool {
            switch self {
            case .tile, .library, .provider: true
            case .poster, .wide, .ranked, .person, .showAll: false
            }
        }

        var isPerson: Bool { if case .person = self { true } else { false } }

        /// Whether text stands under the picture.
        var hasCaption: Bool {
            switch self {
            case .poster, .ranked, .person: true
            case .wide, .tile, .library, .provider, .showAll: false
            }
        }
    }

    let id: String
    var kind = Kind.poster
    /// The picture's size where the row has one of its own.
    var size: CGSize?
    /// The row has a size setting of its own, so the one for all cards does not enlarge its marks either.
    var hasOwnSize = false
    var title = ""
    var subtitle = ""
    /// Best first, the way `ArtworkSource` lists them.
    var pictures: [URL] = []
    var backdrop: URL?
    /// "Requested", or the day it comes out.
    var mark: String?
    /// How far a request for it has come.
    var status: SeerrMediaStatus?
    /// A tile without a picture stands on the app's own colour.
    var isTinted = false
    /// When an announced episode airs, in the lower corner.
    var airs: String?
    /// The server a library tile comes from.
    var server: String?
    var pills: [String] = []
    var rating: Double?
    var isPlayed = false
    /// In the picture's place until it is there.
    var symbol = "film"
    /// The viewer hides what the picture gives away.
    var isVeiled = false
    var progress: Progress?
    /// The title for the page behind it and, with `hasMenu`, for the hold menu.
    var item: JellyfinItem?
    var hasMenu = false
    /// A title that is not in the library, which has a hold menu of its own.
    var request: RequestTitle?

    struct Progress: Hashable {
        let fraction: Double
        let remaining: String?
    }
}

#endif

#if os(tvOS)
/// The sizes a page of rows is laid out in.
struct CardRowsMetrics: Equatable {
    var poster: CGSize
    var tile: CGSize
    var leading: CGFloat
    var trailing: CGFloat
    var spacing: CGFloat
    /// Room above and below the cards for the lift.
    var vertical: CGFloat

    /// Above what stands at the top of the page, under it, and above the first row where nothing does.
    var top: CGFloat = 24
    var headerGap: CGFloat = 40
    var topWithoutHeader: CGFloat = 24
    var bottom: CGFloat = 40

    static let titleGap: CGFloat = 12
    static let captionGap: CGFloat = 8
    static let captionSpacing: CGFloat = 2
    static let rowGap: CGFloat = 40

    func size(of card: RowCard) -> CGSize { card.size ?? (card.kind.isTile ? tile : card.kind.isPerson ? Self.person : poster) }

    /// A portrait stands in the middle of its name's width.
    static let person = CGSize(width: LayoutMetrics.tv.castLabelWidth, height: LayoutMetrics.tv.castPortrait)
}

/// Which card a row is entered on: its first, or the one last selected in it. Leaving the page for the
/// top bar with Back, or for another page, forgets them all; a title opened from the page does not.
struct RowFocusMemory: Equatable {
    private(set) var cards: [String: String] = [:]
    /// The row the focus was in last, for coming back from a title.
    private(set) var row: String?

    mutating func selected(_ card: String, in row: String) {
        cards[row] = card
        self.row = row
    }

    func index(in row: CardRow) -> Int {
        cards[row.id].flatMap { id in row.cards.firstIndex { $0.id == id } } ?? 0
    }

    /// The page has new contents. In the place of a card or a row that left, the one after it is remembered,
    /// or the one before where it was the last.
    mutating func follow(from old: [CardRow], to new: [CardRow]) {
        func neighbor(of index: Int, in ids: [String], left: Set<String>) -> String? {
            ids[index...].first(where: left.contains) ?? ids[..<index].last(where: left.contains)
        }
        let rows = Dictionary(new.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for row in old {
            guard let card = cards[row.id], let now = rows[row.id] else { continue }
            let ids = row.cards.map(\.id), left = Set(now.cards.map(\.id))
            guard !left.contains(card), let index = ids.firstIndex(of: card) else { continue }
            cards[row.id] = neighbor(of: index, in: ids, left: left)
        }
        if let row, rows[row] == nil, let index = old.firstIndex(where: { $0.id == row }) {
            self.row = neighbor(of: index, in: old.map(\.id), left: Set(rows.keys))
        }
    }

    mutating func forget() { self = RowFocusMemory() }
}

/// How Back takes a page to its top.
enum RowsReturn: Equatable {
    case stay, scroll, jump

    /// About two screens. From farther away the page would fly past everything on it.
    static let near: CGFloat = 2 * 1080

    static func way(from offset: CGFloat) -> RowsReturn {
        offset <= 0.5 ? .stay : offset <= near ? .scroll : .jump
    }
}

/// Which rows have their cards and their pictures, by their distance from the one with the focus.
enum RowsReach {
    /// Drawn while the viewer rests, so that the next presses find them finished.
    static let ahead = 3
    static let behind = 2
    /// Farther than this a row lets go of its pictures. The gap to `ahead` keeps it from flickering.
    static let letsGo = 6

    static func isNear(_ row: Int, focused: Int) -> Bool { row >= focused - behind && row <= focused + ahead }
    static func isFar(_ row: Int, focused: Int) -> Bool { abs(row - focused) > letsGo }
}
#endif
