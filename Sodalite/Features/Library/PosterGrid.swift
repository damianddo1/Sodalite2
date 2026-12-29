#if os(tvOS)
import SwiftUI

/// Sends the focus to a poster that may not be on screen yet, as a letter of the A to Z strip does.
struct GridFocusRequest: Equatable {
    let index: Int
    let number: Int
}

/// The library's grid on Apple TV, for any number of titles.
///
/// A `LazyVGrid` makes a row only once it scrolls in. A held Down found nothing below the last one, and
/// waited 0.3 s for every row; a held Up found nothing above and left for the top bar. Here the rows
/// around the focus are always there, as outlines that can take it, and the ones on screen are drawn.
/// Everything further away is two empty stretches, so a big library costs no more than a small one.
struct PosterGrid<Card: View>: View {
    let count: Int
    let columns: Int
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat
    let cellHeight: CGFloat
    /// The card's own size, for its outline.
    let cardWidth: CGFloat
    /// Of the card, the part above its words.
    let pictureHeight: CGFloat
    var request: GridFocusRequest?
    let item: (Int) -> JellyfinItem?
    /// The positions now drawn.
    let onDrawn: (Range<Int>) -> Void
    let onFocus: (Int?) -> Void
    let onSelect: (JellyfinItem) -> Void
    /// The card, whether it has the focus, and whether it is only being flown past.
    @ViewBuilder let card: (_ item: JellyfinItem?, _ isFocused: Bool, _ isPassing: Bool) -> Card

    @FocusState private var focused: Int?
    @State private var focusedRow: Int?
    @State private var topRow = 0
    @State private var rush = GridRush()
    @State private var resting: Task<Void, Never>?
    /// Leaving the strip also moves the focus geometrically, and that move lands after ours, so for
    /// half a second any other arrival is sent on to where it was asked for.
    @State private var wanted: Int?
    @ShellPageReady private var page
    /// Trails `page`, so the switch itself has nothing to build.
    @State private var isBehind = true

    private var rows: Int { (count + columns - 1) / max(columns, 1) }
    private var pitch: CGFloat { cellHeight + rowSpacing }

