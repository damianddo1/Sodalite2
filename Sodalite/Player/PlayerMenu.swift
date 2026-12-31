import AetherEngine
import Foundation

/// The menu open above the buttons of the Apple TV bar: which page, and which row has the focus.
struct PlayerMenu: Equatable {
    enum Tab: Hashable, CaseIterable { case episodes, chapters, video, info }

    enum Page: Hashable {
        case subtitles, style, secondSubtitle
        case audio, sound
        case more(Tab), quality
    }

    var page: Page
    /// nil while the tabs of More have the focus.
    var row: Int?

    var width: CGFloat {
        switch page {
        case .more, .quality: 640
        default: 560
        }
    }
}

enum PlayerMenuRow: Hashable {
    case subtitlesOff, subtitle(Int), style, searchOnline
    case size, color, background, font, weight, position, timing, secondSubtitle
    case secondOff, second(Int)
    case audio(Int), sound, speakers, dialogue, nightMode, audioDelay
    case episode(Int), chapter(Int)
    case quality, rung(Int), speed, zoom, upscaling, pip, startOver
    case technical

    /// Changed with left and right in place.
    var isValue: Bool {
        switch self {
        case .size, .color, .background, .font, .weight, .position, .timing,
             .speakers, .dialogue, .nightMode, .audioDelay, .speed, .zoom: true
        default: false
        }
    }

    /// Opens another page.
    var isLink: Bool {
        switch self {
        case .style, .secondSubtitle, .sound, .quality: true
        default: false
        }
    }

    var audioSetting: AudioMenuRow? {
        switch self {
        case .speakers: .speakers
        case .dialogue: .dialogue
        case .nightMode: .nightMode
        case .audioDelay: .delay
        default: nil
        }
    }
}

extension PlayerViewModel {
    var menu: PlayerMenu? {
        if case .menu(let menu) = trackDropdown { menu } else { nil }
    }

    // MARK: - What each page lists

    var menuRows: [PlayerMenuRow] { menu.map { menuRows(on: $0.page) } ?? [] }

    /// The options of a list of tracks come first: under it, a file with forty languages hides them.
    func menuRows(on page: PlayerMenu.Page) -> [PlayerMenuRow] {
        switch page {
        case .subtitles:
            [.style] + (supportsSubtitleSearch ? [.searchOnline] : [])
                + [.subtitlesOff] + menuSubtitleStreams.map { .subtitle($0.index) }
        case .style: styleRows
        case .secondSubtitle: [.secondOff] + secondarySubtitleCandidates.map { .second($0.index) }
        case .audio: (supportsAudioShaping ? [.sound] : []) + displayAudioTracks.map { .audio($0.id) }
        case .sound: [.nightMode, .dialogue, .speakers, .audioDelay]
        case .more(.episodes): seasonEpisodes.indices.map { .episode($0) }
        case .more(.chapters): chapters.indices.map { .chapter($0) }
        case .more(.video): videoRows
        case .more(.info): [.technical]
        case .quality: pickerQualities.indices.map { .rung($0) }
        }
    }

    /// Only what changes the subtitle on screen: a picture-based one has a place and a time but no
    /// type, and a styled one brings its own look.
    private var styleRows: [PlayerMenuRow] {
        let active = subtitleStreams.first { $0.index == activeSubtitleIndex }
        var rows: [PlayerMenuRow] = [.size, .color, .background, .font, .weight, .position]
        if assRenderer != nil, activeSecondarySubtitleIndex == nil {
            rows = []
        } else if let active, Self.isBitmapSubtitle(active) {
            rows = [.position]
        }
        if supportsSubtitleOffset { rows.append(.timing) }
        if activeSecondarySubtitleIndex != nil || !secondarySubtitleCandidates.isEmpty { rows.append(.secondSubtitle) }
        return rows
    }

    /// What the viewer hid in Settings stays hidden (Sodalite#194).
    private var videoRows: [PlayerMenuRow] {
        let visible = preferences.playerControls.visibleControls(in: .transport)
        var rows: [PlayerMenuRow] = []
        if visible.contains(.quality), supportsQualityChoice { rows.append(.quality) }
        if visible.contains(.speed) { rows.append(.speed) }
        if visible.contains(.picture) { rows.append(.zoom) }
        if visible.contains(.upscaling), upscaleToggleState != nil { rows.append(.upscaling) }
        if visible.contains(.pip), isPiPAvailable, isPiPPossible { rows.append(.pip) }
        if visible.contains(.restart) { rows.append(.startOver) }
        return rows
    }

    var menuTabs: [PlayerMenu.Tab] {
        let visible = preferences.playerControls.visibleControls(in: .transport)
        return PlayerMenu.Tab.allCases.filter {
            switch $0 {
            case .episodes: visible.contains(.episodes) && seasonEpisodes.count > 1
            case .chapters: visible.contains(.chapters) && chapters.count > 1
            case .video: !videoRows.isEmpty
            case .info: true
            }
        }
    }

