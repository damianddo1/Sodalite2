#if !os(macOS)
import AetherEngine
import SwiftUI

/// What the player's menus say, for Apple TV's panel and the iPhone's alike.
enum PlayerMenuText {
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

    static func title(_ tab: PlayerMenu.Tab) -> String {
        switch tab {
        case .episodes: String(localized: "player.episodes", defaultValue: "Episodes")
        case .chapters: String(localized: "player.chapters", defaultValue: "Chapters")
        case .video: String(localized: "detail.tech.video", defaultValue: "Video")
        case .info: String(localized: "player.menu.info", defaultValue: "Info")
        }
    }
}

/// The words of one row.
@MainActor
struct PlayerMenuRowText {
    var title = ""
    var detail: String?
    var value: String?
    /// nil where nothing can be picked.
    var isPicked: Bool?

    /// `offersDelete` says how a downloaded subtitle is deleted instead of what it is.
    init(_ row: PlayerMenuRow, on page: PlayerMenu.Page, viewModel: PlayerViewModel, offersDelete: Bool = false) {
        self = Self.words(row, on: page, viewModel: viewModel, offersDelete: offersDelete)
    }

    init(title: String = "", value: String? = nil) {
        self.title = title
        self.value = value
    }

    private static func words(_ row: PlayerMenuRow, on page: PlayerMenu.Page, viewModel: PlayerViewModel,
                              offersDelete: Bool) -> Self {
        var words = Self()
        fill(&words, row, on: page, viewModel: viewModel, offersDelete: offersDelete)
        return words
    }

    private static func fill(_ words: inout Self, _ row: PlayerMenuRow, on page: PlayerMenu.Page,
                             viewModel: PlayerViewModel, offersDelete: Bool) {
        let prefs = viewModel.preferences
        func key(_ key: String) -> String { String(localized: String.LocalizationValue(key)) }
        func pick(_ name: String, _ detail: String?, _ isOn: Bool) {
            words.title = name; words.detail = detail; words.isPicked = isOn
        }
        func value(_ name: String, _ value: String) { words.title = name; words.value = value }
        func subtitle(_ index: Int, isOn: Bool) {
            guard let stream = viewModel.subtitleStreams.first(where: { $0.index == index }) else { return }
            let parts = TrackDisplayFormatter.subtitleParts(for: stream)
            let hint = offersDelete && stream.isExternal == true && page == .subtitles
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
        case .style: words.title = PlayerMenuText.title(.style)
        case .sound: words.title = PlayerMenuText.title(.sound)
        case .searchOnline: words.title = key("player.subtitle.searchOnline")
        case .secondSubtitle:
            let stream = viewModel.subtitleStreams.first { $0.index == viewModel.activeSecondarySubtitleIndex }
            value(PlayerMenuText.title(.secondSubtitle),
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
        case .quality: value(PlayerMenuText.title(.quality), viewModel.displayedStreamingQuality.shortLabel)
        case .speed:
            value(String(localized: "player.menu.speed", defaultValue: "Speed"),
                  TransportBar.speedLabel(for: viewModel.activeSpeedIndex))
        case .zoom:
            value(String(localized: "player.menu.zoom", defaultValue: "Zoom"), key(viewModel.pictureMode.titleKey))
        case .upscaling:
            value(String(localized: "player.menu.upscaling", defaultValue: "Upscaling"),
                  key(viewModel.upscaleToggleState == .off ? "common.off" : "common.on"))
        case .pip: words.title = key("player.pip")
        case .startOver: words.title = key("pick.startOver")
        case .technical: words.title = key("detail.techInfo")
        case .episode, .chapter: break
        }
    }
}

/// The words of an episode or a chapter.
@MainActor
struct PlayerMenuPictureText {
    let title: String
    let detail: String
    var progress: Double?
    var isPlaying = false

    init?(_ row: PlayerMenuRow, viewModel: PlayerViewModel) {
        switch row {
        case .episode(let index) where viewModel.seasonEpisodes.indices.contains(index):
            let episode = viewModel.seasonEpisodes[index]
            isPlaying = episode.id == viewModel.item.id
            title = Self.title(episode, viewModel.spoilerPolicy)
            detail = isPlaying ? String(localized: "player.menu.playingNow", defaultValue: "Playing now")
                : episode.runTimeTicks.flatMap { $0 > 0 ? $0.ticksToDurationDisplay : nil } ?? ""
            progress = isPlaying ? Double(viewModel.progress)
                : episode.userData?.played == true ? 1 : episode.userData?.playedPercentage.map { $0 / 100 }
        case .chapter(let index) where viewModel.chapters.indices.contains(index):
            let chapter = viewModel.chapters[index]
            title = chapter.name.flatMap { $0.isEmpty ? nil : $0 }
                ?? String(localized: "player.chapter.fallback", defaultValue: "Chapter \(index + 1)")
            detail = chapter.startSeconds.clockDisplay()
        default: return nil
        }
    }

    private static func title(_ episode: JellyfinItem, _ policy: SpoilerPolicy) -> String {
        let name = policy.visibleTitle(of: episode).flatMap { $0.isEmpty ? nil : $0 }
        guard let number = episode.indexNumber else { return name ?? policy.displayName(of: episode) }
        return name.map { "\(number). \($0)" } ?? policy.displayName(of: episode)
    }
}

/// The picture of an episode or a chapter, filling what it is given.
struct PlayerMenuPicture: View {
    let viewModel: PlayerViewModel
    let row: PlayerMenuRow
    let episodeImageURL: (JellyfinItem) -> URL?

    var body: some View {
        switch row {
        case .episode(let index) where viewModel.seasonEpisodes.indices.contains(index):
            AsyncCachedImage(url: episodeImageURL(viewModel.seasonEpisodes[index])) {
                $0.resizable().aspectRatio(contentMode: .fill)
            } placeholder: { Color.white.opacity(0.08) }
        case .chapter(let index):
            PlayerMenuChapterImage(index: index) { await viewModel.chapterThumbnail(forIndex: $0) }
        default: Color.white.opacity(0.08)
        }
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
#endif
