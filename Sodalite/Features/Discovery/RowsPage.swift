#if os(tvOS)
import SwiftUI

/// Discover's rows on Apple TV, with the selected title's backdrop behind them (Movies, Shows and a
/// genre's page are a `CardRowsPage`). The system scrolls it, as it does Home: a page that moved itself fell behind a
/// held or quickly repeated Down, and the focus was lost in rows that were not on screen yet.
///
/// Each row wears `.drawnNearScreen()`. What stands above the first row is `.titlePageSection(.hero)`; focus in it takes the page to its top.
struct RowsPage<Rows: View>: View {
    @ViewBuilder let rows: () -> Rows

    @State private var stage = ArtworkStage()
    @State private var anchors = TitlePageAnchors()
    @State private var position = ScrollPosition(edge: .top)
    @Environment(\.dependencies) private var dependencies
    @Environment(\.shellBarScroll) private var shellBarScroll
    @Environment(\.shellLeadingSlot) private var shellLeadingSlot

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            // Not lazy: see `drawnNearScreen`.
            VStack(alignment: .leading, spacing: 40) { rows() }
                .padding(.top, 24)
                .padding(.bottom, 40)
                .artworkGlowLayer()
                .scrollsWithFocusOnly()
        }
        .scrollClipDisabled()
        .scrollPosition($position)
        .reportsShellBarScroll()
        .environment(\.titlePageAnchors, anchors)
        .environment(\.artworkStage, stage)
        .onAppear {
            // Only the one value, not the page (see `TitlePage`).
            let position = $position
            anchors.onFocus = { section, isFocused in
                guard isFocused, section == .hero else { return }
                withAnimation(.easeOut(duration: 0.25)) { position.wrappedValue.scrollTo(edge: .top) }
            }
        }
        .returnsToTopOnMenu($position)
        .background {
            HomeBackdrop(
                stage: stage, heroURL: nil, isDeep: true,
                backdropURL: { dependencies.jellyfinImageService.backdropURL(for: $0, maxWidth: 960) },
                onLight: { shellBarScroll?.report($0) }
            )
            .padding(.leading, -shellLeadingSlot)
        }
    }
}

extension View {
    /// Draws a row's cards only near the screen. The row itself is always there, for the focus: a held
    /// Down or Up stops for good where it finds no next row, and in a lazy stack that was after three
    /// or four. Drawn in full, the rows of one page took over 200 MB more and opened slower.
    ///
    /// On a page behind the one on screen only the drawn rows stay: every focus move costs time for each
    /// card there is, seen or not.
    func drawnNearScreen() -> some View { modifier(DrawnNearScreen()) }
}

private struct DrawnNearScreen: ViewModifier {
    /// A poster row's height, for one that has not been drawn. Only rows below the screen are ever guessed.
    nonisolated private static let usualHeight: CGFloat = 560

    @State private var isThere = false
    @State private var isDrawn = false
    @State private var height = usualHeight
    /// Between this row and the screen.
    @State private var rowsAway: Int?
    @ShellPageReady private var page
    /// It has stood here before.
    @State private var opened = false

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if isThere {
                content
                    .environment(\.drawsCards, isDrawn)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if isDrawn { height = $0 } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: isDrawn ? nil : height, alignment: .top)
        .onGeometryChange(for: Int.self) { proxy in
            let frame = proxy.frame(in: .scrollView(axis: .vertical))
            return Int(max(0, -frame.maxY, frame.minY - 1080) / Self.usualHeight)
        } action: { rowsAway in
            self.rowsAway = rowsAway
            if rowsAway == 0 { isThere = true }
            if isThere { draw() }
        }
        .task(id: page) {
            if page == .behind {
                try? await Task.sleep(for: ShellPageReadiness.letsGoAfter)
                if !Task.isCancelled, !isDrawn { isThere = false }
                return
            }
            guard page == .entered, !isThere else { return }
            // One after the other, the nearest first, so that opening and entering it stay smooth.
            try? await Task.sleep(for: .milliseconds((opened ? 0 : 300) + (rowsAway ?? 0) * 60))
            guard !Task.isCancelled else { return }
            isThere = true
            opened = true
            draw()
        }
    }

    private func draw() {
        guard let rowsAway else { return }
        if rowsAway < 2 { isDrawn = true } else if rowsAway > 4 { isDrawn = false }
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
