#if os(tvOS)
import SwiftUI

/// A page of rows on `UICollectionView`: what stands above the rows, then one collection view per row in
/// one scroll view. The focus engine does all the scrolling; this prepares what it is about to reach.
final class CardRowsController: UIViewController, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    struct Actions {
        var select: (CardRow, RowCard) -> Void = { _, _ in }
        /// A row is about to be looked at, so what the library knows about its titles is asked for.
        var near: (CardRow) -> Void = { _ in }
        var menu: (RowCard, CardRow) -> GlassMenu? = { _, _ in nil }
        var auth: () -> ImageAuth
        /// How far the page is scrolled, for the top bar.
        var scrolled: (CGFloat) -> Void = { _ in }
        var barHasFocus: () -> Bool = { false }
        /// The focus came into the rows, or left them.
        var isInRows: (Bool) -> Void = { _ in }
        /// What the remote's Play button does on a card, where it does anything.
        var play: (RowCard) -> (() -> Void)? = { _ in nil }
        /// The row the focus is in now, by its name.
        var entered: (String?) -> Void = { _ in }
        /// The focus is near the end of a row, which may have more to show.
        var nearEnd: (CardRow) -> Void = { _ in }
    }

    /// How a page differs from the usual one.
    struct Manner {
        /// Stands in a scroll view that belongs to someone else, as tall as all its rows.
        var isEmbedded = false
        /// Something stands above the rows that they must not slide over.
        var clips = false
    }

    private let stage: ArtworkStage?
    private let manner: Manner
    var actions: Actions

    private let scroll = FocusPage()
    private let page = UIView()
    private let glow = RowGlow()
    /// The light of the tiles above the rows, which SwiftUI draws.
    let headerStage = ArtworkStage()
    private let header = UIHostingController(rootView: AnyView(EmptyView()))
    private let status = UIHostingController(rootView: AnyView(EmptyView()))
    private var showsStatus = false

    private var rows: [CardRowView] = []
    private var metrics: CardRowsMetrics?
    private var style: CardPictures.Style?
    private(set) var memory = RowFocusMemory()

    private var focusedRow = 0
    private var lastMove = Date.distantPast
    /// New contents that arrived while the viewer was moving.
    private var waiting: [CardRow]?
    private var resting: Task<Void, Never>?
    private var lighting: Task<Void, Never>?
    private var leaving: Task<Void, Never>?
    private var isInFront = true
    private var isInRows = false
    private var enteredRow: String?
    private var enteredCard: String?
    /// A row came or went, and the one with the focus must stay where it is on the screen.
    private var keepsPlace = false
    /// Far enough from a row's end for the next cards to be there first.
    private static let nearEnd = 12
    private var returning = false
    /// The card the page's light belongs to.
    private var lit: UUID?
    var insets = UIEdgeInsets.zero {
        didSet { if insets != oldValue { viewIfLoaded?.setNeedsLayout() } }
    }

    init(stage: ArtworkStage?, actions: Actions, manner: Manner = Manner()) {
        self.stage = stage
        self.manner = manner
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        scroll.scrolled = { [weak self] in self?.pageScrolled() }
        scroll.clipsToBounds = manner.clips
        if manner.isEmbedded {
            view.addSubview(page)
        } else {
            view.addSubview(scroll)
            scroll.addSubview(page)
        }
        // Rows cut off at an edge would cut the light off with them.
        if manner.clips { view.insertSubview(glow, belowSubview: scroll) } else { page.addSubview(glow) }
        let play = UITapGestureRecognizer(target: self, action: #selector(playPressed))
        play.allowedPressTypes = [NSNumber(value: UIPress.PressType.playPause.rawValue)]
        play.delegate = self
        view.addGestureRecognizer(play)
        for child in [header, status] {
            addChild(child)
            child.view.backgroundColor = .clear
            child.safeAreaRegions = []
            page.addSubview(child.view)
            child.didMove(toParent: self)
        }
    }

    // MARK: - Contents

    /// What stands above the rows, and what stands in their place while there are none.
    func set(header: AnyView, status: AnyView?) {
        loadViewIfNeeded()
        self.header.rootView = Self.asTallAsItNeeds(header)
        self.status.rootView = Self.asTallAsItNeeds(status ?? AnyView(EmptyView()))
        showsStatus = status != nil
        self.status.view.isHidden = !showsStatus
        view.setNeedsLayout()
    }

    /// As in a scroll view. A view that fills its space, or an empty one, would take all it is offered.
    private static func asTallAsItNeeds(_ view: AnyView) -> AnyView {
        AnyView(VStack(spacing: 0) { view }.fixedSize(horizontal: false, vertical: true))
    }

    func set(rows new: [CardRow], metrics: CardRowsMetrics, style: CardPictures.Style) {
        loadViewIfNeeded()
        let restyled = self.metrics != metrics || self.style != style
        self.metrics = metrics
        self.style = style
        if !restyled, new == (waiting ?? rows.map(\.row)) { return }
        // While a row moves nothing on it changes; it has the new contents a moment later.
        // More cards at the end of one are what the viewer is moving towards.
        if !restyled, isMoving, new.map(\.id) == rows.map(\.row.id),
           !zip(rows, new).allSatisfy({ $0.row.onlyGrows(into: $1) }) {
            waiting = new
            return
        }
        // A menu has just closed over a row that is now to go. The focus is on its way back to it, and
        // is led on from there.
        if !restyled, let enteredRow, !new.contains(where: { $0.id == enteredRow }),
           UIFocusSystem.focusSystem(for: self)?.focusedItem == nil {
            waiting = new
            rest(after: 0.1)
            return
        }
        apply(new, restyled: restyled)
    }

    private func apply(_ new: [CardRow], restyled: Bool = false) {
        guard let metrics, let style else { return }
        waiting = nil
        memory.follow(from: rows.map(\.row), to: new)
        let known = Dictionary(rows.map { ($0.row.id, $0) }, uniquingKeysWith: { first, _ in first })
        let isSamePage = new.map(\.id) == rows.map(\.row.id), heights = rows.map(\.height)
        let views = new.map { row -> CardRowView in
            if let view = known[row.id] {
                view.update(row, metrics: metrics, style: style, restyled: restyled)
                return view
            }
            return CardRowView(row: row, metrics: metrics, style: style, page: self)
        }
        let gone = rows.filter { old in !views.contains { $0 === old } }
        for view in views where view.superview == nil { page.addSubview(view) }
        rows = views
        if !isSamePage, let row = rows.firstIndex(where: { $0.row.id == memory.row }) {
            focusedRow = row
            // The focus goes to the row beside it while there still is something to go from. Taken off
            // with its row, it would end up in the top bar.
            if let focus = UIFocusSystem.focusSystem(for: self), let focused = focus.focusedItem as? UIView,
               gone.contains(where: focused.isDescendant) {
                rows[row].prepare()
                focus.requestFocusUpdate(to: self)
                focus.updateFocusIfNeeded()
            }
        }
        for view in gone { view.removeFromSuperview() }
        keepsPlace = keepsPlace || (!isSamePage && isInRows && !manner.isEmbedded)
        if !isSamePage || restyled || rows.map(\.height) != heights { view.setNeedsLayout() }
        if !isSamePage { prepareFirstScreen() }
        rest(after: 0.1)
    }

    /// The rows on the first screen, at once: a page shows them the moment it appears.
    private func prepareFirstScreen() {
        for row in rows.prefix(2) where !row.isReady { ready(row) }
    }

    private func ready(_ row: CardRowView) {
        guard !row.isReady || !row.showsPictures else { return }
        row.prepare()
        row.showsPictures = true
        actions.near(row.row)
    }

    /// Asks again for what the library knows, after something in it changed.
    func libraryChanged() {
        for row in rows where row.showsPictures { actions.near(row.row) }
    }

    /// How tall an embedded page is.
    static func height(of rows: [CardRow], metrics: CardRowsMetrics) -> CGFloat {
        rows.map { CardRowView.height(of: $0, metrics: metrics) }.reduce(0, +)
            + CGFloat(max(0, rows.count - 1)) * CardRowsMetrics.rowGap + metrics.topWithoutHeader + metrics.bottom
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.frame = view.bounds
        let safe = insets
        let width = view.bounds.width, inner = width - safe.left - safe.right
        guard let metrics else { return }
        var y = metrics.top
        let fitting = CGSize(width: inner, height: UIView.layoutFittingExpandedSize.height)
        let headerHeight = header.sizeThatFits(in: fitting).height
        header.view.frame = CGRect(x: safe.left, y: y, width: inner, height: headerHeight)
        y = headerHeight > 0 ? y + headerHeight + metrics.headerGap : metrics.topWithoutHeader
        if showsStatus {
            let height = status.sizeThatFits(in: fitting).height
            status.view.frame = CGRect(x: safe.left, y: y, width: inner, height: height)
            y += height + CardRowsMetrics.rowGap
        }
        let held = keepsPlace ? rows.first { $0.row.id == memory.row && $0.frame.height > 0 } : nil
        let place = held?.frame.minY
        keepsPlace = false
        for row in rows {
            row.inset = safe.left
            row.frame = CGRect(x: 0, y: y, width: width, height: row.height)
            y += row.height + CardRowsMetrics.rowGap
        }
        let height = y - CardRowsMetrics.rowGap + metrics.bottom
        page.frame = CGRect(x: 0, y: manner.isEmbedded ? 0 : safe.top, width: width, height: height)
        scroll.contentSize = CGSize(width: width, height: page.frame.maxY)
        if let held, let place, held.frame.minY != place {
            scroll.contentOffset.y = max(top, scroll.contentOffset.y + held.frame.minY - place)
        }
    }

    // MARK: - Resting and moving

    private var isMoving: Bool { Date.now.timeIntervalSince(lastMove) < Self.restsAfter }
    private static let restsAfter: TimeInterval = 0.35
    /// Between two pieces of preparation, so that none of them can hold up a frame for long.
    private static let step: Duration = .milliseconds(50)

    /// Gets the rows around the viewer ready, a little at a time, once nothing has moved for a moment.
    private func rest(after seconds: TimeInterval = restsAfter) {
        resting?.cancel()
        resting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            if let waiting { apply(waiting) }
            guard isInFront else { return }
            for row in rows.indices where RowsReach.isFar(row, focused: focusedRow) { rows[row].showsPictures = false }
            let near = rows.indices.filter { RowsReach.isNear($0, focused: self.focusedRow) }
                .sorted { abs($0 - self.focusedRow) < abs($1 - self.focusedRow) }
            for index in near where rows.indices.contains(index) && !(rows[index].isReady && rows[index].showsPictures) {
                ready(rows[index])
                try? await Task.sleep(for: Self.step)
                guard !Task.isCancelled else { return }
            }
        }
    }

    /// Called by a row for its own cards, and here for the page: `nil` is anything that is not a card.
    private func moved(to place: (row: CardRowView, index: Int)?) {
        lastMove = .now
        lighting?.cancel()
        glow.leave()
        unlight()
        if (place != nil) != isInRows {
            isInRows = place != nil
            actions.isInRows(isInRows)
        }
        if place?.row.row.id != enteredRow {
            enteredRow = place?.row.row.id
            actions.entered(enteredRow)
        }
        enteredCard = place.map { $0.row.row.cards[$0.index].id }
        if let place, let row = rows.firstIndex(where: { $0 === place.row }) {
            let card = place.row.row.cards[place.index]
            memory.selected(card.id, in: place.row.row.id)
            focusedRow = row
            // Only where the viewer was quicker than the preparation, or comes back to rows that have let go
            // of their pictures. Those lie in memory, so a row more can have them at little cost.
            for next in [row, row + 1, row - 1, row + 2, row - 2] where rows.indices.contains(next) {
                if abs(next - row) < 2 { rows[next].prepare() }
                if rows[next].isReady, !rows[next].showsPictures { rows[next].showsPictures = true }
            }
            place.row.fetchAhead(of: place.index)
            if place.index >= place.row.row.cards.count - Self.nearEnd { actions.nearEnd(place.row.row) }
            follow(card, at: place.index, in: place.row)
        }
        rest()
    }

    // MARK: - Light

    /// The page's light, once the card has kept the focus for a moment, exactly as `ArtworkLightSource`.
    private func follow(_ card: RowCard, at index: Int, in row: CardRowView) {
        let id = UUID(), isRound = card.kind.isPerson
        // The page behind follows titles only. A portrait or a card without artwork leaves it alone.
        let lightsPage = !card.pictures.isEmpty && !isRound
        if lightsPage {
            lit = id
            stage?.select(id)
        }
        lighting = Task { [weak self, weak row] in
            try? await Task.sleep(for: ArtworkLightTiming.rest)
            guard !Task.isCancelled, let size = row?.cell(at: index)?.pictureFrame.size else { return }
            var reading = ArtworkReadings.known(card.pictures, card: size, isRound: isRound)
            if reading == nil { reading = await ArtworkReadings.light(of: card.pictures, card: size, isRound: isRound) }
            guard let reading, !Task.isCancelled, let self, let row, let cell = row.cell(at: index) else { return }
            cell.wear(reading.light)
            if let image = reading.glow { glow.light(image, card: size, at: index, in: row) }
            guard lightsPage else { return }
            // The page's own backdrop. The glow is drawn here, so the stage gets none.
            stage?.light(
                id, reading: ArtworkReading(light: reading.light, glow: nil),
                source: ArtworkSource(card.pictures.first, item: card.item, backdropURL: card.backdrop),
                size: size, frame: .zero)
        }
    }

    private func unlight() {
        if let lit { stage?.deselect(lit) }
        lit = nil
    }

    /// A row slid sideways, and a glow behind one of its cards goes with it.
    func rowScrolled(_ row: CardRowView) { glow.follow(row) }

    // MARK: - Focus

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if let id = memory.row, let row = rows.first(where: { $0.row.id == id }), row.isReady { return [row.cards] }
        return [header.view] + rows.filter(\.isReady).map(\.cards)
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        // The page stands still behind a card's menu, light and all.
        guard !menuIsOpen else { return }
        if let cell = context.nextFocusedView as? CardCell,
           let row = rows.first(where: { cell.isDescendant(of: $0) }), let index = row.cards.indexPath(for: cell)?.item {
            moved(to: (row, index))
            return
        }
        moved(to: nil)
        // Above the first row the whole top of the page belongs on screen.
        if let next = context.nextFocusedView, next.isDescendant(of: header.view), offset > 0.5 {
            DispatchQueue.main.async { [self] in scrollToTop() }
        }
    }

    private var menuIsOpen = false

    func menu(isOpen: Bool) {
        guard !isOpen else { return menuIsOpen = true }
        // Once the focus is back. On another card, if a change took its own away, the page follows.
        DispatchQueue.main.async { [self] in
            menuIsOpen = false
            // Still on its way back: `didUpdateFocus` sees it arrive.
            guard let focused = UIFocusSystem.focusSystem(for: self)?.focusedItem else { return }
            let cell = focused as? CardCell
            let row = cell.flatMap { cell in rows.first { cell.isDescendant(of: $0) } }
            let index = cell.flatMap { row?.cards.indexPath(for: $0)?.item }
            guard let row, let index else { return moved(to: nil) }
            if enteredRow != row.row.id || enteredCard != row.row.cards[index].id { moved(to: (row, index)) }
        }
    }

    /// A click on the bar. The shell's focus reset reaches only SwiftUI.
    func takeFocus() {
        UIFocusSystem.focusSystem(for: self)?.requestFocusUpdate(to: self)
    }

    func selected(_ index: Int, in row: CardRowView) {
        // A click drifts as it is pressed: one that comes right after a move meant the card before.
        guard Date.now.timeIntervalSince(lastMove) >= StableTapModifier.stableFocusWindow else { return }
        actions.select(row.row, row.row.cards[index])
    }

    private var focusedCard: RowCard? {
        guard let cell = UIFocusSystem.focusSystem(for: self)?.focusedItem as? CardCell, cell.isDescendant(of: page)
        else { return nil }
        return cell.card
    }

    /// Only where the card plays. The press is the app's otherwise, for the music in the background.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        focusedCard.flatMap(actions.play) != nil
    }

    @objc private func playPressed() { focusedCard.flatMap(actions.play)?() }

    // MARK: - Scrolling

    private var top: CGFloat { 0 }
    /// How far the page is from its top.
    private var offset: CGFloat { scroll.contentOffset.y - top }

    private func pageScrolled() {
        // Going up into a tall header, the focus engine is still scrolling when `scrollToTop` starts, and
        // the two together would take the page past its top.
        if offset < 0 { scroll.contentOffset.y = top }
        if manner.clips { glow.follow() }
        actions.scrolled(max(offset, 0))
    }

    private func scrollToTop() {
        UIView.animate(
            withDuration: MenuReturn.scroll, delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.scroll.contentOffset.y = self.top
        }
    }

    /// Back has taken the focus to the bar. Asked for once: from nearby the page scrolls up, from farther
    /// away it goes there out of sight, without passing everything in between.
    func returnToTop() {
        forgetPlaces(scrollsBack: false)
        // Whatever the last press still had to scroll is over.
        scroll.layer.removeAllAnimations()
        switch RowsReturn.way(from: offset) {
        case .stay:
            resetRows()
        case .scroll:
            scrollToTop()
            resetRows()
        case .jump:
            guard !returning else { return }
            returning = true
            UIView.animate(withDuration: 0.1, delay: 0, options: [.curveEaseIn, .allowUserInteraction]) {
                self.page.alpha = 0
            } completion: { [self] _ in
                returning = false
                // Gone back down in the meantime.
                if actions.barHasFocus() {
                    scroll.contentOffset.y = top
                    resetRows()
                    focusedRow = 0
                    for row in rows.prefix(2) { ready(row) }
                }
                UIView.animate(withDuration: 0.15, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                    self.page.alpha = 1
                }
            }
        }
    }

    private func resetRows() { for row in rows { row.returnToStart() } }

    /// The next visit starts every row at its beginning.
    private func forgetPlaces(scrollsBack: Bool) {
        memory.forget()
        focusedRow = 0
        if scrollsBack { resetRows() }
        rest()
    }

    // MARK: - Coming and going

    func isShown(_ shown: Bool) {
        guard shown != isInFront else { return }
        isInFront = shown
        leaving?.cancel()
        if shown {
            for row in rows.prefix(2) { ready(row) }
            rest()
            return
        }
        lighting?.cancel()
        glow.leave()
        unlight()
        leaving = Task { [weak self] in
            try? await Task.sleep(for: ShellPageReadiness.letsGoAfter)
            guard !Task.isCancelled, let self else { return }
            forgetPlaces(scrollsBack: true)
            scroll.contentOffset.y = top
            // Kept: the first screen, for the next visit.
            for row in rows.dropFirst(2) where row.showsPictures {
                row.showsPictures = false
                try? await Task.sleep(for: Self.step)
                guard !Task.isCancelled else { return }
            }
        }
    }
}

