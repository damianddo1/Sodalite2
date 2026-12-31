#if os(iOS)
import SwiftUI

/// A row of cards with its title. Drawn again only when its own cards change.
struct PhoneCardRow: View, Equatable {
    let row: CardRow
    let metrics: PhoneMetrics
    /// What the bar and the clock take on the right, where cards fade out before they reach it.
    let rail: CGFloat
    /// Moves on when what the library knows about the cards has to be asked for again.
    let revision: AnyHashable
    let state: PhoneHomeLight
    let select: (CardRow, RowCard) -> Void
    let near: (CardRow) -> Void
    let menu: (RowCard, CardRow) -> GlassMenu?

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        MainActor.assumeIsolated {
            lhs.row == rhs.row && lhs.metrics == rhs.metrics && lhs.rail == rhs.rail && lhs.revision == rhs.revision
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: row.title)
                .phoneText(.rowTitle)
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.leading, metrics.margin)
                .padding(.trailing, metrics.margin + rail)
                .padding(.top, 22)
                .accessibilityAddTraits(.isHeader)
            strip
        }
        .task(id: AnyHashable([revision, AnyHashable(row.cards.map(\.id))])) { near(row) }
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: metrics.spacing) {
                ForEach(row.cards) { card in
                    PhoneCard(card: card, metrics: metrics, open: { select(row, card) }, menu: { menu($0, row) })
                }
            }
            .scrollTargetLayout()
            .padding(.top, PhoneMetrics.above)
            .padding(.bottom, PhoneMetrics.below)
        }
        .contentMargins(.horizontal, metrics.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x + $0.contentInsets.leading } action: { _, offset in
            state.slid(row.id, to: offset)
        }
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
            }
        }
        .padding(.trailing, rail)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PhoneHomePage.space)) } action: {
            state.place(row, at: $0)
        }
        .onChange(of: row) { _, row in state.show(row) }
    }
}
#endif
