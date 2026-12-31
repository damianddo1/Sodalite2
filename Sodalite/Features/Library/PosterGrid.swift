#if os(tvOS)
import SwiftUI

/// Sends the focus to a poster that may not be on screen yet, as a letter of the A to Z strip does.
struct GridFocusRequest: Equatable {
    let index: Int
    let number: Int
}

/// The cards of a full list, for any number of titles, drawn by UIKit inside the page's own scroll view.
///
/// The rows around the focus are always there as places that can take it, so a held button always finds
/// a next row. Cards are only on the rows on screen and one beyond, and they are used again, a few at a
/// time, so a step of the focus never has a whole row to draw.
struct PosterGrid: View {
    let count: Int
    let columns: Int
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat
    /// Of the picture.
    let cardSize: CGSize
    let look: CardPictures.Style
    let stage: ArtworkStage?
    var request: GridFocusRequest?
    /// Nil for a title that is still on its way.
    let card: (Int) -> RowCard?
    /// The positions now drawn.
    let onDrawn: (Range<Int>) -> Void
    var onFocus: (Int?) -> Void = { _ in }
    let onSelect: (Int) -> Void
    let menu: (Int, RowCard) -> GlassMenu?
    var play: (RowCard) -> (() -> Void)? = { _ in nil }

    @Environment(\.dependencies) private var dependencies
    @ShellPageReady private var page
    @FocusState private var hasFocus: Bool

    private var rows: Int { (count + columns - 1) / max(columns, 1) }
    private var cellHeight: CGFloat { Self.cellHeight(cardSize, hasCaption: hasCaption) }
    var hasCaption = true

    static func cellHeight(_ card: CGSize, hasCaption: Bool) -> CGFloat {
        card.height + (hasCaption ? CardCell.captionHeight(of: RowCard(id: "")) : 0)
    }

    var body: some View {
        Grid(grid: self, page: page, registry: dependencies.sessionRegistry)
            // UIKit only moves the focus within what already has it, so SwiftUI brings it to the grid.
            .focused($hasFocus)
            .onChange(of: request) { _, request in
                if request != nil { hasFocus = true }
            }
            .frame(height: max(0, CGFloat(rows) * (cellHeight + rowSpacing) - rowSpacing))
            .frame(maxWidth: .infinity)
    }

    private struct Grid: UIViewRepresentable {
        let grid: PosterGrid
        let page: ShellPageReadiness
        let registry: ServerSessionRegistry

        func makeUIView(context: Context) -> PosterGridView { PosterGridView() }

        func updateUIView(_ view: PosterGridView, context: Context) {
            let registry = registry
            view.auth = { ImageAuth.snapshot(registry) }
            view.show(grid, cellHeight: grid.cellHeight, page: page)
        }

        static func dismantleUIView(_ view: PosterGridView, coordinator: ()) { view.end() }
    }
}

/// See `PosterGrid`.
final class PosterGridView: UIView {
    var auth: () -> ImageAuth = { fatalError("set before the first card") }

    private var grid: PosterGrid?
    private var cellHeight: CGFloat = 0
    private var metrics: CardRowsMetrics?
    private var layoutKey: LayoutKey?

    private struct LayoutKey: Equatable {
        let count: Int, columns: Int, columnSpacing: CGFloat, rowSpacing: CGFloat, card: CGSize, cellHeight: CGFloat
        let look: CardPictures.Style
    }

    /// The places of the rows that exist, by position in the list, and those free to be used again.
    private var places: [Int: CardPlace] = [:]
    private var spares: [CardPlace] = []
    private var extent = GridWindow(top: 0, focused: nil, rows: 0)
    private var reported: Range<Int>?

    /// Worked out once for each title, and again when something about it changed.
    private var cards: [Int: RowCard] = [:]
    private var hasStaleCards = false
    /// Cards on the screen that may no longer be right.
    private var unchecked: Set<Int> = []

    private var rush = GridRush()
    private var selected: Int?
    /// The row the focus was in last, also while it is elsewhere.
    private var focusedRow: Int?
    private var topRow = 0
    private var isBehind = true
    private var lastMove = Date.distantPast
    private var resting: Task<Void, Never>?
    private var leaving: Task<Void, Never>?
    /// Leaving the strip also moves the focus geometrically, and that move lands after ours, so for
    /// half a second any other arrival is sent on to where it was asked for.
    private var wanted: Int?
    private var request: GridFocusRequest?