// MARK: - One row

/// A row's title and its cards.
final class CardRowView: UIView, UICollectionViewDataSource, UICollectionViewDelegate, HoldMenuSource {
    private(set) var row: CardRow
    private var metrics: CardRowsMetrics
    private var style: CardPictures.Style
    private weak var page: CardRowsController?

    private let title = UILabel()
    let cards: UICollectionView
    private let layout = CardRowLayout()
    private var fetching: Task<Void, Never>?

    /// Has its cards. Before that it costs nothing, and the focus passes to the next row that has.
    private(set) var isReady = false
    var showsPictures = false {
        didSet {
            guard showsPictures != oldValue else { return }
            for case let cell as CardCell in cards.visibleCells { fill(cell) }
        }
    }
    /// The screen's own margin, which the row runs through.
    var inset: CGFloat = 0 {
        didSet { if inset != oldValue { setNeedsLayout() } }
    }

    init(row: CardRow, metrics: CardRowsMetrics, style: CardPictures.Style, page: CardRowsController) {
        self.row = row
        self.metrics = metrics
        self.style = style
        self.page = page
        cards = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        place()
        cards.dataSource = self
        cards.delegate = self
        cards.register(CardCell.self, forCellWithReuseIdentifier: CardCell.reuseID)
        cards.backgroundColor = .clear
        // The lift, its shadow and the ring reach past the row.
        cards.clipsToBounds = false
        cards.showsHorizontalScrollIndicator = false
        cards.contentInsetAdjustmentBehavior = .never
        // The focus rule: a row is entered where it was left, and first at its beginning.
        cards.remembersLastFocusedIndexPath = true
        addSubview(title)
        addSubview(cards)
        showTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var cardHeight: CGFloat { Self.cardHeight(of: row, metrics: metrics) }
    private var titleHeight: CGFloat { Self.titleHeight(row) }
    var height: CGFloat { Self.height(of: row, metrics: metrics) }

    private static func cardHeight(of row: CardRow, metrics: CardRowsMetrics) -> CGFloat {
        (row.cards.map { metrics.size(of: $0).height }.max() ?? 0)
            + (row.cards.map(CardCell.captionHeight).max() ?? 0)
    }

    static func height(of row: CardRow, metrics: CardRowsMetrics) -> CGFloat {
        titleHeight(row) + CardRowsMetrics.titleGap + cardHeight(of: row, metrics: metrics)
            + 2 * metrics.vertical
    }

    private static func titleHeight(_ row: CardRow) -> CGFloat {
        row.heading == .large ? CardCell.largeRowTitleHeight : CardCell.rowTitleFont.lineHeight.rounded(.up)
    }

    private static func titleFont(_ row: CardRow) -> UIFont {
        row.heading == .large ? CardCell.largeRowTitleFont : CardCell.rowTitleFont
    }

    /// Where the cards stand; a Top 10's are as wide as their numbers make them.
    private func place() {
        layout.place(row.cards.map {
            CardCell.pictureX(for: $0, metrics: metrics, style: style) + metrics.size(of: $0).width
        }, height: cardHeight, spacing: metrics.spacing)
    }

    private func showTitle() {
        var look: [NSAttributedString.Key: Any] = [.font: Self.titleFont(row), .foregroundColor: UIColor.label]
        // The system's font brings its own spacing.
        if row.heading != .large { look[.kern] = -0.35 }
        title.attributedText = NSAttributedString(string: row.title, attributes: look)
        title.alpha = row.heading == .quiet ? 0.6 : 1
        title.accessibilityTraits = .header
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let leading = inset + metrics.leading
        title.frame = CGRect(x: leading, y: 0, width: bounds.width - leading - inset - metrics.trailing, height: titleHeight)
        cards.frame = CGRect(
            x: 0, y: titleHeight + CardRowsMetrics.titleGap, width: bounds.width, height: cardHeight + 2 * metrics.vertical)
        let insets = UIEdgeInsets(
            top: metrics.vertical, left: leading, bottom: metrics.vertical, right: inset + metrics.trailing)
        if cards.contentInset != insets {
            cards.contentInset = insets
            cards.contentOffset = start
        }
    }

    private var start: CGPoint { CGPoint(x: -cards.contentInset.left, y: -cards.contentInset.top) }

    func update(_ new: CardRow, metrics: CardRowsMetrics, style: CardPictures.Style, restyled: Bool) {
        let old = row
        row = new
        self.metrics = metrics
        self.style = style
        if old.title != new.title || old.heading != new.heading { showTitle() }
        if !restyled, isReady, old.cards.first?.size == new.cards.first?.size,
           let change = CardRowChange(from: old.cards.map(\.id), to: new.cards.map(\.id)) {
            // The cards that stay are not drawn anew, and one of them keeps the focus.
            row = old
            let update = { [self] in
                cards.performBatchUpdates {
                    row = new
                    place()
                    cards.deleteItems(at: change.removed.map { IndexPath(item: $0, section: 0) })
                    cards.insertItems(at: change.added.map { IndexPath(item: $0, section: 0) })
                }
            }
            if change.removed.isEmpty { UIView.performWithoutAnimation(update) } else { update() }
            showChanges(from: old)
            return
        }
        let isRearranged = restyled || old.cards.map(\.id) != new.cards.map(\.id)
            || old.cards.first?.size != new.cards.first?.size
        if isRearranged { place() }
        guard isReady else { return }
        if isRearranged {
            cards.reloadData()
            if restyled { setNeedsLayout() }
            return
        }
        showChanges(from: old)
    }

    private func showChanges(from old: CardRow) {
        let before = Dictionary(old.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for case let cell as CardCell in cards.visibleCells {
            guard let index = cards.indexPath(for: cell)?.item, row.cards.indices.contains(index),
                  let was = before[row.cards[index].id], was != row.cards[index] else { continue }
            cell.show(row.cards[index], metrics: metrics, style: style)
            fill(cell)
        }
    }

    func prepare() {
        guard !isReady else { return }
        isReady = true
        cards.reloadData()
        cards.layoutIfNeeded()
    }

    func returnToStart() {
        guard cards.contentOffset != start else { return }
        cards.setContentOffset(start, animated: false)
    }

    func cell(at index: Int) -> CardCell? { cards.cellForItem(at: IndexPath(item: index, section: 0)) as? CardCell }

    /// Where a card's picture stands on the page, also when it has slid off the screen.
    func center(of index: Int, on page: UIView) -> CGPoint? {
        guard row.cards.indices.contains(index),
              let place = cards.layoutAttributesForItem(at: IndexPath(item: index, section: 0)) else { return nil }
        let size = metrics.size(of: row.cards[index])
        let x = CardCell.pictureX(for: row.cards[index], metrics: metrics, style: style)
        return convert(CGPoint(
            x: place.frame.minX + x + size.width / 2 - cards.contentOffset.x + cards.frame.minX,
            y: place.frame.minY + size.height / 2 - cards.contentOffset.y + cards.frame.minY), to: page)
    }

    private func fill(_ cell: CardCell) {
        guard showsPictures else { return cell.dropPicture() }
        guard let page else { return }
        cell.loadPicture(auth: page.actions.auth())
    }

    /// The next screen of pictures in both directions, loaded and decoded before they slide in.
    func fetchAhead(of index: Int) {
        guard let page else { return }
        let wanted = (max(0, index - 4)...(index + 12)).filter(row.cards.indices.contains)
            .compactMap { row.cards[$0].pictures.first }.filter { ImageCache.shared.image(for: $0) == nil }
        guard !wanted.isEmpty else { return }
        fetching?.cancel()
        let auth = page.actions.auth()
        fetching = Task { await ImageCache.prefetch(wanted, auth: auth) }
    }

    // MARK: Collection view

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        isReady ? row.cards.count : 0
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: CardCell.reuseID, for: indexPath)
        if let cell = cell as? CardCell {
            cell.show(row.cards[indexPath.item], metrics: metrics, style: style)
            fill(cell)
            cell.accessibilityCustomActions = [HoldMenus.action { [weak self, weak cell] in cell.flatMap { self?.holdMenu(for: $0) } }]
        }
        return cell
    }

