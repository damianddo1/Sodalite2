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
    static let button: CGFloat = 78
    static let buttonGap: CGFloat = 20
    /// Around what acts at once, so it does not read as one more menu.
    static let actionGap: CGFloat = 50
    static let menuGap: CGFloat = 26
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
        // No shadow here or on the times: the dark fade behind them does that job, and every shadow
        // is another pass over the moving video.
        .lineLimit(1)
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
                // The glow past the played part, drawn: a real one is blurred again on every tick.
                LinearGradient(colors: [
                    (browse == nil ? viewModel.artworkLight.one.color : Color.Theme.nexusOrange).opacity(0.5), .clear,
                ], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 26)
                    .offset(x: played)
                    .opacity(isActive ? 1 : 0)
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

// MARK: - Buttons

/// Skip Intro and Next Episode when there is one, then the three menus. Display only: the host moves
/// the focus.
///
/// Two layers with the same layout: the glass as one group underneath, the icons on top. Inside the
/// group an icon is bent by the glass and does not follow when a piece grows.
struct PlayerBarButtonRow: View {
    let order: [PlayerViewModel.ControlsFocus]
    let focus: PlayerViewModel.ControlsFocus
    let isMenuOpen: Bool
    let light: ArtworkLight
    let skipLabel: String
    let nextLabel: String
    /// What is left of the autoplay countdown, which keeps running behind the bar.
    let countdown: Double?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        row { button in
            icon(button)
                .overlay { if focus == button { rim(button) } }
                .overlay(alignment: .bottom) {
                    if focus == button, button != .skipSegmentButton, !isMenuOpen { name(button) }
                }
        }
        .background {
            // No spacing: the pieces must never run into each other.
            GlassEffectContainer(spacing: 0) {
                row { button in icon(button).hidden().background { glass(button) } }
            }
            .accessibilityHidden(true)
        }
        .background {
            row { button in
                icon(button).hidden()
                    .background { if focus == button, button != .skipSegmentButton { glow(button) } }
            }
                .accessibilityHidden(true)
        }
        .fixedSize()
        .animation(.easeOut(duration: 0.25), value: order)
    }

    private func row(@ViewBuilder _ piece: @escaping (PlayerViewModel.ControlsFocus) -> some View) -> some View {
        HStack(spacing: PlayerBarMetrics.buttonGap) {
            ForEach(order, id: \.self) { button in
                piece(button)
                    .scaleEffect(focus == button ? (button == .skipSegmentButton ? 1.08 : 1.2) : 1)
                    .padding(.trailing, isAction(button) && button != order.last
                        ? PlayerBarMetrics.actionGap - PlayerBarMetrics.buttonGap : 0)
                    .transition(.opacity)
            }
        }
    }

    private func isAction(_ button: PlayerViewModel.ControlsFocus) -> Bool {
        button == .nextEpisodeButton || button == .skipSegmentButton
    }

    private func title(_ button: PlayerViewModel.ControlsFocus) -> String {
        switch button {
        case .skipSegmentButton: skipLabel
        case .nextEpisodeButton: nextLabel
        case .subtitleButton: String(localized: "player.subtitles", defaultValue: "Subtitles")
        case .audioButton: String(localized: "player.audio", defaultValue: "Audio")
        default: String(localized: "library.bar.more", defaultValue: "More")
        }
    }

    private func symbol(_ button: PlayerViewModel.ControlsFocus) -> String {
        switch button {
        case .skipSegmentButton, .nextEpisodeButton: "forward.end.fill"
        case .subtitleButton: "captions.bubble"
        case .audioButton: "waveform"
        default: "slider.horizontal.3"
        }
    }

    @ViewBuilder
    private func icon(_ button: PlayerViewModel.ControlsFocus) -> some View {
        if button == .skipSegmentButton {
            HStack(spacing: 12) {
                Image(systemName: symbol(button))
                Text(title(button))
            }
            .font(AppType.font(size: 28, weight: AppType.Weight.control))
            .foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 32)
            .frame(height: PlayerBarMetrics.button)
        } else {
            let ring = button == .nextEpisodeButton ? countdown : nil
            Image(systemName: symbol(button))
                .font(.system(size: ring == nil ? 34 : 26, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: PlayerBarMetrics.button, height: PlayerBarMetrics.button)
                .overlay {
                    if let ring {
                        Circle().trim(from: 0, to: ring)
                            .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(6)
                            .animation(.linear(duration: 1), value: ring)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(Text(title(button)))
        }
    }

    /// Above the focused round button; Skip Intro says its own name.
    private func name(_ button: PlayerViewModel.ControlsFocus) -> some View {
        Text(title(button))
            .font(AppType.font(size: 20, weight: AppType.Weight.control))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.8), radius: 5, y: 2)
            .fixedSize()
            .padding(.bottom, PlayerBarMetrics.button + 12)
            .transition(.opacity)
            .accessibilityHidden(true)
    }

    /// Apple's clear glass, brighter with the focus.
    @ViewBuilder
    private func glass(_ button: PlayerViewModel.ControlsFocus) -> some View {
        let isFocused = focus == button
        if reduceTransparency {
            Capsule().fill(Color(white: isFocused ? 0.42 : 0.16))
        } else {
            Color.clear.glassEffect(
                .clear.interactive().tint(isFocused ? .white.opacity(0.30) : .black.opacity(0.10)), in: Capsule())
        }
    }

    private func rim(_ button: PlayerViewModel.ControlsFocus) -> some View {
        Capsule()
            .fill(LinearGradient(stops: [
                .init(color: .white.opacity(0.34), location: 0),
                .init(color: .white.opacity(0.04), location: 0.45),
                .init(color: .white.opacity(0.20), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing))
            .strokeBorder(LinearGradient(stops: [
                .init(color: .white.opacity(0.95), location: 0),
                .init(color: .white.opacity(0.35), location: 0.45),
                .init(color: .white.opacity(0.75), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5)
            .blendMode(.plusLighter)
            .transition(.opacity)
    }

    /// Drawn, not blurred: a real blur would be worked out again as the button grows. Empty in the
    /// middle, or the glass would show it and turn into a colored disc.
    private func glow(_ button: PlayerViewModel.ControlsFocus) -> some View {
        EllipticalGradient(stops: [
            .init(color: .clear, location: 0.50),
            .init(color: light.one.color.opacity(0.60), location: 0.56),
            .init(color: light.one.color.opacity(0.18), location: 0.76),
            .init(color: .clear, location: 1),
        ])
        .padding(-32)
        .opacity(0.8)
        .transition(.opacity)
    }
}
#endif