    private weak var scroll: FocusPage?
    /// Hands out cards between frames.
    private var link: CADisplayLink?
    private static let cardsPerFrame = 2
    private static let checksPerFrame = 4

    /// The empty end of the last row leads to its last title.
    private let shortRow = UIFocusGuide()
    private var shortRowPlace: [NSLayoutConstraint] = []
    private let glow = UIImageView()
    private var lighting: Task<Void, Never>?
    private var lit: UUID?
    private var fetching: Task<Void, Never>?
    /// Stands still on the screen while the grid runs past behind it.
    private var gliding: (back: UIView, cell: CardCell)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        glow.alpha = 0
        glow.contentMode = .scaleToFill
        addSubview(glow)
        addLayoutGuide(shortRow)
        let play = UITapGestureRecognizer(target: self, action: #selector(playPressed))
        play.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        addGestureRecognizer(play)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func end() {
        link?.invalidate()
        link = nil
        for task in [resting, leaving, lighting, fetching] { task?.cancel() }
        unlight()
    }

    // MARK: - Contents

    func show(_ grid: PosterGrid, cellHeight: CGFloat, page: ShellPageReadiness) {
        self.grid = grid
        self.cellHeight = cellHeight
        let key = LayoutKey(
            count: grid.count, columns: grid.columns, columnSpacing: grid.columnSpacing, rowSpacing: grid.rowSpacing,
            card: grid.cardSize, cellHeight: cellHeight, look: grid.look)
        if key != layoutKey {
            let isRestyled = layoutKey.map { $0.look != key.look || $0.card != key.card || $0.columns != key.columns } ?? true
            layoutKey = key
            metrics = CardRowsMetrics(
                poster: grid.cardSize, tile: grid.cardSize, leading: 0, trailing: 0, spacing: grid.columnSpacing, vertical: 0)
            if isRestyled { for index in places.keys { takeCell(from: index) } }
            setNeedsLayout()
        }
        refreshCards()
        settle(page)
        if request != grid.request {
            request = grid.request
            if let request { take(request) }
        }
        update()
    }

    /// What is shown now against what it should be: a title that has arrived, a mark that has changed.
    /// The page also asks for this when nothing changed, so the cards are gone through a few at a time.
    private func refreshCards() {
        hasStaleCards = false
        cards.removeAll(keepingCapacity: true)
        unchecked = Set(places.lazy.filter { $0.value.cell != nil }.map(\.key))
        if let gliding, let selected, let new = card(at: selected), gliding.cell.card != new { fill(gliding.cell, with: new) }
        wake()
    }

    /// True when there was something to go through.
    private func checkCards(near row: Int, columns: Int) -> Bool {
        guard !unchecked.isEmpty else { return false }
        for index in unchecked.sorted(by: { abs($0 / columns - row) < abs($1 / columns - row) }).prefix(Self.checksPerFrame) {
            unchecked.remove(index)
            guard let cell = places[index]?.cell else { continue }
            guard let new = card(at: index) else { takeCell(from: index); continue }
            if cell.card != new { fill(cell, with: new) }
        }
        return true
    }

    private func card(at index: Int) -> RowCard? {
        if let known = cards[index] { return known }
        guard let grid, index < grid.count else { return nil }
        // Badges, marks and requests change under a card that stands still.
        let made = withObservationTracking { grid.card(index) } onChange: { [weak self] in
            Task { @MainActor in self?.somethingChanged() }
        }
        cards[index] = made
        return made
    }

    /// Many cards at once say so. While the grid moves nothing on it changes.
    private func somethingChanged() {
        guard !hasStaleCards else { return }
        hasStaleCards = true
        rest()
    }

    private func settle(_ page: ShellPageReadiness) {
        leaving?.cancel()
        switch page {
        case .behind:
            leaving = Task { [weak self] in
                try? await Task.sleep(for: ShellPageReadiness.letsGoAfter)
                guard !Task.isCancelled, let self else { return }
                isBehind = true
                update()
            }
        case .passing: break
        case .entered: isBehind = false
        }
    }

    // MARK: - Layout

    private var pitch: CGFloat { cellHeight + (grid?.rowSpacing ?? 0) }
    private var rows: Int { grid.map { ($0.count + $0.columns - 1) / max($0.columns, 1) } ?? 0 }

    private func frame(of index: Int) -> CGRect {
        guard let grid else { return .zero }
        let columns = CGFloat(grid.columns)
        let width = (bounds.width - (columns - 1) * grid.columnSpacing) / columns
        let x = CGFloat(index % grid.columns) * (width + grid.columnSpacing) + (width - grid.cardSize.width) / 2
        return CGRect(x: x, y: CGFloat(index / grid.columns) * pitch, width: grid.cardSize.width, height: cellHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (index, place) in places { place.frame = frame(of: index) }
        placeShortRow()
        scrolled()
        update()
    }

    private func placeShortRow() {
        NSLayoutConstraint.deactivate(shortRowPlace)
        shortRowPlace = []
        guard let grid, grid.count > grid.columns, grid.count % grid.columns != 0 else { return }
        let last = frame(of: grid.count - 1)
        shortRowPlace = [
            shortRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: last.maxX + 1),
            shortRow.trailingAnchor.constraint(equalTo: trailingAnchor),
            shortRow.topAnchor.constraint(equalTo: topAnchor, constant: last.minY),
            shortRow.heightAnchor.constraint(equalToConstant: last.height)
        ]
        NSLayoutConstraint.activate(shortRowPlace)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            link?.invalidate()
            link = nil
            return
        }
        var above = superview
        while let view = above, !(view is FocusPage) { above = view.superview }
        scroll = above as? FocusPage
        scroll?.gridScrolled = { [weak self] in self?.scrolled() }
        scrolled()
        update()
    }

