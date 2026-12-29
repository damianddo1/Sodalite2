#if os(tvOS)
import SwiftUI

/// A person on Apple TV: a tall portrait with who they are beside it, then their titles.
struct PersonPage<Rows: View>: View {
    let facts: PersonFacts
    /// Everything there is to know has arrived. Without a biography the page then offers Back, so it
    /// opens on the portrait instead of scrolled to the first title.
    let isComplete: Bool
    @ViewBuilder let rows: () -> Rows

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool
    @State private var light = ArtworkLight.neutral
    @State private var showsBiography = false
    @State private var hasOpened = false

    private static var portrait: CGSize { CGSize(width: 380, height: 570) }

    var body: some View {
        TitlePage(
            backdropURL: nil, posterURL: facts.photos.first,
            rest: focus ? .hero : nil, peek: 360, onLight: { light = $0 }
        ) {
            header
        } rows: {
            rows()
        }
        // The page opens on the person, also when the titles got here first. Once: coming back from a
        // title belongs on that title.
        .task(id: isComplete) {
            guard isComplete, !hasOpened else { return }
            hasOpened = true
            focus = true
        }
        .fullScreenCoverCompat(isPresented: $showsBiography) {
            TextOverlay(text: facts.biography ?? "", isPresented: $showsBiography)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 72) {
            AsyncCachedImage(url: facts.photos.first, fallbackURL: facts.photos.dropFirst().first) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                PersonTile(light: light, iconSize: 150)
            }
            .frame(width: Self.portrait.width, height: Self.portrait.height)
            .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
            .overlay {
                RoundedRectangle(cornerRadius: ArtworkCorner.radius).strokeBorder(.white.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: facts.name)
                    .font(AppType.display)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if let job = facts.job, !job.isEmpty {
                    Text(verbatim: job).rowTitleStyle()
                }
                ForEach(facts.life, id: \.self) { line in
                    Text(verbatim: line)
                        .font(AppType.meta)
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if let biography = facts.biography, !biography.isEmpty {
                    TitleStory(text: biography, spoilerItem: nil, lines: 6) { showsBiography = true }
                        .focused($focus)
                        .padding(.top, 14)
                } else if isComplete {
                    Button { dismiss() } label: { Label("common.back", systemImage: "chevron.left") }
                        .buttonStyle(HomeHeroButtonStyle())
                        .focused($focus)
                        .padding(.top, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, LayoutMetrics.tv.rowInset)
        .padding(.bottom, 40)
        // As wide as the page, so Up finds the biography from any title below.
        .focusSectionCompat()
    }
}

/// A row of the person's titles made from Jellyfin, for when the discovery service has no answer.
/// It keeps its place on the page and in the row the way `TitleSimilarRow` does.
struct PersonLibraryRow: View {
    let id: String
    let title: LocalizedStringKey
    let items: [JellyfinItem]
    var style: MediaCardStyle = .poster
    let imageURL: (JellyfinItem) -> URL?
    var fallbackURL: (JellyfinItem) -> URL? = { _ in nil }
    let onSelect: (JellyfinItem) -> Void

    @FocusState private var focusedID: String?
    @State private var lastID: String?

    var body: some View {
        let metrics = LayoutMetrics.tv
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .rowTitleStyle()
                .padding(.horizontal, metrics.rowInset)
            RowScrollView(leading: metrics.rowInset, trailing: metrics.rowInset, vertical: metrics.rowVerticalPadding) {
                LazyHStack(spacing: metrics.itemSpacing) {
                    ForEach(items) { item in
                        FocusableCard(opensMenuOnHold: true) {
                            onSelect(item)
                        } content: { isFocused in
                            MediaCard(
                                item: item, imageURL: imageURL(item), fallbackURL: fallbackURL(item),
                                style: style, isFocused: isFocused
                            )
                        }
                        .mediaContextMenu(for: item) { onSelect($0) }
                        .focused($focusedID, equals: item.id)
                    }
                }
            }
            .focusSectionCompat()
            .defaultFocus($focusedID, lastID ?? items.first?.id, priority: .userInitiated)
            .onChange(of: focusedID) { _, id in if let id { lastID = id } }
            .enrichesPosterBadges(items)
        }
        .titlePageSection(.titles(id), isFocused: focusedID != nil)
    }
}
#endif
