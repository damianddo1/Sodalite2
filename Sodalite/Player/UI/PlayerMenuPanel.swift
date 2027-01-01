#if os(tvOS)
import AetherEngine
import SwiftUI

/// The dark panel above the buttons of the Apple TV bar. Display only: the host moves the focus through
/// `PlayerViewModel.menu`, and this is the one view of the bar that reads it.
struct PlayerMenuPanel: View {
    let viewModel: PlayerViewModel
    let episodeImageURL: (JellyfinItem) -> URL?

    @Environment(\.dependencies) private var dependencies

    static let rowHeight: CGFloat = 70
    static let cardHeight: CGFloat = 140
    private static let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)

    var body: some View {
        // Kept while the panel fades out, when there is no menu any more.
        let menu = viewModel.menu ?? lastMenu
        ZStack(alignment: .top) {
            if let menu { content(menu).padding(20) }
        }
        .frame(width: menu?.width ?? 560, alignment: .top)
        // As tall as its contents, whatever the row of buttons it hangs from offers.
        .fixedSize(horizontal: false, vertical: true)
        .background { Self.shape.fill(Color(red: 0.07, green: 0.07, blue: 0.09).opacity(0.93)) }
        .overlay {
            Self.shape.strokeBorder(LinearGradient(stops: PlayerBarMetrics.rim, startPoint: .top, endPoint: .bottom),
                                    lineWidth: 1)
        }
        .clipShape(Self.shape)
        .foregroundStyle(.white)
        .onChange(of: viewModel.menu, initial: true) { _, new in if let new { lastMenu = new } }
        .task { await warmEpisodes() }
    }

    @State private var lastMenu: PlayerMenu?

    @ViewBuilder
    private func content(_ menu: PlayerMenu) -> some View {
        let rows = viewModel.menuRows(on: menu.page)
        VStack(alignment: .leading, spacing: 0) {
            if case .more(let tab) = menu.page {
                PlayerMenuTabs(tabs: viewModel.menuTabs, selected: tab, isFocused: menu.row == nil)
                    .equatable()
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity)
            } else {
                Text(PlayerMenuText.title(menu.page))
                    .font(AppType.font(size: 34, weight: 660))
                    .tracking(-0.5)
                    .padding(EdgeInsets(top: 10, leading: 22, bottom: 12, trailing: 22))
            }
            switch menu.page {
            case .more(.episodes), .more(.chapters):
                PlayerMenuWindow(rows: rows, focus: menu.row, rowHeight: Self.cardHeight, visible: 4) { row, isFocused in
                    PlayerMenuPictureRow(viewModel: viewModel, row: row, isFocused: isFocused,
                                         episodeImageURL: episodeImageURL)
                        .equatable()
                }
                .id(menu.page == .more(.episodes))
            case .more(.info):
                info
                line
                text(.technical, on: menu.page, isFocused: menu.row == 0)
            default:
                // The options stay in place above a list that scrolls.
                let options = PlayerViewModel.optionCount(in: rows, on: menu.page)
                if options > 0 {
                    ForEach(Array(rows.prefix(options).enumerated()), id: \.element) { index, row in
                        text(row, on: menu.page, isFocused: menu.row == index)
                    }
                    line
                }
                PlayerMenuWindow(rows: Array(rows.dropFirst(options)),
                                 focus: menu.row.flatMap { $0 < options ? nil : $0 - options },
                                 rowHeight: Self.rowHeight,
                                 visible: options > 0 ? 9 - options - 1 : 9) { row, isFocused in
                    text(row, on: menu.page, isFocused: isFocused)
                }
            }
        }
        .id(menu.page)
    }

    private func text(_ row: PlayerMenuRow, on page: PlayerMenu.Page, isFocused: Bool) -> some View {
        PlayerMenuTrackRow(viewModel: viewModel, row: row, page: page, isFocused: isFocused).equatable()
    }

    private var line: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(height: 1.5).padding(.horizontal, 22).padding(.vertical, 13)
    }

    /// The pictures around the current episode, so More opens with them in place.
    private func warmEpisodes() async {
        let episodes = viewModel.seasonEpisodes
        guard let at = episodes.firstIndex(where: { $0.id == viewModel.item.id }) else { return }
        let near = episodes[max(0, at - 4)..<min(episodes.count, at + 8)].compactMap(episodeImageURL)
        await ImageCache.prefetch(near, auth: ImageAuth.snapshot(dependencies.sessionRegistry))
    }

    // MARK: - Info

    private var info: some View {
        let lines = PlayerMenuInfo.lines(viewModel)
        let short = lines.filter(\.isShort)
        return VStack(alignment: .leading, spacing: 18) {
            ForEach(lines.filter { !$0.isShort }, id: \.label, content: infoLine)
            if !short.isEmpty {
                HStack(spacing: 0) {
                    ForEach(short, id: \.label) { infoLine($0).frame(maxWidth: .infinity, alignment: .leading) }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
    }

    private func infoLine(_ line: PlayerMenuInfo.Line) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(line.label).font(AppType.font(size: 24, weight: AppType.Weight.body)).foregroundStyle(.white.opacity(0.63))
            Text(line.value).font(AppType.font(size: 30, weight: 560)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Pieces

/// A list that draws only the rows on screen and moves them itself: a season of episodes costs the same
/// as four of them.
private struct PlayerMenuWindow<Row: View>: View {
    let rows: [PlayerMenuRow]
    let focus: Int?
    let rowHeight: CGFloat
    let visible: Int
    @ViewBuilder let row: (PlayerMenuRow, Bool) -> Row

    @State private var top: Int?

    private func top(for focus: Int?, from current: Int?) -> Int {
        let last = max(0, rows.count - visible)
        guard let focus, focus < rows.count else { return min(current ?? 0, last) }
        // Moves only when the focus would leave the window, with one row left to see beyond it.
        guard let current else { return max(0, min(last, focus - 1)) }
        let low = focus - visible + (visible > 2 ? 2 : 1), high = focus - (visible > 2 ? 1 : 0)
        return max(0, min(last, max(low, min(high, current))))
    }

    var body: some View {
        let first = top(for: focus, from: top)
        ZStack(alignment: .top) {
            Color.clear
            ForEach(max(0, first - 1)..<min(rows.count, first + visible + 1), id: \.self) { index in
                row(rows[index], index == focus)
                    .frame(height: rowHeight)
                    .offset(y: CGFloat(index - first) * rowHeight)
            }
        }
        .frame(height: CGFloat(min(rows.count, visible)) * rowHeight)
        .clipped()
        .onChange(of: first, initial: true) { _, new in top = new }
    }
}

/// One row of text. It works out its own words, so a move redraws the row left and the row reached and
/// nothing else, however many languages a file has.
private struct PlayerMenuTrackRow: View, Equatable {
    let viewModel: PlayerViewModel
    let row: PlayerMenuRow
    let page: PlayerMenu.Page
    let isFocused: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.row == b.row && a.page == b.page && a.isFocused == b.isFocused
    }

    var body: some View {
        let words = PlayerMenuRowText(row, on: page, viewModel: viewModel, offersDelete: isFocused)
        var view = PlayerMenuTextRow(title: words.title, detail: words.detail, value: words.value,
                                     isPicked: words.isPicked, isFocused: isFocused, isLink: row.isLink)
        if row.isValue {
            view.leads = .init(back: viewModel.canChange(row, by: -1), on: viewModel.canChange(row, by: 1))
        }
        return view.equatable()
    }
}

/// An episode or a chapter, with the same rule.
private struct PlayerMenuPictureRow: View, Equatable {
    let viewModel: PlayerViewModel
    let row: PlayerMenuRow
    let isFocused: Bool
    let episodeImageURL: (JellyfinItem) -> URL?

    static func == (a: Self, b: Self) -> Bool { a.row == b.row && a.isFocused == b.isFocused }

    var body: some View {
        if let words = PlayerMenuPictureText(row, viewModel: viewModel) {
            PlayerMenuCard(title: words.title, detail: words.detail, progress: words.progress, isFocused: isFocused) {
                PlayerMenuPicture(viewModel: viewModel, row: row, episodeImageURL: episodeImageURL)
            }
        }
    }
}

struct PlayerMenuTextRow: View, Equatable {
    var title: String
    var detail: String?
    var value: String?
    /// nil where nothing can be picked, so no room is kept for a check mark.
    var isPicked: Bool?
    let isFocused: Bool
    let isLink: Bool
    /// Where left and right still lead, for a value changed in place.
    var leads: Leads?

    struct Leads: Equatable {
        let back: Bool
        let on: Bool
    }

    var body: some View {
        HStack(spacing: 18) {
            if let isPicked {
                Image(systemName: "checkmark").font(.system(size: 24, weight: .bold))
                    .opacity(isPicked ? 1 : 0)
                    .frame(width: 34)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).layoutPriority(1)
                if let detail {
                    Text(detail).font(AppType.font(size: 24, weight: AppType.Weight.body))
                        .foregroundStyle(isFocused ? .black.opacity(0.6) : .white.opacity(0.58))
                }
            }
            Spacer(minLength: 12)
            if let value {
                HStack(spacing: 14) {
                    if let leads { arrow("chevron.left", isShown: leads.back) }
                    Text(value).monospacedDigit()
                    if let leads { arrow("chevron.right", isShown: leads.on) }
                }
                .foregroundStyle(isFocused ? .black.opacity(0.75) : .white.opacity(0.66))
            }
            if isLink { Image(systemName: "chevron.right").font(.system(size: 22, weight: .semibold)).opacity(0.7) }
        }
        .font(AppType.font(size: 30, weight: isPicked == false && !isFocused ? 460 : AppType.Weight.control))
        .lineLimit(1)
        .foregroundStyle(isFocused ? Color.black.opacity(0.93) : .white.opacity(isPicked == false ? 0.79 : 1))
        .padding(.horizontal, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: PlayerMenuPanel.rowHeight)
        .background { if isFocused { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.92)) } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked == true ? .isSelected : [])
    }

    /// Keeps its place when there is nothing further that way, so the value does not jump.
    private func arrow(_ name: String, isShown: Bool) -> some View {
        Image(systemName: name).font(.system(size: 20, weight: .semibold)).opacity(isFocused && isShown ? 0.8 : 0)
    }
}