    /// The part of the grid on the screen.
    private var screen: CGRect { scroll.map { $0.convert($0.bounds, to: self) } ?? bounds }

    private func scrolled() {
        guard pitch > 0 else { return }
        let screen = screen
        placeGliding(on: screen)
        let top = Int(max(0, screen.minY) / pitch)
        guard top != topRow else { return }
        topRow = top
        update()
    }

    // MARK: - Which places and cards there are

    private func update() {
        guard let grid, bounds.width > 0, pitch > 0 else { return }
        let near = wanted.map { $0 / grid.columns } ?? focusedRow
        extent = GridWindow(
            top: topRow, focused: near, rows: rows, stride: rush.stride, isBehind: isBehind && selected == nil)
        let drawn = drawnPositions
        // What the next presses may reach is there at once, and the rest a few rows at a time.
        let reach = near.map { positions(of: max(0, $0 - 2 * rush.stride - 1)..<min(rows, $0 + 2 * rush.stride + 2)) } ?? drawn
        for index in drawn where places[index] == nil { add(index) }
        for index in reach where places[index] == nil && stops(at: index) { add(index) }
        for (index, place) in places { place.takesFocus = stops(at: index) }
        for (index, place) in places where place.cell != nil && !drawn.contains(index) { takeCell(from: index) }
        if drawn != reported {
            if reported == nil { fillScreen() }
            reported = drawn
            // Asks for titles, which must not happen while the page is being worked out.
            DispatchQueue.main.async { grid.onDrawn(drawn) }
        }
        // Not from the last row itself: right of its last title is the strip.
        let last = grid.count - 1
        shortRow.isEnabled = !shortRowPlace.isEmpty && focusedRow == last / grid.columns - 1 && selected != nil
        shortRow.preferredFocusEnvironments = shortRow.isEnabled ? places[last].map { [$0] } ?? [] : []
        glide()
        wake()
    }

    private func stops(at index: Int) -> Bool {
        rush.stops(at: index / (grid?.columns ?? 1), from: focusedRow ?? 0, rows: rows)
    }

    /// True when every row that should exist does, and no other.
    private func tidyPlaces(_ limit: Int) -> Bool {
        let ready = positions(of: extent.ready), drawn = drawnPositions
        let old = places.keys.filter { !ready.contains($0) && !drawn.contains($0) && $0 != selected }
        for index in old.prefix(2 * limit) { drop(index) }
        let new = ready.filter { places[$0] == nil && stops(at: $0) }
        for index in new.prefix(limit) { add(index) }
        return old.count <= 2 * limit && new.count <= limit
    }

    private func positions(of rows: Range<Int>) -> Range<Int> {
        guard let grid else { return 0..<0 }
        return min(rows.lowerBound * grid.columns, grid.count)..<min(rows.upperBound * grid.columns, grid.count)
    }

    /// At rest the row after the next one is finished too, before the press that brings it in.
    private var drawnPositions: Range<Int> {
        let more = rush.isRushing ? 0 : 1
        return positions(of: max(0, extent.drawn.lowerBound - more)..<min(rows, extent.drawn.upperBound + more))
    }

