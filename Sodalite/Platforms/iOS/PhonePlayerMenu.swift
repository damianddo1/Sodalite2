import SwiftUI

/// The menus of the iPhone's player: Apple TV's pages and rows, for a finger. Beside the picture sideways,
/// under it upright and on the lower half of a folded phone.
struct PhonePlayerMenu: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout
    let episodeImageURL: (JellyfinItem) -> URL?

    @Environment(\.phoneTouches) private var touches
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rowHeight: CGFloat = 48
    private static let cardHeight: CGFloat = 78
    private static let infoHeight: CGFloat = 40
    private static let headHeight: CGFloat = 50
    private static let lineHeight: CGFloat = 13
    private static let padding: CGFloat = 10
    private static let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear
            if let menu = viewModel.menu { panel(menu).transition(arrival) }
        }
        .animation(.easeOut(duration: 0.22), value: viewModel.menu == nil)
    }

    private var arrival: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 14))
    }

    private func panel(_ menu: PlayerMenu) -> some View {
        let area = layout.menu(isTall: menu.isPictures)
        let rows = viewModel.menuRows(on: menu.page).filter { layout.allowsFill || $0 != .zoom }
        return VStack(spacing: 0) {
            // Close to the edge of the screen iOS stretches the list out under the safe area, behind the tabs.
            head(menu.page).frame(height: Self.headHeight).zIndex(1)
            VStack(spacing: 0) { list(rows, on: menu.page) }.clipped()
        }
        .padding(Self.padding)
        .frame(width: area.width, height: height(rows, on: menu, in: area), alignment: .top)
        .background {
            ZStack {
                // A finger on the panel is the panel's, also between two rows.
                PhoneTouchGround(ground: .control)
                Self.shape.fill(Color(red: 24 / 255, green: 24 / 255, blue: 31 / 255).opacity(0.94))
                    .allowsHitTesting(false)
            }
        }
        .overlay { Self.shape.strokeBorder(.white.opacity(0.15), lineWidth: 1).allowsHitTesting(false) }
        .clipShape(Self.shape)
        .foregroundStyle(.white)
        .position(x: area.midX, y: area.maxY - height(rows, on: menu, in: area) / 2)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: menu.page)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { viewModel.leaveMenu() }
    }

    /// As tall as what is in it. Lists of pictures, and everything on a folded phone, take all there is.
    private func height(_ rows: [PlayerMenuRow], on menu: PlayerMenu, in area: CGRect) -> CGFloat {
        if menu.isPictures || layout.mode == .folded { return area.height }
        var needed = Self.headHeight + Self.padding * 2
        if menu.page == .more(.info) {
            needed += CGFloat(PlayerMenuInfo.lines(viewModel).count) * Self.infoHeight + Self.lineHeight + Self.rowHeight
        } else {
            let options = PlayerViewModel.optionCount(in: rows, on: menu.page)
            needed += CGFloat(rows.count + (menu.page == .more(.video) ? locks.count : 0)) * Self.rowHeight
                + (options > 0 ? Self.lineHeight : 0)
        }
        // Upright it stays under the picture, whose subtitles are read while they are being chosen.
        let most = layout.isWide ? area.height : layout.menu(isTall: true).height
        guard needed > most else { return needed }
        if menu.page == .more(.info) { return most }
        // A list that goes on ends in half a row, or nothing would say that there is more.
        let hidden = ((needed - most) / Self.rowHeight - 0.45).rounded(.up) + 0.45
        return needed - hidden * Self.rowHeight
    }

    // MARK: - Title and tabs

    @ViewBuilder
    private func head(_ page: PlayerMenu.Page) -> some View {
        if case .more(let selected) = page {
            HStack(spacing: 2) {
                ForEach(viewModel.menuTabs, id: \.self) { tab in
                    Button { press { viewModel.openMenu(.more(tab)) } } label: {
                        Text(PlayerMenuText.title(tab))
                            .font(AppType.font(size: 14, weight: 560))
                            .lineLimit(1)
                            .foregroundStyle(.white.opacity(tab == selected ? 1 : 0.77))
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background { if tab == selected { Capsule().fill(.white.opacity(0.18)) } }
                            .contentShape(Rectangle().inset(by: -4))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == selected ? .isSelected : [])
                }
            }
            .padding(.bottom, 8)
        } else {
            HStack(spacing: 2) {
                if page.isSubpage {
                    Button { press { viewModel.stepBackInMenu() } } label: {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                            .frame(width: 40, height: Self.headHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("player.error.back"))
                }
                Text(PlayerMenuText.title(page))
                    .font(AppType.font(size: 19, weight: 680))
                    .padding(.leading, page.isSubpage ? 0 : 12)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func list(_ rows: [PlayerMenuRow], on page: PlayerMenu.Page) -> some View {
        switch page {
        case .more(.info):
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(PlayerMenuInfo.lines(viewModel), id: \.label, content: infoLine)
                    line
                    row(.technical, on: page)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        default:
            // What changes a list stays under it: with forty languages it would be out of sight otherwise.
            let options = PlayerViewModel.optionCount(in: rows, on: page)
            let listed = Array(rows.dropFirst(options))
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(listed, id: \.self) { item in
                            if page.isPictures { card(item) } else { row(item, on: page) }
                        }
                        if page == .more(.video) { ForEach(locks, id: \.self, content: lock) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                // Opens where the film is, or at what is picked.
                .onAppear {
                    guard let at = viewModel.menu?.row, viewModel.menuRows(on: page).indices.contains(at) else { return }
                    reader.scrollTo(viewModel.menuRows(on: page)[at], anchor: page.isPictures ? .center : nil)
                }
            }
            .id(page)
            if options > 0 {
                line
                ForEach(rows.prefix(options).reversed(), id: \.self) { row($0, on: page) }
            }
        }
    }

    private var line: some View {
        Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.horizontal, 12)
            .frame(height: Self.lineHeight)
    }

    private func row(_ row: PlayerMenuRow, on page: PlayerMenu.Page) -> some View {
        let words = PlayerMenuRowText(row, on: page, viewModel: viewModel)
        return HStack(spacing: 0) {
            if row.isValue {
                Text(words.title).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                stepper(row, value: words.value ?? "")
            } else {
                Button { press { viewModel.pick(row) } } label: { label(words, isLink: row.isLink) }
                    .buttonStyle(PhonePlayerRowPress())
                    .accessibilityAddTraits(words.isPicked == true ? .isSelected : [])
                if case .subtitle(let stream) = row, page == .subtitles,
                   viewModel.subtitleStreams.first(where: { $0.index == stream })?.isExternal == true {
                    Button { press { viewModel.leaveMenu(); viewModel.requestSubtitleDeletion(streamIndex: stream) } } label: {
                        Image(systemName: "trash").font(.system(size: 15, weight: .medium)).opacity(0.7)
                            .frame(width: 44, height: Self.rowHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("player.subtitle.delete.title"))
                }
            }
        }
        .font(AppType.font(size: 16, weight: 540))
        .padding(.leading, row.isValue ? 12 : 0)
        .frame(height: Self.rowHeight)
    }

    private func label(_ words: PlayerMenuRowText, isLink: Bool) -> some View {
        HStack(spacing: 10) {
            if let isPicked = words.isPicked {
                Image(systemName: "checkmark").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Color(red: 1, green: 138 / 255, blue: 60 / 255))
                    .opacity(isPicked ? 1 : 0)
                    .frame(width: 18)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(words.title).layoutPriority(1)
                if let detail = words.detail {
                    Text(detail).font(AppType.font(size: 14, weight: 480)).foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer(minLength: 8)
            if let value = words.value { Text(value).foregroundStyle(.white.opacity(0.66)) }
            if isLink { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).opacity(0.7) }
        }
        .lineLimit(1)
        .foregroundStyle(.white.opacity(words.isPicked == false ? 0.84 : 1))
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.rowHeight)
        .contentShape(Rectangle())
    }

    private func stepper(_ row: PlayerMenuRow, value: String) -> some View {
        HStack(spacing: 0) {
            step(row, by: -1)
            Text(value).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75).frame(minWidth: 76)
                .foregroundStyle(.white.opacity(0.88))
            step(row, by: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(PlayerMenuRowText(row, on: viewModel.menu?.page ?? .style, viewModel: viewModel).title))
        .accessibilityValue(Text(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: viewModel.step(row, by: 1)
            case .decrement: viewModel.step(row, by: -1)
            @unknown default: break
            }
        }
    }

    private func step(_ row: PlayerMenuRow, by direction: Int) -> some View {
        let leads = viewModel.canChange(row, by: direction)
        return Button { press { viewModel.step(row, by: direction) } } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PhonePlayerPress())
        .buttonRepeatBehavior(row == .timing || row == .audioDelay ? .enabled : .disabled)
        .disabled(!leads)
        .opacity(leads ? 0.85 : 0.25)
    }

    // MARK: - Episodes and chapters

    @ViewBuilder
    private func card(_ row: PlayerMenuRow) -> some View {
        if let words = PlayerMenuPictureText(row, viewModel: viewModel) {
            let isCurrent = words.isPlaying || row == viewModel.activeChapterIndex.map { .chapter($0) }
            Button { press { viewModel.pick(row) } } label: {
                HStack(spacing: 12) {
                    Color.white.opacity(0.06)
                        .overlay { PlayerMenuPicture(viewModel: viewModel, row: row, episodeImageURL: episodeImageURL) }
                        .frame(width: 112, height: 63)
                        .overlay(alignment: .bottom) { if let progress = words.progress, progress > 0 { bar(progress) } }
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(words.title).font(AppType.font(size: 15, weight: 600)).lineLimit(2)
                        Text(words.detail).font(AppType.font(size: 13, weight: 480)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.66))
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .frame(height: Self.cardHeight)
                .background {
                    if isCurrent { RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.white.opacity(0.12)) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PhonePlayerRowPress())
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
        }
    }

    private func bar(_ progress: Double) -> some View {
        Capsule().fill(.white.opacity(0.32))
            .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: 98 * min(1, progress)) }
            .frame(width: 98, height: 3)
            .padding(.bottom, 6)
    }

    private func infoLine(_ line: PlayerMenuInfo.Line) -> some View {
        HStack(spacing: 14) {
            Text(line.label).foregroundStyle(.white.opacity(0.63))
            Spacer(minLength: 0)
            Text(line.value).multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(AppType.font(size: 15, weight: 520))
        .padding(.horizontal, 12)
        .frame(height: Self.infoHeight)
        .accessibilityElement(children: .combine)
    }

    // MARK: - What only a phone has

    private enum Lock: Hashable { case rotation, touch }

    private var locks: [Lock] {
        let controls = viewModel.preferences.playerControls
        return (controls.isVisible(.rotationLock, in: .topBar) && !PhoneLayout.isPad ? [.rotation] : [])
            + (controls.isVisible(.childLock, in: .topBar) ? [.touch] : [])
    }

    @ViewBuilder
    private func lock(_ lock: Lock) -> some View {
        switch lock {
        case .rotation:
            PhoneRotationLockRow(viewModel: viewModel, isMuted: { touches?.isMuted == true })
                .frame(height: Self.rowHeight)
        case .touch:
            Button { press { viewModel.lockInput() } } label: {
                label(.init(title: String(localized: "player.phone.lockTouch"),
                            value: String(localized: "player.phone.lockTouch.detail")), isLink: false)
            }
            .buttonStyle(PhonePlayerRowPress())
            .font(AppType.font(size: 16, weight: 540))
        }
    }

    /// One of two fingers picks nothing.
    private func press(_ action: () -> Void) {
        if touches?.isMuted != true { action() }
    }
}

/// On keeps the film as it is held now, off lets it turn with the phone. An open folding phone turns until
/// this is switched on.
private struct PhoneRotationLockRow: View {
    let viewModel: PlayerViewModel
    let isMuted: () -> Bool
    @State private var isOn = PlayerOrientation.holdsDirection

    var body: some View {
        Toggle(isOn: Binding { isOn } set: { new in
            guard !isMuted() else { return }
            viewModel.preferences.playerRotationLocked = new
            new ? PlayerOrientation.lockToCurrent() : PlayerOrientation.follow()
            isOn = new
        }) { Text("playerControls.control.rotationLock").lineLimit(1) }
            .tint(Color(red: 1, green: 106 / 255, blue: 19 / 255))
            .font(AppType.font(size: 16, weight: 540))
            .padding(.horizontal, 12)
    }
}

private struct PhonePlayerRowPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background {
            RoundedRectangle(cornerRadius: 17, style: .continuous).fill(.white.opacity(configuration.isPressed ? 0.12 : 0))
        }
        .padPointer(RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
}

private extension PlayerMenu {
    var isPictures: Bool { page.isPictures }
}

private extension PlayerMenu.Page {
    var isPictures: Bool { self == .more(.episodes) || self == .more(.chapters) }
    var isSubpage: Bool {
        switch self {
        case .style, .secondSubtitle, .sound, .quality: true
        default: false
        }
    }
}

private extension PlayerViewModel {
    /// A tap is the focus and Select at once.
    func pick(_ row: PlayerMenuRow) {
        guard focus(row) else { return }
        confirmMenuRow()
    }

    func step(_ row: PlayerMenuRow, by direction: Int) {
        guard focus(row) else { return }
        stepInMenu(by: direction)
    }

    private func focus(_ row: PlayerMenuRow) -> Bool {
        guard var menu, let index = menuRows.firstIndex(of: row) else { return false }
        menu.row = index
        trackDropdown = .menu(menu)
        return true
    }
}