    /// The tracks in the order the menu opened with, so picking one never moves the list under it.
    var menuSubtitleStreams: [MediaStream] {
        let streams = displaySubtitleStreams
        let known = menuSubtitleOrder.compactMap { index in streams.first { $0.index == index } }
        return known + streams.filter { !menuSubtitleOrder.contains($0.index) }
    }

    /// A short list keeps the file's order. A long one starts with what is on and with the viewer's languages.
    static func menuOrder(of streams: [MediaStream], active: Int?, preferred: [String]) -> [Int] {
        guard streams.count > 6 else { return streams.map(\.index) }
        func rank(_ stream: MediaStream) -> Int {
            if stream.index == active { return 0 }
            let place = preferred.firstIndex { languagesMatch($0, stream.language) }
            return place.map { $0 + 1 } ?? preferred.count + 1
        }
        return streams.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element.index)
    }

    /// How many rows above the tracks of a list are options.
    static func optionCount(in rows: [PlayerMenuRow], on page: PlayerMenu.Page) -> Int {
        guard page == .subtitles || page == .audio else { return 0 }
        return rows.prefix { $0.isLink || $0 == .searchOnline }.count
    }

    // MARK: - Opening and leaving

    func openMenu(_ page: PlayerMenu.Page) {
        cancelControlsHide()
        if page == .subtitles {
            let device = Locale.preferredLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
            menuSubtitleOrder = Self.menuOrder(of: displaySubtitleStreams, active: activeSubtitleIndex,
                                               preferred: [preferences.preferredSubtitleLanguage].compactMap { $0 } + device)
        }
        trackDropdown = .menu(PlayerMenu(page: page, row: menuEntryRow(on: page)))
    }

    /// Where a page opens: on what is picked or playing.
    private func menuEntryRow(on page: PlayerMenu.Page) -> Int {
        let current: PlayerMenuRow? = switch page {
        case .subtitles: activeSubtitleIndex.map { .subtitle($0) } ?? .subtitlesOff
        case .secondSubtitle: activeSecondarySubtitleIndex.map { .second($0) }
        case .audio: activeAudioIndex.map { .audio($0) }
        case .more(.episodes): seasonEpisodes.firstIndex { $0.id == item.id }.map { .episode($0) }
        case .more(.chapters): activeChapterIndex.map { .chapter($0) }
        case .quality: pickerQualities.firstIndex(of: displayedStreamingQuality).map { .rung($0) }
        default: nil
        }
        let rows = menuRows(on: page)
        return current.flatMap { rows.firstIndex(of: $0) } ?? Self.optionCount(in: rows, on: page)
    }

    /// One step: a page returns to the row it was opened from, a menu closes.
    func stepBackInMenu() {
        let parent: (PlayerMenu.Page, PlayerMenuRow)? = switch menu?.page {
        case .style: (.subtitles, .style)
        case .secondSubtitle: (.style, .secondSubtitle)
        case .sound: (.audio, .sound)
        case .quality: (.more(.video), .quality)
        default: nil
        }
        if let (page, row) = parent {
            trackDropdown = .menu(PlayerMenu(page: page, row: menuRows(on: page).firstIndex(of: row) ?? 0))
        } else {
            closeMenu()
        }
    }

    private func closeMenu() {
        trackDropdown = .none
        scheduleControlsHide()
    }

    // MARK: - Moving

    /// Up and down. The tabs sit above the first row of More.
    /// Only a new press goes around, see `MenuLoop`. Under More the tabs belong to the ring, above the rows.
    func moveInMenu(by offset: Int, isNewPress: Bool = false) {
        guard var menu else { return }
        let count = menuRows(on: menu.page).count
        guard count > 0 else { return }
        var hasTabs = false
        if case .more = menu.page { hasTabs = true }
        if isNewPress, abs(offset) == 1, menu.row != nil || offset < 0 {
            let first = hasTabs ? 1 : 0
            let next = MenuLoop.next((menu.row ?? -1) + first, by: offset, count: count + first, isNewPress: true) - first
            menu.row = next < 0 ? nil : next
        } else if let row = menu.row {
            let next = row + offset
            if next < 0, hasTabs { menu.row = nil } else { menu.row = max(0, min(count - 1, next)) }
        } else if offset > 0 {
            menu.row = menuEntryRow(on: menu.page)
        }
        trackDropdown = .menu(menu)
    }

    /// Left and right: the value under the focus, the tabs, or into a page.
    func stepInMenu(by direction: Int) {
        guard let menu else { return }
        let rows = menuRows(on: menu.page)
        if let index = menu.row, rows.indices.contains(index) {
            let row = rows[index]
            if row.isValue { return change(row, by: direction) }
            if row.isLink {
                if direction > 0 { confirmMenuRow() }
                return
            }
            guard menu.page != .more(.video) else { return }
        }
        guard case .more(let tab) = menu.page, let at = menuTabs.firstIndex(of: tab) else { return }
        let next = max(0, min(menuTabs.count - 1, at + direction))
        trackDropdown = .menu(PlayerMenu(page: .more(menuTabs[next]), row: nil))
    }

    /// A held left or right moves the subtitle timing a whole second; the press itself was the first tenth.
    func holdInMenu(direction: Int) {
        guard let menu, let index = menu.row, menuRows.indices.contains(index), menuRows[index] == .timing else { return }
        stepSubtitleOffset(by: direction * 9)
    }

    /// Whether left or right still leads somewhere, so an arrow is drawn only where it does.
    func canChange(_ row: PlayerMenuRow, by step: Int) -> Bool {
        func fits<T: CaseIterable & Equatable>(_ value: T) -> Bool where T.AllCases == [T] {
            T.allCases.indices.contains((T.allCases.firstIndex(of: value) ?? 0) + step)
        }
        switch row {
        case .size: return fits(preferences.subtitleFontSize)
        case .color: return fits(preferences.subtitleColor)
        case .background: return fits(preferences.subtitleBackground)
        case .font: return fits(preferences.subtitleFont)
        case .weight: return fits(preferences.subtitleWeight)
        case .position: return fits(preferences.subtitleVerticalPosition)
        case .timing: return SubtitleOffset.stepped(itemSubtitleOffset, by: step) != itemSubtitleOffset
        case .zoom: return fits(pictureMode)
        case .speed: return Self.speedOptions.indices.contains(activeSpeedIndex + step)
        case .speakers: return fits(preferences.speakerLayout)
        case .dialogue: return fits(preferences.dialogueBoost)
        case .nightMode: return fits(preferences.nightMode)
        case .audioDelay:
            return AudioDelay.stepped(preferences.audioDelayMilliseconds, by: step) != preferences.audioDelayMilliseconds
        default: return false
        }
    }

    private func change(_ row: PlayerMenuRow, by steps: Int, wraps: Bool = false) {
        func moved<T: CaseIterable & Equatable>(_ value: T) -> T where T.AllCases == [T] {
            let all = T.allCases
            let next = (all.firstIndex(of: value) ?? 0) + steps
            return all[wraps ? (next + all.count) % all.count : max(0, min(all.count - 1, next))]
        }
        switch row {
        case .size: preferences.subtitleFontSize = moved(preferences.subtitleFontSize)
        case .color: preferences.subtitleColor = moved(preferences.subtitleColor)
        case .background: preferences.subtitleBackground = moved(preferences.subtitleBackground)
        case .font: preferences.subtitleFont = moved(preferences.subtitleFont)
        case .weight: preferences.subtitleWeight = moved(preferences.subtitleWeight)
        case .position: preferences.subtitleVerticalPosition = moved(preferences.subtitleVerticalPosition)
        case .timing: wraps ? setSubtitleOffset(0) : stepSubtitleOffset(by: steps)
        case .zoom: selectPictureMode(moved(pictureMode))
        case .speed:
            let count = Self.speedOptions.count, next = activeSpeedIndex + steps
            selectSpeed(index: wraps ? (next + count) % count : next)
        default:
            guard let setting = row.audioSetting else { return }
            wraps ? cycleAudioSetting(setting) : stepAudioSetting(setting, by: steps)
        }
    }

    // MARK: - Select

    func confirmMenuRow() {
        guard let menu, let index = menu.row, menuRows.indices.contains(index) else { return }
        let row = menuRows[index]
        switch row {
        // A pick stays on screen with its check mark, so the next one is one press away.
        case .subtitlesOff: selectSubtitleTrack(id: nil, userInitiated: true)
        case .subtitle(let stream): selectSubtitleTrack(id: stream, userInitiated: true)
        case .secondOff: selectSecondarySubtitleTrack(id: nil)
        case .second(let stream): selectSecondarySubtitleTrack(id: stream)
        case .style: openPage(.style)
        case .secondSubtitle: openPage(.secondSubtitle)
        case .sound: openPage(.sound)
        case .quality: openPage(.quality)
        case .searchOnline:
            trackDropdown = .none
            presentSubtitleSearch()
        case .audio(let id):
            // The new track restarts the sound, and the whole bar steps aside for that moment.
            selectAudioTrack(id: id, userInitiated: true)
            closeMenu()
        case .episode(let index):
            trackDropdown = .none
            Task { await selectEpisode(at: index) }
        case .chapter(let index):
            selectChapter(at: index)
            controlsFocus = .progressBar
            closeMenu()
        case .rung(let index):
            let quality = pickerQualities[index]
            closeMenu()
            selectStreamingQuality(quality)
        case .upscaling:
            closeMenu()
            toggleUpscaling()
        case .pip:
            closeMenu()
            requestPictureInPicture()
        case .startOver:
            controlsFocus = .progressBar
            closeMenu()
            restartFromBeginning()
        case .technical:
            closeMenu()
            showStatsOverlay = true
        default: change(row, by: 1, wraps: true)
        }
    }

    private func openPage(_ page: PlayerMenu.Page) {
        trackDropdown = .menu(PlayerMenu(page: page, row: menuEntryRow(on: page)))
    }

    /// The downloaded subtitle under the focus, which holding Select offers to delete.
    var deletableMenuSubtitle: Int? {
        guard let menu, menu.page == .subtitles, let index = menu.row, menuRows.indices.contains(index),
              case .subtitle(let stream) = menuRows[index],
              subtitleStreams.first(where: { $0.index == stream })?.isExternal == true else { return nil }
        return stream
    }
}
