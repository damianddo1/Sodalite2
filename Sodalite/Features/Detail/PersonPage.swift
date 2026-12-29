#if os(tvOS)
import SwiftUI

/// A person on Apple TV: a tall portrait with who they are beside it, then their titles.
struct PersonPage<Rows: View>: View {
    let facts: PersonFacts
    /// Nothing else on the page can be selected, and the remote's Back needs something to leave from.
    let needsBackButton: Bool
    @ViewBuilder let rows: () -> Rows

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool
    @State private var light = ArtworkLight.neutral
    @State private var showsBiography = false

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
                } else if needsBackButton {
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
#endif
