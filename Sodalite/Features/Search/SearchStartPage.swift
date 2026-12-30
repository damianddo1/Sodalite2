#if os(tvOS)
import SwiftUI

/// What Search shows before anything is typed: a few recent searches, and Discover's moods.
struct SearchStartPage: View {
    let recent: RecentSearches?
    let moods: DiscoveryShelf?
    let leadingInset: CGFloat
    let margins: EdgeInsets
    let onPick: (String) -> Void
    let onOpenList: (DiscoveryListRef) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.artworkStage) private var stage

    var body: some View {
        VStack(alignment: .leading, spacing: 34) {
            if let recent, !recent.terms.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    Text("search.recent").rowTitleStyle()
                    // As many as fit in one line, newest first.
                    ViewThatFits(in: .horizontal) {
                        ForEach(Array((1...recent.terms.count).reversed()), id: \.self) { count in
                            bar(recent, showing: count)
                        }
                    }
                }
                .padding(.leading, leadingInset)
                .padding(.trailing, 50)
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()
            }
            if let moods, let row = moods.row {
                let cards = RowCardMaker(dependencies: dependencies, userID: nil)
                EmbeddedCardRows(
                    rows: [cards.row(moods, row, showAllID: "showAll")], stage: stage, safeArea: margins,
                    select: { _, card in
                        guard let tile = row.tiles.first(where: { $0.id == card.id }), let list = tile.rowId else { return }
                        onOpenList(DiscoveryListRef(id: list, title: tile.title))
                    })
            }
        }
        .padding(.vertical, 20)
    }

    private func bar(_ recent: RecentSearches, showing count: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(recent.terms.prefix(count), id: \.self) { term in
                Button { onPick(term) } label: {
                    Text(verbatim: term)
                        .truncationMode(.tail)
                        .frame(maxWidth: 420)
                }
                .buttonStyle(GlassBarButtonStyle())
            }
            Capsule().fill(.white.opacity(0.14)).frame(width: 1, height: 26).padding(.horizontal, 6)
            Button { recent.clear() } label: { Text("library.bar.clear") }
                .buttonStyle(GlassBarButtonStyle())
        }
        .padding(6)
        .appGlass(in: Capsule(), shade: 0.12)
    }
}
#endif
