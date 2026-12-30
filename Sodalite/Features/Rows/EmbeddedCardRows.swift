#if os(tvOS)
import SwiftUI

/// The native rows inside someone else's scroll view, where that one has to stay: the system's search
/// moves its keyboard with the scroll view it finds on the page.
struct EmbeddedCardRows: View {
    let rows: [CardRow]
    /// Lit by the selected card. The rows themselves give off no light here.
    let stage: ArtworkStage?
    /// The screen's own margins, which the rows run through.
    let safeArea: EdgeInsets
    let select: (CardRow, RowCard) -> Void
    var near: (CardRow) -> Void = { _ in }
    var menu: (RowCard, CardRow) -> UIMenu? = { _, _ in nil }
    var play: (RowCard) -> (() -> Void)? = { _ in nil }
    var entered: (String?) -> Void = { _ in }

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appearanceTheme) private var theme
    @Environment(\.shellPaysLeadingInset) private var shellPaysLeading

    var body: some View {
        let scale = dependencies.appearancePreferences.cardScale
        let metrics = CardRowsMetrics.embedded(scale: scale, shellPaysLeading: shellPaysLeading)
        CardRowsHost(
            rows: rows, metrics: metrics,
            style: CardPictures.Style(posterWidth: LayoutMetrics.tv.posterSize.width, scale: scale, theme: theme),
            look: 0, header: EmptyView(), status: nil, stage: stage,
            safeArea: EdgeInsets(top: 0, leading: safeArea.leading, bottom: 0, trailing: safeArea.trailing),
            libraryRevision: dependencies.discoveryStore.libraryRevision,
            showsBadges: dependencies.appearancePreferences.showPosterBadges,
            select: select, near: near, menu: menu, play: play, entered: entered,
            manner: .init(isEmbedded: true, glows: false), takesFocus: false
        )
        .frame(height: CardRowsController.height(of: rows, metrics: metrics))
        .padding(.leading, -safeArea.leading)
        .padding(.trailing, -safeArea.trailing)
    }
}

extension CardRowsMetrics {
    static func embedded(scale: CGFloat, shellPaysLeading: Bool) -> CardRowsMetrics {
        var metrics = tv(scale: scale, shellPaysLeading: shellPaysLeading)
        metrics.topWithoutHeader = 0
        metrics.bottom = 0
        return metrics
    }
}
#endif