    private func add(_ index: Int) {
        let place = spares.popLast() ?? CardPlace(grid: self)
        place.index = index
        place.takesFocus = stops(at: index)
        place.outline(size: grid?.cardSize ?? .zero)
        UIView.performWithoutAnimation { place.frame = frame(of: index) }
        if place.superview == nil { addSubview(place) }
        place.isHidden = false
        places[index] = place
    }

    private func drop(_ index: Int) {
        takeCell(from: index)
        guard let place = places.removeValue(forKey: index) else { return }
        place.isHidden = true
        spares.append(place)
    }

    /// The card only goes out of sight. Taking a whole screen of them out of the view tree, as a letter
    /// of the strip would, costs several frames.
    private func takeCell(from index: Int) { places[index]?.cell = nil }

    private func give(_ card: RowCard, to place: CardPlace) {
        UIView.performWithoutAnimation {
            let cell = place.card
            cell.prepareForReuse()
            cell.frame = CGRect(origin: .zero, size: CGSize(width: grid?.cardSize.width ?? 0, height: cellHeight))
            cell.isHeld = place.index == selected && gliding == nil
            fill(cell, with: card)
            place.cell = cell
        }
    }

    private func fill(_ cell: CardCell, with card: RowCard) {
        guard let metrics, let grid else { return }
        cell.show(card, metrics: metrics, style: grid.look)
        cell.loadPicture(auth: auth())
    }

    // MARK: - Handing out cards

    private func wake() {
        guard link == nil, !extent.drawn.isEmpty, window != nil, superview != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(handOut))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The nearest rows first, and only a few cards in one frame.
    @objc private func handOut() {
        guard let grid else { return }
        let near = focusedRow ?? topRow
        // Flown past, a row keeps its outlines.
        let missing = rush.isRushing ? [] : drawnPositions.filter { places[$0]?.cell == nil }
            .sorted { (abs($0 / grid.columns - near), $0) < (abs($1 / grid.columns - near), $1) }
        var given = 0
        for index in missing {
            guard let place = places[index], let card = card(at: index) else { continue }
            give(card, to: place)
            given += 1
            if given == Self.cardsPerFrame { return }
        }
        // One kind of work in a frame.
        guard given == 0, !checkCards(near: near, columns: grid.columns), tidyPlaces(2 * grid.columns) else { return }
        link?.invalidate()
        link = nil
    }

    /// The first screen all at once: the page is not to appear with holes in it.
    private func fillScreen() {
        for index in positions(of: topRow..<min(rows, topRow + GridWindow.onScreen)) {
            if let place = places[index], place.cell == nil, let card = card(at: index) { give(card, to: place) }
        }
    }

    // MARK: - Focus