    var body: some View {
        let nearRow = wanted.map { $0 / columns } ?? focusedRow
        let window = GridWindow(top: topRow, focused: nearRow, rows: rows, stride: rush.stride, isBehind: isBehind && focused == nil)
        let glides = isGliding
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: CGFloat(window.ready.lowerBound) * pitch)
            ForEach(window.ready, id: \.self) { row in
                let draws = window.drawn.contains(row)
                let stops = rush.stops(at: row, from: focusedRow ?? 0, rows: rows)
                let first = row * columns
                // Neither seen nor stopped at: only its height.
                if draws || stops {
                    PosterGridRow(
                        first: first,
                        items: draws ? (first..<min(first + columns, count)).map(item) : [],
                        length: min(columns, count - first),
                        draws: draws,
                        isPassing: rush.isRushing,
                        takesFocus: stops,
                        rowsFromFocus: abs(row - (focusedRow ?? row)),
                        focusedIndex: glides ? nil : focused.flatMap { $0 / columns == row ? $0 : nil },
                        columns: columns, columnSpacing: columnSpacing, cellHeight: cellHeight, cardWidth: cardWidth,
                        pictureHeight: pictureHeight,
                        focus: $focused, onSelect: onSelect, card: card
                    )
                    .equatable()
                    .frame(height: cellHeight, alignment: .top)
                    .padding(.bottom, rowSpacing)
                } else {
                    Color.clear.frame(height: pitch)
                }
            }
            Color.clear.frame(height: CGFloat(rows - window.ready.upperBound) * pitch)
        }
        // As a lazy grid: nothing below the last row.
        .padding(.bottom, -rowSpacing)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            if glides, let focused { selection(focused).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.12), value: glides)
        .onGeometryChange(for: Int.self) { [pitch] proxy in
            Int(max(0, -proxy.frame(in: .scrollView(axis: .vertical)).minY) / max(pitch, 1))
        } action: { topRow = $0 }
        .onChange(of: positions(of: window.drawn), initial: true) { _, now in onDrawn(now) }
        .task(id: page) {
            switch page {
            case .behind:
                try? await Task.sleep(for: ShellPageReadiness.letsGoAfter)
                if !Task.isCancelled { isBehind = true }
            case .passing: break
            case .entered: isBehind = false
            }
        }
        .onChange(of: focused) { from, to in moved(from: from, to: to) }
        .onChange(of: request) { _, request in
            guard let request, request.index < count else { return }
            wanted = request.index
            rush.rest()
            Task {
                focused = request.index
                try? await Task.sleep(for: .milliseconds(500))
                if wanted == request.index { wanted = nil }
            }
        }
    }

    /// While the button is held no poster keeps the focus for long enough to be seen with it. The
    /// selected one then stands still on the screen, where the page will bring it to rest, and the grid
    /// runs past behind it. When the page has caught up, the poster in the grid takes over.
    private var isGliding: Bool {
        guard wanted == nil, let focused else { return false }
        return rush.isRunning || !GridWindow.isOnScreen(focused / columns, top: topRow)
    }

    private func selection(_ index: Int) -> some View {
        HStack(alignment: .top, spacing: columnSpacing) {
            ForEach(0..<columns, id: \.self) { column in
                Group {
                    if column == index % columns {
                        card(index < count ? item(index) : nil, true, rush.isRushing)
                            .background(alignment: .top) {
                                RoundedRectangle(cornerRadius: ArtworkCorner.radius).fill(.black).padding(-6)
                            }
                            .focusResponse(.card, isFocused: true)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: cellHeight, alignment: .top)
        .visualEffect { [goesDown = rush.goesDown, cellHeight] content, proxy in
            let page = proxy.bounds(of: .scrollView(axis: .vertical)) ?? .zero
            return content.offset(y: page.minY + GridWindow.restingPlace(
                goesDown: goesDown, pageHeight: page.height, cellHeight: cellHeight))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func positions(of rows: Range<Int>) -> Range<Int> {
        min(rows.lowerBound * columns, count)..<min(rows.upperBound * columns, count)
    }

    private func moved(from: Int?, to: Int?) {
        if let wanted, let to, to != wanted {
            // Set inside the engine's own move, it is dropped; one turn later it sticks.
            Task { focused = wanted }
            return
        }
        onFocus(to)
        guard let to else {
            rush.rest()
            return
        }
        focusedRow = to / columns
        if let from { rush.moved(from: from / columns, to: to / columns, at: Date.timeIntervalSinceReferenceDate) }
        resting?.cancel()
        resting = Task {
            try? await Task.sleep(for: .seconds(GridRush.pause))
            if !Task.isCancelled { rush.rest() }
        }
    }
}

/// Equatable, so that a step of the focus only redraws the row it leaves and the one it reaches.
private struct PosterGridRow<Card: View>: View, Equatable {
    let first: Int
    let items: [JellyfinItem?]
    let length: Int
    let draws: Bool
    let isPassing: Bool
    let takesFocus: Bool
    /// Read once, when the grid comes to rest; no reason to draw the row again.
    let rowsFromFocus: Int
    let focusedIndex: Int?
    let columns: Int
    let columnSpacing: CGFloat
    let cellHeight: CGFloat
    let cardWidth: CGFloat
    let pictureHeight: CGFloat
    let focus: FocusState<Int?>.Binding
    let onSelect: (JellyfinItem) -> Void
    let card: (JellyfinItem?, Bool, Bool) -> Card

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.first == rhs.first && lhs.length == rhs.length && lhs.draws == rhs.draws
            && lhs.takesFocus == rhs.takesFocus && lhs.focusedIndex == rhs.focusedIndex
            && (!lhs.draws || lhs.isPassing == rhs.isPassing)
            && lhs.columns == rhs.columns && lhs.columnSpacing == rhs.columnSpacing
            && lhs.cellHeight == rhs.cellHeight && lhs.cardWidth == rhs.cardWidth && lhs.pictureHeight == rhs.pictureHeight && lhs.items == rhs.items
    }

    /// Its posters were up before the grid gathered speed: they stay.
    @State private var wasShown = false

    /// Flown past: plain shapes, no words. A card brings a button, a menu and two lines of text along,
    /// and at full speed there were 35 new ones at every step.
    private var flies: Bool { draws && (isPassing ? !wasShown : flew) }
    /// Since it was drawn. After a stop the rows get their cards one after the other: all at once, the
    /// stop itself stuttered.
    @State private var flew = false

    var body: some View {
        ZStack(alignment: .top) {
            if flies { shapes }
            if takesFocus || !flies {
                HStack(alignment: .top, spacing: columnSpacing) {
                    ForEach(0..<columns, id: \.self) { column in
                        if column < length { cell(column) } else { Color.clear.frame(maxWidth: .infinity) }
                    }
                }
            }
        }
        .onChange(of: draws && !isPassing, initial: true) { _, shows in
            if shows, !flew { wasShown = true }
            if draws, isPassing, !wasShown { flew = true }
        }
        .onChange(of: draws) { _, draws in
            if !draws { (wasShown, flew) = (false, false) }
        }
        .task(id: isPassing) {
            guard !isPassing, flew else { return }
            try? await Task.sleep(for: .milliseconds(GridRush.settling * rowsFromFocus))
            if !Task.isCancelled { (wasShown, flew) = (draws, false) }
        }
    }

    private var shapes: some View {
        HStack(alignment: .top, spacing: columnSpacing) {
            ForEach(0..<columns, id: \.self) { column in
                RoundedRectangle(cornerRadius: ArtworkCorner.radius)
                    .fill(column < length ? Color.Theme.surface : .clear)
                    .frame(width: cardWidth, height: pictureHeight)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func cell(_ column: Int) -> some View {
        let index = first + column
        let item = draws ? items[column] : nil
        return Button {
            if let item { onSelect(item) }
        } label: {
            if draws, !flies || focusedIndex == index {
                card(item, focusedIndex == index, flies)
            } else {
                Color.clear.frame(width: cardWidth, height: cellHeight)
            }
        }
        .buttonStyle(GridCardButtonStyle())
        .disabled(!takesFocus)
        .focused(focus, equals: index)
        .mediaContextMenu(forArriving: item, open: onSelect)
        .frame(maxWidth: .infinity)
    }
}
#endif