private struct PlayerMenuTabs: View, Equatable {
    let tabs: [PlayerMenu.Tab]
    let selected: PlayerMenu.Tab
    let isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tabs, id: \.self) { tab in
                let isLit = tab == selected && isFocused
                Text(PlayerMenuText.title(tab))
                    .font(AppType.font(size: 26, weight: AppType.Weight.control))
                    .foregroundStyle(isLit ? Color.black.opacity(0.93) : .white.opacity(tab == selected ? 1 : 0.77))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 9)
                    .background {
                        if tab == selected { Capsule().fill(.white.opacity(isLit ? 0.92 : 0.15)) }
                    }
                    .accessibilityAddTraits(tab == selected ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(6)
        .background(Capsule().fill(.white.opacity(0.07)))
    }
}

private struct PlayerMenuCard<Picture: View>: View {
    let title: String
    let detail: String
    let progress: Double?
    let isFocused: Bool
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        HStack(spacing: 24) {
            picture()
                .frame(width: 224, height: 126)
                .overlay(alignment: .bottom) {
                    if let progress, progress > 0 {
                        Capsule().fill(.white.opacity(0.32))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white).frame(width: 196 * min(1, progress))
                            }
                            .frame(width: 196, height: 6)
                            .padding(.bottom, 12)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(AppType.font(size: 28, weight: 580)).lineLimit(2)
                Text(detail).font(AppType.font(size: 24, weight: AppType.Weight.body)).monospacedDigit()
                    .foregroundStyle(isFocused ? .black.opacity(0.65) : .white.opacity(0.66))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(isFocused ? Color.black.opacity(0.93) : .white)
        .padding(.horizontal, 12)
        .frame(height: PlayerMenuPanel.cardHeight)
        .background { if isFocused { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.white.opacity(0.88)) } }
        .accessibilityElement(children: .combine)
    }
}
#endif