    func indexPathForPreferredFocusedView(in collectionView: UICollectionView) -> IndexPath? {
        guard let page, !row.cards.isEmpty else { return nil }
        return IndexPath(item: page.memory.index(in: row), section: 0)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        page?.selected(indexPath.item, in: self)
    }

    func holdMenu(for focused: UIView) -> HoldMenuOffer? {
        guard let cell = focused as? CardCell, let page, let index = cards.indexPath(for: cell)?.item,
              row.cards[index].hasMenu || row.cards[index].request != nil,
              let menu = page.actions.menu(row.cards[index], row) else { return nil }
        return HoldMenuOffer(menu: menu, frame: cell.superview?.convert(cell.pictureFrame, to: nil)) { [weak page, weak cell] isOpen in
            cell?.keep(isOpen)
            page?.menu(isOpen: isOpen)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { HoldMenus.shared.attach() }
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { page?.rowScrolled(self) }
}

/// One line of cards of given widths. UIKit's flow layout spread cards of different widths out further
/// than the spacing it was given.
private final class CardRowLayout: UICollectionViewLayout {
    private var places: [UICollectionViewLayoutAttributes] = []
    private var size = CGSize.zero

    func place(_ widths: [CGFloat], height: CGFloat, spacing: CGFloat) {
        var x: CGFloat = 0
        places = widths.enumerated().map { index, width in
            let place = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: 0))
            place.frame = CGRect(x: x, y: 0, width: width, height: height)
            x += width + spacing
            return place
        }
        size = CGSize(width: max(0, x - spacing), height: height)
        invalidateLayout()
    }

