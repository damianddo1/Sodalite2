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
                Text(Self.title(menu.page))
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

    static func title(_ page: PlayerMenu.Page) -> String {
        switch page {
        case .subtitles: String(localized: "player.subtitles", defaultValue: "Subtitles")
        case .style: String(localized: "player.menu.style", defaultValue: "Style and Timing")
        case .secondSubtitle: String(localized: "player.menu.secondSubtitle", defaultValue: "Second Subtitle")
        case .audio: String(localized: "player.audio", defaultValue: "Audio")
        case .sound: String(localized: "player.menu.sound", defaultValue: "Sound")
        case .quality: String(localized: "player.menu.quality", defaultValue: "Quality")
        case .more: ""
        }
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

/// How it is playing, in the few lines most people ask for. The full panel is one row further.
enum PlayerMenuInfo {
    struct Line: Equatable {
        let label: String
        let value: String
        /// Shares its row.
        var isShort = false
    }

    @MainActor static func lines(_ viewModel: PlayerViewModel) -> [Line] {
        let player = viewModel.player, facts = viewModel.statsSourceFacts
        let file = StatsOverlayView.fileFactsDescribePlayback(playMethod: viewModel.activePlayMethod)
        let audio = viewModel.displayAudioTracks.first { $0.id == viewModel.activeAudioIndex }
        let subtitle = viewModel.subtitleStreams.first { $0.index == viewModel.activeSubtitleIndex }
        let stream = facts.stream(ofType: .video)
        let height = max(Int(player.sourceVideoHeight), Int(player.sourceVideoWidth) * 9 / 16)
        let picture = [
            [resolution(height > 0 ? height : file ? stream?.height ?? 0 : 0),
             player.sourceVideoCodecName?.uppercased()].compactMap { $0 }.joined(separator: " "),
            StatsOverlayView.videoRangeLabel(source: player.sourceVideoFormat, presented: player.sourceVideoFormat,
                                             dvProfile: nil, conversion: nil),
        ].filter { !$0.isEmpty }.joined(separator: ", ")
        let method = switch viewModel.activePlayMethod {
        case .directPlay: String(localized: "player.menu.directPlay", defaultValue: "Direct Play")
        case .directStream: String(localized: "player.menu.directStream", defaultValue: "Direct Stream")
        case .transcode: String(localized: "player.menu.transcoding", defaultValue: "Converted by the server")
        }
        var lines = [
            Line(label: String(localized: "player.menu.playing", defaultValue: "Playing"), value: method),
            Line(label: String(localized: "detail.tech.video", defaultValue: "Video"), value: picture),
        ]
        if let audio {
            lines.append(Line(label: String(localized: "player.audio", defaultValue: "Audio"),
                              value: TrackDisplayFormatter.audioDisplayName(for: audio)))
        }
        lines.append(Line(label: String(localized: "player.subtitles", defaultValue: "Subtitles"),
                          value: subtitle.map(TrackDisplayFormatter.subtitleStreamDisplayName(for:))
                            ?? String(localized: "player.subtitles.off", defaultValue: "Off")))
        if let size = facts.sizeBytes, size > 0 {
            lines.append(Line(label: String(localized: "player.menu.fileSize", defaultValue: "File Size"),
                              value: StatsOverlayView.formatFileSize(size), isShort: true))
        }
        if let bitrate = facts.bitrate, bitrate > 0 {
            lines.append(Line(label: String(localized: "detail.tech.bitrate", defaultValue: "Bitrate"),
                              value: "\(Int((Double(bitrate) / 1_000_000).rounded())) Mbps", isShort: true))
        }
        return lines
    }

    /// Named after the frame's 16:9 height, so a wide film still counts as 4K.
    static func resolution(_ height: Int) -> String? {
        switch height {
        case 1800...: "4K"
        case 1300...: "1440p"
        case 900...: "1080p"
        case 650...: "720p"
        case 1...: "\(height)p"
        default: nil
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
        var view = PlayerMenuTextRow(title: "", isFocused: isFocused, isLink: row.isLink)
        if row.isValue {
            view.leads = .init(back: viewModel.canChange(row, by: -1), on: viewModel.canChange(row, by: 1))
        }
        fill(&view, row)
        return view.equatable()
    }

    private func fill(_ view: inout PlayerMenuTextRow, _ row: PlayerMenuRow) {
        let prefs = viewModel.preferences
        func key(_ key: String) -> String { String(localized: String.LocalizationValue(key)) }
        func pick(_ name: String, _ detail: String?, _ isOn: Bool) {
            view.title = name; view.detail = detail; view.isPicked = isOn
        }
        func value(_ name: String, _ value: String) { view.title = name; view.value = value }
        func subtitle(_ index: Int, isOn: Bool) {
            guard let stream = viewModel.subtitleStreams.first(where: { $0.index == index }) else { return }
            let parts = TrackDisplayFormatter.subtitleParts(for: stream)
            let hint = view.isFocused && stream.isExternal == true && page == .subtitles
            pick(parts.name, hint ? key("player.subtitle.delete.hint") : parts.detail, isOn)
        }
        switch row {
        case .subtitlesOff: pick(key("player.subtitles.off"), nil, viewModel.activeSubtitleIndex == nil)
        case .subtitle(let index): subtitle(index, isOn: index == viewModel.activeSubtitleIndex)
        case .secondOff: pick(key("player.subtitles.off"), nil, viewModel.activeSecondarySubtitleIndex == nil)
        case .second(let index): subtitle(index, isOn: index == viewModel.activeSecondarySubtitleIndex)
        case .audio(let id):
            guard let track = viewModel.displayAudioTracks.first(where: { $0.id == id }) else { return }
            let parts = TrackDisplayFormatter.audioParts(for: track)
            pick(parts.name, parts.detail, id == viewModel.activeAudioIndex)
        case .rung(let index):
            guard viewModel.pickerQualities.indices.contains(index) else { return }
            let quality = viewModel.pickerQualities[index]
            pick(key(quality.titleKey), viewModel.qualityPickerHint(quality), quality == viewModel.displayedStreamingQuality)
        case .style: view.title = PlayerMenuPanel.title(.style)
        case .sound: view.title = PlayerMenuPanel.title(.sound)
        case .searchOnline: view.title = key("player.subtitle.searchOnline")
        case .secondSubtitle:
            let stream = viewModel.subtitleStreams.first { $0.index == viewModel.activeSecondarySubtitleIndex }
            value(PlayerMenuPanel.title(.secondSubtitle),
                  stream.map { TrackDisplayFormatter.subtitleParts(for: $0).name } ?? key("player.subtitles.off"))
        case .size: value(key("settings.playback.subtitle.size"), key(prefs.subtitleFontSize.titleKey))
        case .color: value(key("settings.playback.subtitle.color"), key(prefs.subtitleColor.titleKey))
        case .background: value(key("settings.playback.subtitle.background"), key(prefs.subtitleBackground.titleKey))
        case .font: value(String(localized: "player.menu.font", defaultValue: "Font"), key(prefs.subtitleFont.titleKey))
        case .weight: value(String(localized: "player.menu.weight", defaultValue: "Weight"), key(prefs.subtitleWeight.titleKey))
        case .position:
            value(String(localized: "player.menu.position", defaultValue: "Position"), prefs.subtitleVerticalPosition.label)
        case .timing:
            value(String(localized: "player.menu.timing", defaultValue: "Timing"),
                  PlaybackSettingsView.formatSubtitleDelay(viewModel.itemSubtitleOffset))
        case .nightMode: value(key("settings.playback.nightMode"), key(prefs.nightMode.titleKey))
        case .dialogue: value(key("settings.playback.dialogueBoost"), key(prefs.dialogueBoost.titleKey))
        case .speakers: value(key("settings.playback.speakers"), key(prefs.speakerLayout.titleKey))
        case .audioDelay:
            value(String(localized: "player.menu.audioSync", defaultValue: "Audio Sync"),
                  AudioDelay.label(prefs.audioDelayMilliseconds))
        case .quality: value(PlayerMenuPanel.title(.quality), viewModel.displayedStreamingQuality.shortLabel)
        case .speed:
            value(String(localized: "player.menu.speed", defaultValue: "Speed"),
                  TransportBar.speedLabel(for: viewModel.activeSpeedIndex))
        case .zoom:
            value(String(localized: "player.menu.zoom", defaultValue: "Zoom"), key(viewModel.pictureMode.titleKey))
        case .upscaling:
            value(String(localized: "player.menu.upscaling", defaultValue: "Upscaling"),
                  key(viewModel.upscaleToggleState == .off ? "common.off" : "common.on"))
        case .pip: view.title = key("player.pip")
        case .startOver: view.title = key("pick.startOver")
        case .technical: view.title = key("detail.techInfo")
        case .episode, .chapter: break
        }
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
        switch row {
        case .episode(let index) where viewModel.seasonEpisodes.indices.contains(index):
            let episode = viewModel.seasonEpisodes[index]
            let isPlaying = episode.id == viewModel.item.id
            PlayerMenuCard(
                title: episodeTitle(episode),
                detail: isPlaying ? String(localized: "player.menu.playingNow", defaultValue: "Playing now")
                    : episode.runTimeTicks.flatMap { $0 > 0 ? $0.ticksToDurationDisplay : nil } ?? "",
                progress: isPlaying ? Double(viewModel.progress)
                    : episode.userData?.played == true ? 1 : episode.userData?.playedPercentage.map { $0 / 100 },
                isFocused: isFocused
            ) {
                AsyncCachedImage(url: episodeImageURL(episode)) {
                    $0.resizable().aspectRatio(contentMode: .fill)
                } placeholder: { Color.white.opacity(0.08) }
            }
        case .chapter(let index) where viewModel.chapters.indices.contains(index):
            let chapter = viewModel.chapters[index]
            PlayerMenuCard(
                title: chapter.name.flatMap { $0.isEmpty ? nil : $0 }
                    ?? String(localized: "player.chapter.fallback", defaultValue: "Chapter \(index + 1)"),
                detail: chapter.startSeconds.clockDisplay(),
                progress: nil, isFocused: isFocused
            ) {
                PlayerMenuChapterImage(index: index) { await viewModel.chapterThumbnail(forIndex: $0) }
            }
        default: EmptyView()
        }
    }

    private func episodeTitle(_ episode: JellyfinItem) -> String {
        let name = viewModel.spoilerPolicy.visibleTitle(of: episode).flatMap { $0.isEmpty ? nil : $0 }
        guard let number = episode.indexNumber else { return name ?? viewModel.spoilerPolicy.displayName(of: episode) }
        return name.map { "\(number). \($0)" } ?? viewModel.spoilerPolicy.displayName(of: episode)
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

    private func title(_ tab: PlayerMenu.Tab) -> String {
        switch tab {
        case .episodes: String(localized: "player.episodes", defaultValue: "Episodes")
        case .chapters: String(localized: "player.chapters", defaultValue: "Chapters")
        case .video: String(localized: "detail.tech.video", defaultValue: "Video")
        case .info: String(localized: "player.menu.info", defaultValue: "Info")
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tabs, id: \.self) { tab in
                let isLit = tab == selected && isFocused
                Text(title(tab))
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

private struct PlayerMenuChapterImage: View {
    let index: Int
    let load: (Int) async -> CGImage?
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.white.opacity(0.08)
            if let image { Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill) }
        }
        .task { image = await load(index) }
    }
}
#endif
