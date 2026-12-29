#if os(tvOS)
import SwiftUI

/// A page of rows on Apple TV: Discover, Movies, Shows and a genre's page. The selected title's
/// backdrop is behind it, and the page does all of its own vertical moving, the way a title page
/// does: the system scrolled a little toward every card the focus passed, and the page bounced.
///
/// Every row says where it is with `titlePageSection(.titles(id))`; what stands above the first row
/// is `.hero`, and focus in it takes the page to its top.
struct RowsPage<Rows: View>: View {
    @ViewBuilder let rows: () -> Rows

    @State private var stage = ArtworkStage()
    @State private var anchors = TitlePageAnchors()
    @State private var position = ScrollPosition(edge: .top)
    @State private var focusedRow: TitlePageRest?
    @Environment(\.dependencies) private var dependencies
    @Environment(\.shellBarScroll) private var shellBarScroll
    @Environment(\.shellBarScrollToTop) private var scrollToTop
    @Environment(\.shellLeadingSlot) private var shellLeadingSlot

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 34) { rows() }
                .padding(.top, 24)
                // Room for the last row to come to rest where the others do.
                .padding(.bottom, 120)
                .artworkGlowLayer()
                // Only the page itself stands still, not the rows in it.
                .scrollDisabled(false)
        }
        .scrollDisabled(true)
        .scrollClipDisabled()
        .scrollPosition($position)
        .reportsShellBarScroll()
        .environment(\.titlePageAnchors, anchors)
        .environment(\.artworkStage, stage)
        .onScrollGeometryChange(for: CGSize.self) {
            CGSize(width: $0.containerSize.height, height: $0.contentSize.height)
        } action: { _, heights in
            anchors.pageHeight = heights.width
            anchors.contentHeight = heights.height
        }
        .onAppear {
            // Only the one value, not the page (see `TitlePage`).
            let focusedRow = $focusedRow
            anchors.onFocus = { row, isFocused in
                if isFocused {
                    focusedRow.wrappedValue = row
                } else if focusedRow.wrappedValue == row {
                    focusedRow.wrappedValue = nil
                }
            }
        }
        .onChange(of: focusedRow) { _, row in
            if let row { scroll(to: row) }
        }
        .onChange(of: scrollToTop) { scroll(to: .hero) }
        .background {
            HomeBackdrop(
                stage: stage, heroURL: nil, isDeep: true,
                backdropURL: { dependencies.jellyfinImageService.backdropURL(for: $0, maxWidth: 960) },
                onLight: { shellBarScroll?.report($0) }
            )
            .padding(.leading, -shellLeadingSlot)
        }
    }

    private func scroll(to rest: TitlePageRest) {
        guard let target = anchors.offset(for: rest) else { return }
        withAnimation(.easeOut(duration: 0.35)) {
            if rest == .hero { position.scrollTo(edge: .top) } else { position.scrollTo(y: target) }
        }
    }
}

/// A way into something, near the top of a page of rows: an icon, a title and one line about it.
struct PageEntryTile: View {
    let title: LocalizedStringKey
    let detail: Text?
    let systemImage: String
    let action: () -> Void

    var body: some View {
        FocusableCard(action: action, exposesButtonSemantics: true) { isFocused in
            HStack(spacing: 20) {
                Image(systemName: systemImage)
                    .font(.system(size: 34, weight: .medium))
                    .frame(width: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(AppType.button)
                    if let detail {
                        detail.cardSubtitleStyle().foregroundStyle(.white.opacity(0.7))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 26)
            .frame(width: 430, height: 108)
            .background {
                RoundedRectangle(cornerRadius: 24).fill(.white.opacity(isFocused ? 0.16 : 0))
            }
            .appGlass(in: RoundedRectangle(cornerRadius: 24), shade: 0.12)
            .overlay(MediaFocusRing(cornerRadius: 24, isFocused: isFocused))
            .accessibilityElement(children: .combine)
        }
    }
}
#endif
