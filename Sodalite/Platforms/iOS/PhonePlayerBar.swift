import SwiftUI

/// The iPhone's playback bar. Only the track and the times read the playback clock, so a tick never redraws
/// the title or the buttons beside them.
struct PhonePlayerBar: View {
    let viewModel: PlayerViewModel

    static let touchHeight: CGFloat = 44
    private static let height: CGFloat = 8
    private static let draggedHeight: CGFloat = 18

    var body: some View {
        let isBrowsing = viewModel.isSeekBrowsing
        GeometryReader { geo in
            let width = geo.size.width
            let height = isBrowsing ? Self.draggedHeight : Self.height
            let played = x(viewModel.displayedProgress, in: width)
            let duration = viewModel.scrubReferenceDuration
            ZStack(alignment: .leading) {
                Rectangle().fill(.white.opacity(0.2))
                Rectangle().fill(.white.opacity(0.16))
                    .frame(width: max(played, x(viewModel.bufferedProgress, in: width)))
                Rectangle()
                    .fill(LinearGradient(
                        colors: isBrowsing ? [Color(red: 1, green: 0.416, blue: 0.075), Color(red: 1, green: 0.627, blue: 0.18)]
                            : [.white.opacity(0.8), .white.opacity(0.8)],
                        startPoint: .leading, endPoint: .trailing))
                    .frame(width: played)
                if viewModel.preferences.showChapterMarks, duration > 0 {
                    ForEach(viewModel.chapters.indices.dropFirst(), id: \.self) { index in
                        let mark = viewModel.chapters[index].startSeconds / duration
                        if mark > 0, mark < 1 {
                            Rectangle().fill(.black.opacity(0.6)).frame(width: 2).offset(x: width * CGFloat(mark) - 1)
                        }
                    }
                }
                // Where the film still is, to find the way back.
                if let browse = viewModel.seekBrowse, duration > 0 {
                    Rectangle().fill(.white.opacity(0.9)).frame(width: 3)
                        .offset(x: x(Float(browse.originSeconds / duration), in: width) - 1.5)
                }
            }
            .frame(width: width, height: height, alignment: .leading)
            .clipShape(Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
            .frame(height: geo.size.height)
            .animation(.smooth(duration: 0.2), value: isBrowsing)
            .allowsHitTesting(false)
        }
        .frame(height: Self.touchHeight)
        .background { PhoneTouchGround(ground: .bar) }
        .accessibilityElement()
        .accessibilityLabel(Text("player.phone.position"))
        .accessibilityValue(Text(verbatim: PlayerClockDigits.unpadded(viewModel.currentTime)))
        .accessibilityAdjustableAction { direction in
            viewModel.seekJumpByConfiguredInterval(direction: direction == .increment ? 1 : -1)
        }
    }

    private func x(_ progress: Float, in width: CGFloat) -> CGFloat {
        max(0, min(width, width * CGFloat(progress)))
    }
}

/// Elapsed on the left; what is left and when it ends on the right.
struct PhonePlayerTimes: View {
    let viewModel: PlayerViewModel

    var body: some View {
        let isBrowsing = viewModel.isSeekBrowsing
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: elapsed)
                .font(AppType.font(size: isBrowsing ? 18 : 13, weight: isBrowsing ? 680 : 560))
                .foregroundStyle(.white)
                // Its line stays as tall as it was, or the bar would move under the finger.
                .fixedSize()
                .frame(height: 16)
            Spacer(minLength: 0)
            Text(verbatim: remaining)
            PlayerEndTimeText(viewModel: viewModel).opacity(0.72 / 0.88)
        }
        .font(AppType.font(size: 13, weight: 560))
        .monospacedDigit()
        .lineLimit(1)
        .foregroundStyle(.white.opacity(0.88))
        .allowsHitTesting(false)
    }

    private var elapsed: String {
        PlayerClockDigits.unpadded(viewModel.isScrubbing ? viewModel.scrubTime : viewModel.currentTime)
    }

    private var remaining: String {
        let text = viewModel.isScrubbing
            ? "-" + (viewModel.scrubReferenceDuration * Double(1 - viewModel.scrubProgress)).clockDisplay()
            : viewModel.remainingTime
        return PlayerClockDigits.unpadded(text).replacing("-", with: "\u{2212}")
    }
}

/// The strip of moments over the film while the bar is dragged.
struct PhoneFilmstrip: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout
    /// The bar's lower edge.
    let barBottom: CGFloat

    var body: some View {
        let size = layout.thumbnail
        Filmstrip(viewModel: viewModel, style: FilmstripStyle(
            box: size, gap: 10, centerX: layout.size.width / 2, bottom: barBottom - 52, corner: 11, ring: 2.5,
            glow: 14, alignsTops: true, dim: layout.isWide ? 0.8 : 0), step: PhoneTouchNumbers.barStep)
    }
}