    override var collectionViewContentSize: CGSize { size }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard collectionView?.numberOfItems(inSection: 0) == places.count else { return [] }
        return places.filter { $0.frame.intersects(rect) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        places.indices.contains(indexPath.item) ? places[indexPath.item] : nil
    }
}

// MARK: - Glow

/// The light behind the selected card: one glow, and the one it takes over from while that fades. It lies
/// under all rows, because a row would cut it off, and follows its own card as the row slides.
private final class RowGlow: UIView {
    private struct Lit {
        let view: UIImageView
        let index: Int
        weak var row: CardRowView?
    }

    private var lit: Lit?
    private var fading: Lit?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func light(_ image: CGImage, card: CGSize, at index: Int, in row: CardRowView) {
        leave()
        let view = UIImageView(image: UIImage(cgImage: image))
        view.contentMode = .scaleToFill
        view.bounds.size = CGSize(width: card.width + 2 * ArtworkGlow.reach, height: card.height + 2 * ArtworkGlow.reach)
        view.alpha = 0
        addSubview(view)
        let new = Lit(view: view, index: index, row: row)
        lit = new
        place(new)
        UIView.animate(withDuration: ArtworkLightTiming.glow, delay: 0, options: [.curveLinear, .allowUserInteraction]) {
            view.alpha = 0.95
        }
    }

    func leave() {
        guard let old = lit else { return }
        lit = nil
        fading?.view.removeFromSuperview()
        fading = old
        UIView.animate(
            withDuration: ArtworkLightTiming.glow, delay: 0,
            options: [.curveLinear, .allowUserInteraction, .beginFromCurrentState]
        ) {
            old.view.alpha = 0
        } completion: { [weak self] _ in
            old.view.removeFromSuperview()
            if self?.fading?.view === old.view { self?.fading = nil }
        }
    }

    /// `nil` where the whole page moved, and the glow does not stand on it.
    func follow(_ row: CardRowView? = nil) {
        for glow in [lit, fading] {
            if let glow, row == nil || glow.row === row { place(glow) }
        }
    }

    private func place(_ glow: Lit) {
        guard let center = glow.row?.center(of: glow.index, on: self) else { return }
        glow.view.center = center
    }
}
#endif