    /// Only to receive the focus for the card it is wanted on.
    override var canBecomeFocused: Bool { wanted != nil }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        let index = wanted ?? selected
        return index.flatMap { places[$0] }.map { [$0] } ?? super.preferredFocusEnvironments
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if context.nextFocusedItem === self, let wanted {
            DispatchQueue.main.async { [self] in go(to: wanted) }
            return
        }
        // The grid stands still behind a card's menu, with the card still selected.
        guard !menuIsOpen else { return }
        let old = (context.previouslyFocusedItem as? CardPlace)?.index
        let new = (context.nextFocusedItem as? CardPlace).flatMap { $0.isDescendant(of: self) ? $0.index : nil }
        moved(from: old, to: new)
    }

    private func moved(from: Int?, to: Int?) {
        guard let grid else { return }
        if let wanted, let to, to != wanted {
            DispatchQueue.main.async { [self] in go(to: wanted) }
            return
        }
        lastMove = .now
        lighting?.cancel()
        unlight()
        selected = to
        if let from { places[from]?.cell?.hold(false) }
        grid.onFocus(to)
        guard let to else {
            rush.rest()
            update()
            return
        }
        focusedRow = to / grid.columns
        if let from { rush.moved(from: from / grid.columns, to: to / grid.columns, at: Date.timeIntervalSinceReferenceDate) }
        if let place = places[to] {
            bringSubviewToFront(place)
            if place.cell == nil, !rush.isRushing, let card = card(at: to) { give(card, to: place) }
        }
        update()
        if gliding == nil { places[to]?.cell?.hold(true) }
        follow(to)
        rest()
    }

    private func rest() {
        resting?.cancel()
        resting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(GridRush.pause))
            guard !Task.isCancelled, let self else { return }
            if selected != nil { rush.rest() }
            if hasStaleCards { refreshCards() }
            update()
            fetchAhead()
        }
    }

    private func take(_ request: GridFocusRequest) {
        guard let grid, request.index < grid.count else { return }
        wanted = request.index
        rush.rest()
        update()
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            if self?.wanted == request.index { self?.wanted = nil }
        }
    }

    private func go(to index: Int) {
        guard let place = places[index] else { return }
        UIFocusSystem.focusSystem(for: self)?.requestFocusUpdate(to: place)
    }

    fileprivate func pressed(_ place: CardPlace) {
        // A click drifts as it is pressed: one that comes right after a move meant the card before.
        guard Date.now.timeIntervalSince(lastMove) >= StableTapModifier.stableFocusWindow,
              card(at: place.index) != nil else { return }
        grid?.onSelect(place.index)
    }

    fileprivate func menu(for place: CardPlace) -> GlassMenu? {
        guard let card = card(at: place.index), card.hasMenu || card.request != nil else { return nil }
        return grid?.menu(place.index, card)
    }

    private var menuIsOpen = false

    fileprivate func menu(isOpen: Bool) {
        guard !isOpen else { return menuIsOpen = true }
        // Once the focus is back.
        DispatchQueue.main.async { [self] in
            menuIsOpen = false
            let place = UIFocusSystem.focusSystem(for: self)?.focusedItem as? CardPlace
            let index = place.flatMap { $0.isDescendant(of: self) ? $0.index : nil }
            if index != selected { moved(from: selected, to: index) }
        }
    }

    private var focusedCard: RowCard? { selected.flatMap(card) }

    /// Only where the card plays. The press is the app's otherwise, for the music in the background.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        focusedCard.flatMap { grid?.play($0) } != nil
    }

    @objc private func playPressed() { focusedCard.flatMap { grid?.play($0) }?() }

    // MARK: - Light and pictures

    /// The glow behind the card and the page's light, once the card has kept the focus for a moment.
    private func follow(_ index: Int) {
        guard let card = card(at: index), !card.pictures.isEmpty, let size = grid?.cardSize else { return }
        let id = UUID()
        lit = id
        grid?.stage?.select(id)
        lighting = Task { [weak self] in
            try? await Task.sleep(for: ArtworkLightTiming.rest)
            guard !Task.isCancelled else { return }
            var reading = ArtworkReadings.known(card.pictures, card: size, isRound: false)
            if reading == nil { reading = await ArtworkReadings.light(of: card.pictures, card: size, isRound: false) }
            guard let reading, !Task.isCancelled, let self, selected == index, let cell = places[index]?.cell else { return }
            cell.wear(reading.light)
            if let image = reading.glow { shine(image, behind: index, size: size) }
            grid?.stage?.light(
                id, reading: ArtworkReading(light: reading.light, glow: nil),
                source: ArtworkSource(card.pictures.first, item: card.item, backdropURL: card.backdrop),
                size: size, frame: .zero)
        }
    }

    private func shine(_ image: CGImage, behind index: Int, size: CGSize) {
        let place = frame(of: index)
        glow.layer.removeAllAnimations()
        glow.alpha = 0
        glow.image = UIImage(cgImage: image)
        glow.frame = CGRect(origin: place.origin, size: size).insetBy(dx: -ArtworkGlow.reach, dy: -ArtworkGlow.reach)
        UIView.animate(withDuration: ArtworkLightTiming.glow, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
            self.glow.alpha = 0.95
        }
    }

    private func unlight() {
        if let lit { grid?.stage?.deselect(lit) }
        lit = nil
        guard glow.alpha > 0 else { return }
        UIView.animate(
            withDuration: ArtworkLightTiming.glow, delay: 0,
            options: [.curveLinear, .allowUserInteraction, .beginFromCurrentState]
        ) { self.glow.alpha = 0 }
    }

    /// The next rows' pictures, loaded and decoded before they come in.
    private func fetchAhead() {
        guard let grid, !isBehind else { return }
        let next = positions(of: extent.drawn.upperBound..<min(rows, extent.drawn.upperBound + 3))
        let wanted = next.compactMap { card(at: $0)?.pictures.first }.filter { ImageCache.shared.image(for: $0) == nil }
        guard !wanted.isEmpty, grid.count > 0 else { return }
        fetching?.cancel()
        let auth = auth()
        fetching = Task { await ImageCache.prefetch(wanted, auth: auth) }
    }

    // MARK: - Running

    /// While the button is held no poster keeps the focus for long enough to be seen with it. The
    /// selected one then stands still on the screen, where the page will bring it to rest, and the grid
    /// runs past behind it. When the page has caught up, the poster in the grid takes over.
    private func glide() {
        guard wanted == nil, let selected, let grid,
              rush.isRunning || !GridWindow.isOnScreen(selected / grid.columns, top: topRow) else { return endGliding() }
        if gliding == nil {
            let back = UIView()
            back.isUserInteractionEnabled = false
            back.backgroundColor = .black
            back.layer.cornerRadius = ArtworkCorner.radius
            let cell = CardCell(frame: CGRect(origin: .zero, size: CGSize(width: grid.cardSize.width, height: cellHeight)))
            cell.isHeld = true
            cell.isUserInteractionEnabled = false
            cell.isAccessibilityElement = false
            addSubview(back)
            addSubview(cell)
            gliding = (back, cell)
            places[selected]?.cell?.hold(false)
        }
        guard let gliding else { return }
        if let card = card(at: selected) {
            if gliding.cell.card != card {
                fill(gliding.cell, with: card)
            }
        }
        bringSubviewToFront(gliding.back)
        bringSubviewToFront(gliding.cell)
        placeGliding(on: screen)
    }

    private func placeGliding(on screen: CGRect) {
        guard let gliding, let selected, let grid else { return }
        let x = frame(of: selected).minX
        let y = screen.minY + GridWindow.restingPlace(
            goesDown: rush.goesDown, pageHeight: screen.height, cellHeight: cellHeight)
        UIView.performWithoutAnimation {
            gliding.cell.frame.origin = CGPoint(x: x, y: y)
            gliding.back.frame = CGRect(origin: CGPoint(x: x, y: y), size: grid.cardSize).insetBy(dx: -6, dy: -6)
        }
    }

    private func endGliding() {
        guard let old = gliding else { return }
        gliding = nil
        if let selected {
            if let place = places[selected], place.cell == nil, let card = card(at: selected) { give(card, to: place) }
            UIView.performWithoutAnimation { places[selected]?.cell?.hold(true) }
        }
        UIView.animate(withDuration: 0.12, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            old.back.alpha = 0
            old.cell.alpha = 0
        } completion: { _ in
            old.back.removeFromSuperview()
            old.cell.removeFromSuperview()
        }
    }
}

