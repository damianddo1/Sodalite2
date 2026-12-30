#if os(tvOS)
import SwiftUI

/// The pieces of the Apple TV playback bar for films and episodes. Only the track and the times read
/// the playback clock, so a tick never redraws the title or the buttons beside them.
enum PlayerBarMetrics {
    static let marginX: CGFloat = 90
    static let marginBottom: CGFloat = 70
    static let trackRow: CGFloat = 30
    static let trackHeight: CGFloat = 12
    static let focusedTrackHeight: CGFloat = 22
    static let titleGap: CGFloat = 30
    static let timesGap: CGFloat = 12
}

/// "Season 2, Episode 4 · No Signal" over the show, or "2026 · 2h 14m" over the film.
struct PlayerBarLines: Equatable {
    let small: String?
    let title: String

    init(item: JellyfinItem, spoilerPolicy: SpoilerPolicy = .disabled) {
        var parts: [String] = []
        if let show = item.seriesName {
            title = show
            if let season = item.parentIndexNumber, let episode = item.indexNumber {
                parts.append(String(localized: "player.seasonEpisode \(season) \(episode)"))
            }
            if let name = spoilerPolicy.visibleTitle(of: item), !name.isEmpty { parts.append(name) }
        } else {
            title = spoilerPolicy.displayName(of: item)
            if let year = item.productionYear { parts.append(String(year)) }
            if let ticks = item.runTimeTicks, ticks > 0 { parts.append(ticks.ticksToDurationDisplay) }
        }
        small = parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
}

struct PlayerBarTitle: View {
    let item: JellyfinItem
    let spoilerPolicy: SpoilerPolicy

    var body: some View {
        let lines = PlayerBarLines(item: item, spoilerPolicy: spoilerPolicy)
        VStack(alignment: .leading, spacing: 6) {
            if let small = lines.small {
                Text(small)
                    .font(AppType.font(size: 28, weight: AppType.Weight.control))
                    .foregroundStyle(.white.opacity(0.72))
            }
            Text(lines.title)
                .font(AppType.font(size: 52, weight: 680))
                .tracking(-1.3)
                .foregroundStyle(.white)
        }
        .lineLimit(1)
        .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
    }
}

/// The slim glass timeline. White as it plays, Nexus orange only while thumbnails are browsed.
struct PlayerBarTrack: View {
    let viewModel: PlayerViewModel

    private var isActive: Bool { viewModel.isScrubbing || viewModel.controlsFocus == .progressBar }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = isActive ? PlayerBarMetrics.focusedTrackHeight : PlayerBarMetrics.trackHeight
            let browse = viewModel.seekBrowse
            let played = x(viewModel.displayedProgress, in: width)
            let duration = viewModel.scrubReferenceDuration

            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(isActive ? 0.17 : 0.12))
                Rectangle()
                    .fill(.white.opacity(0.16))
                    .frame(width: max(played, x(viewModel.bufferedProgress, in: width)))
                Rectangle()
                    .fill(fill(isBrowsing: browse != nil))
                    .frame(width: played)
                    .shadow(color: (browse == nil ? viewModel.artworkLight.one.color : Color.Theme.nexusOrange)
                        .opacity(isActive ? 0.75 : 0), radius: 13)
                if viewModel.preferences.showChapterMarks, duration > 0 {
                    ForEach(viewModel.chapters.indices.dropFirst(), id: \.self) { index in
                        let mark = viewModel.chapters[index].startSeconds / duration
                        if mark > 0, mark < 1 {
                            Rectangle().fill(.black.opacity(0.6)).frame(width: 4)
                                .offset(x: width * CGFloat(mark) - 2)
                        }
                    }
                }
                if let browse, duration > 0 {
                    Rectangle().fill(.white.opacity(0.85)).frame(width: 4)
                        .offset(x: x(Float(browse.originSeconds / duration), in: width) - 2)
                }
            }
            .frame(width: width, height: height, alignment: .leading)
            .clipShape(Capsule())
            .background { PlayerBarGlass() }
            .frame(height: geo.size.height)
            .animation(.smooth(duration: 0.22), value: isActive)
            .animation(.smooth(duration: 0.2), value: browse != nil)
        }
        .frame(height: PlayerBarMetrics.trackRow)
    }

    private func x(_ progress: Float, in width: CGFloat) -> CGFloat {
        max(0, min(width, width * CGFloat(progress)))
    }

    private func fill(isBrowsing: Bool) -> LinearGradient {
        let colors: [Color] = isBrowsing
            ? [Color.Theme.nexusOrange, Color.Theme.nexusAmber]
            : [.white.opacity(isActive ? 1 : 0.7), .white.opacity(isActive ? 1 : 0.7)]
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }
}

/// The track's glass, on its own so the clock's ticks leave it alone.
private struct PlayerBarGlass: View {
    var body: some View {
        Color.clear.appGlass(in: Capsule())
    }
}

/// Elapsed on the left; what is left and when it ends on the right. The strings change once a second.
struct PlayerBarTimes: View {
    let viewModel: PlayerViewModel

    var body: some View {
        HStack(spacing: 22) {
            Text(elapsed)
            Spacer()
            Text(remaining)
            PlayerEndTimeText(viewModel: viewModel)
                .foregroundStyle(.white.opacity(0.61))
        }
        .font(AppType.meta)
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(.white.opacity(0.85))
        .shadow(color: .black.opacity(0.45), radius: 6, y: 1)
    }

    private var elapsed: String {
        Self.unpadded(viewModel.isScrubbing ? viewModel.scrubTime : viewModel.currentTime)
    }

    private var remaining: String {
        guard viewModel.isScrubbing else { return Self.unpadded(viewModel.remainingTime) }
        let left = viewModel.scrubReferenceDuration * Double(1 - viewModel.scrubProgress)
        return "-" + left.clockDisplay()
    }

    /// "00:08" as "0:08", "-09:51" as "-9:51".
    static func unpadded(_ clock: String) -> String {
        let sign = clock.hasPrefix("-") ? "-" : ""
        let digits = clock.dropFirst(sign.count)
        return digits.count == 5 && digits.first == "0" ? sign + digits.dropFirst() : clock
    }
}
#endif
