#if os(iOS)
import SwiftUI

/// A collection in the look of the title pages: what it is, then everything in it.
struct PhoneCollectionPage: View {
    let vm: DetailViewModel
    @Binding var filter: CollectionMembers.Filter
    let play: () -> Void
    let shuffle: () -> Void
    let open: (JellyfinItem) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState
    @State private var light = PhoneTitleLight()

    var body: some View {
        let images = dependencies.jellyfinImageService
        ZStack {
            PhoneTitleGround(
                state: light,
                pictures: [images.backdropURL(for: vm.item, maxWidth: 960), images.backdropURL(for: vm.item, maxWidth: ImageWidth.fullBleed)]
                    .compactMap { $0 },
                poster: images.posterURL(for: vm.item))
            PhoneTitlePage(state: light, hero: hero, rows: members)
        }
    }

    private func hero(_ space: PhonePageSpace) -> some View {
        let count = vm.collectionItems.count
        return PhoneTitleHero(
            space: space,
            poster: dependencies.jellyfinImageService.posterURL(for: vm.item),
            symbol: "square.stack",
            logo: PhoneTitleLogo.url(for: vm.item, dependencies),
            name: vm.item.name,
            facts: count > 0 ? [String(localized: "detail.collection.itemCount \(count)")] : [],
            story: vm.item.overview
        ) {
            PhoneButtonBar(
                main: PhoneMainButton(title: Text("detail.play"), symbol: "play.fill", action: play),
                icons: [
                    PhoneIcon(id: "shuffle", symbol: "shuffle", label: "action.shuffle", action: shuffle),
                    .favorite(vm.isFavorite) { Task { await vm.toggleFavorite() } },
                ],
                space: space, hasMore: false
            ) { EmptyView() }
        }
    }

    // MARK: - Members

    @ViewBuilder
    private func members(_ space: PhonePageSpace) -> some View {
        let all = vm.collectionItems
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("detail.collection.items").phoneText(.rowTitle).accessibilityAddTraits(.isHeader)
                if CollectionMembers.offersFilter(all) { filters }
                if CollectionMembers.usesGrid(all) {
                    ForEach(CollectionMembers.gridSections(all, filter: filter)) { grid($0, space) }
                } else {
                    list(CollectionMembers.visible(all, filter: filter))
                }
            }
            .padding(.top, 26)
            .padding(.leading, space.metrics.margin)
            .padding(.trailing, space.metrics.margin + space.rail)
            .phoneSection("members")
        }
    }

    private var filters: some View {
        HStack(spacing: 6) {
            ForEach(CollectionMembers.Filter.allCases) { choice in
                PhoneChip(title: Text(choice.title), isOn: choice == filter) { filter = choice }
            }
        }
    }

    private func grid(_ section: CollectionMembers.GridSection, _ space: PhonePageSpace) -> some View {
        let maker = RowCardMaker(dependencies: dependencies, userID: appState.activeUser?.id)
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        let isWide = section.style == .landscape
        let (metrics, columns) = space.metrics.filling(
            space.size.width - space.metrics.margin * 2 - space.rail, isWide: isWide)
        let width = isWide ? metrics.wide.width : metrics.poster.width
        return VStack(alignment: .leading, spacing: 10) {
            if let title = section.title { Text(title).phoneText(.control).opacity(0.76) }
            LazyVGrid(
                columns: Array(repeating: GridItem(.fixed(width), spacing: metrics.spacing, alignment: .top), count: columns),
                alignment: .leading, spacing: 16
            ) {
                ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                    PhoneCard(
                        card: maker.poster(
                            vm.shown(item), id: item.id, picture: dependencies.jellyfinImageService.posterURL(for: item), policy: policy,
                            style: section.style),
                        metrics: metrics, open: { open(item) }
                    ) { card in
                        card.item.map { RowCardMenu.menu(for: $0, dependencies, ways: ways) }
                    }
                    .modifier(PhoneGridAhead(index: index, columns: columns, items: section.items, images: dependencies.jellyfinImageService))
                }
            }
        }
    }

    /// Marks go through the page, which Play and Shuffle ask as well.
    private var ways: RowCardMenu.Ways {
        var ways = RowCardMenu.Ways(open: open)
        ways.setPlayed = { item, isPlayed in Task { await vm.setEpisodePlayed(item, isPlayed: isPlayed) } }
        ways.setFavorite = { item, isFavorite in Task { await vm.setEpisodeFavorite(item, isFavorite: isFavorite) } }
        return ways
    }

    private func list(_ items: [JellyfinItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                Button { open(item) } label: { row(item) }
                    .buttonStyle(PhonePressStyle())
                    .modifier(PhoneCardMenu(isOffered: true, corner: 13) {
                        let item = vm.shown(item)
                        return RowCardMenu.menu(
                            for: item.marked(PhoneMarks.shared.mark(of: item)), dependencies, ways: ways)
                    })
            }
        }
    }

    private func row(_ item: JellyfinItem) -> some View {
        HStack(alignment: .top, spacing: 14) {
            PhonePoster(
                url: dependencies.jellyfinImageService.posterURL(for: item), symbol: item.type == .series ? "tv" : "film",
                size: CGSize(width: 84, height: 126), corner: 10)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.name).phoneText(.wideTitle).lineLimit(2)
                HStack(spacing: 7) {
                    if vm.isPlayed(item) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.Theme.nexusOrange)
                            .accessibilityLabel(Text("accessibility.watched"))
                    }
                    Text(verbatim: TitleFacts.line(for: item, discovery: nil).joined(separator: " · ")).opacity(0.76).lineLimit(1)
                }
                .phoneText(.wideDetail)
                if let story = item.overview, !story.isEmpty {
                    Text(verbatim: story).phoneText(.facts).fontWeight(.regular).opacity(0.8).lineLimit(3)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }
}

/// A card of a grid that comes into view asks for the pictures of the rows under it.
private struct PhoneGridAhead: ViewModifier {
    let index: Int
    let columns: Int
    let items: [JellyfinItem]
    let images: JellyfinImageService
    @State private var row = UUID()
    @Environment(\.phonePicturesAhead) private var ahead

    func body(content: Content) -> some View {
        content
            .onAppear {
                // Once a line is enough.
                guard index % columns == 0 else { return }
                let next = items.dropFirst(index + columns).prefix(columns * 3).map { images.posterURL(for: $0) }
                ahead?.set(row) { $0 = .init(pictures: next, visible: next.count, top: .greatestFiniteMagnitude) }
            }
            .onDisappear { ahead?.remove(row) }
    }
}
#endif