/// One place in the grid. It takes the focus also while its card is still on the way.
private final class CardPlace: UIView, HoldMenuSource {
    private weak var grid: PosterGridView?
    private let ground = UIView()
    var index = 0
    var takesFocus = true
    /// The place's own card, which stays here also while there is nothing to show on it.
    private(set) lazy var card = {
        let card = CardCell(frame: .zero)
        card.isUserInteractionEnabled = false
        addSubview(card)
        return card
    }()
    /// The same card while it shows this place's title.
    var cell: CardCell? {
        didSet {
            ground.isHidden = cell != nil
            oldValue?.isHidden = cell == nil
            cell?.isHidden = false
        }
    }

    init(grid: PosterGridView) {
        self.grid = grid
        super.init(frame: .zero)
        clipsToBounds = false
        ground.backgroundColor = UIColor(Color.Theme.surface)
        ground.layer.cornerRadius = ArtworkCorner.radius
        ground.layer.cornerCurve = .continuous
        ground.isUserInteractionEnabled = false
        addSubview(ground)
        let press = UITapGestureRecognizer(target: self, action: #selector(pressed))
        press.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        addGestureRecognizer(press)
        accessibilityCustomActions = [HoldMenus.action { [weak self] in self.flatMap { $0.holdMenu(for: $0) } }]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func outline(size: CGSize) {
        guard ground.frame.size != size else { return }
        ground.frame = CGRect(origin: .zero, size: size)
    }

    override var canBecomeFocused: Bool { takesFocus && !isHidden }

    override var isAccessibilityElement: Bool { get { true } set {} }
    override var accessibilityLabel: String? { get { cell?.accessibilityLabel } set {} }
    override var accessibilityValue: String? { get { cell?.accessibilityValue } set {} }
    override var accessibilityTraits: UIAccessibilityTraits { get { .button } set {} }

    @objc private func pressed() { grid?.pressed(self) }

    func holdMenu(for focused: UIView) -> HoldMenuOffer? {
        guard let grid, let cell, let menu = grid.menu(for: self) else { return nil }
        return HoldMenuOffer(menu: menu, frame: cell.superview?.convert(cell.pictureFrame, to: nil)) { [weak grid] in grid?.menu(isOpen: $0) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { HoldMenus.shared.attach() }
    }
}
#endif
