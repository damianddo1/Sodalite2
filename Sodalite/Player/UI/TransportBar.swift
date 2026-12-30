#if !os(macOS)
// Player chrome for the UIKit host: it is display-only by construction, because
// PlayerHostController owns every press and moves a cursor through it. macOS has its own
// transport, whose controls handle their own clicks (Platforms/macOS/MacPlayerScreen.swift).
import SwiftUI
import AetherEngine
import AVFoundation
import UIKit

/// The Apple TV playback bar for films and episodes: title and buttons over one glass track, with the
/// times under it. `PlayerBar.swift` draws its pieces.
struct TransportBar: View {
    // The ~10 Hz clock values are read from the view model INSIDE this body (via the shims below) rather
    // than passed down as scalars, so the parent PlayerOverlayView body does not re-evaluate every tick
    // while the controls are visible; only this transport bar does. (perf: observation altitude)
    let viewModel: PlayerViewModel
    private var progress: Float { viewModel.displayedProgress }
    private var isScrubbing: Bool { viewModel.isScrubbing }
    private var scrubTime: String { viewModel.scrubTime }
    let controlsFocus: PlayerViewModel.ControlsFocus
    let isMenuOpen: Bool
    /// Label of the skippable segment (intro or recap) at the leftmost slot, nil when there is nothing
    /// to skip; the floating glass version is suppressed while the transport is open.
    let skipSegmentLabel: String?
    /// What the Next Episode button is called: a queue of films says Up Next.
    let nextEpisodeLabel: String
    /// Remaining fraction of the autoplay countdown, nil when none is running. The countdown does
    /// not stop when the transport opens, so it has to stay visible somewhere.
    let nextEpisodeCountdownProgress: Double?
    /// Resolves an episode row thumbnail URL; a closure so the view stays unaware of the service layer.
    let episodeImageURL: (JellyfinItem) -> URL?
    /// The buttons left to right: `PlayerViewModel.barFocusOrder`, which already holds every gate.
    let controlsOrder: [PlayerViewModel.ControlsFocus]
    /// Scrub-position preview frame; nil falls back to the time-only label.
    let previewImage: CGImage?
    /// The compositor-drawn preview (Dolby Vision Profile 5 / 10.0), set only while it holds the
    /// picture for the knob's position. Takes the image's place in the same card.
    var previewView: AetherScrubPreviewView? = nil

    var body: some View {
        #if os(tvOS)
        bar
        #else
        EmptyView()
        #endif
    }

    #if os(tvOS)
    private var bar: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                // Stays in place, unseen, behind the thumbnails: building it again on Select
                // would hold up the seek it asks for.
                HStack(alignment: .bottom, spacing: 16) {
                    PlayerBarTitle(lines: PlayerBarLines(item: viewModel.item, spoilerPolicy: viewModel.spoilerPolicy))
                    Spacer(minLength: 40)

                    buttons
                }
                .padding(.bottom, PlayerBarMetrics.titleGap)
                .opacity(viewModel.isSeekBrowsing ? 0 : 1)
                .accessibilityHidden(viewModel.isSeekBrowsing)
                if viewModel.isSeekBrowsing { PlayerBarScope { scrubPreviewArea } }
            }

            PlayerBarTrack(viewModel: viewModel)
            PlayerBarTimes(viewModel: viewModel)
                .padding(.top, PlayerBarMetrics.timesGap)
        }
        .padding(.horizontal, PlayerBarMetrics.marginX)
        .padding(.bottom, PlayerBarMetrics.marginBottom)
        .animation(.easeInOut(duration: 0.2), value: viewModel.isSeekBrowsing)
        // Quick, and fastest at the start: a film leaves the interface 24 pictures a second.
        .animation(.easeOut(duration: 0.13), value: controlsFocus)
        .animation(.easeOut(duration: 0.17), value: isMenuOpen)
    }
    #endif

    // MARK: - Scrub Preview

    private static let scrubCardWidth: CGFloat = 320

    /// The card's clock, and the gap above it.
    ///
    /// Sodalite#151 round 2: the row holds a clock and nothing else now that the readout draws below
    /// the track, so it is that clock's line rather than the tallest glyph that could stand beside
    /// it. Derived either way: the 34 pt it started as was this number with the second half guessed.
    static let cardClockSize: CGFloat = 22
    static let cardClockSpacing: CGFloat = 6
    static let cardClockRowHeight =
        ceil(UIFont.systemFont(ofSize: cardClockSize, weight: .semibold).lineHeight)

    /// The centred clock that stands in for the card whenever no frame has resolved for the position
    /// under the knob, which is a moment-to-moment answer and not a property of the library.
    static let centredClockSize: CGFloat = 56

    @ViewBuilder
    private var scrubPreviewArea: some View {
        if let previewImage {
            let imageHeight = Self.previewImageHeight(for: previewImage)
            let cardHeight = imageHeight + Self.cardClockSpacing + Self.cardClockRowHeight
            GeometryReader { geo in
                let width = geo.size.width
                let half = Self.scrubCardWidth / 2
                let knobX = max(0, min(width, width * CGFloat(progress)))
                let clampedX = max(half, min(width - half, knobX))
                scrubPreviewCard(imageHeight: imageHeight) {
                    Image(decorative: previewImage, scale: 1.0).resizable()
                }
                .position(x: clampedX, y: cardHeight / 2)
            }
            .frame(height: cardHeight)
            .padding(.bottom, 12)
            .transition(.opacity)
        } else if let previewView {
            let imageHeight = Self.scrubCardWidth * 9 / 16
            let cardHeight = imageHeight + Self.cardClockSpacing + Self.cardClockRowHeight
            GeometryReader { geo in
                let width = geo.size.width
                let half = Self.scrubCardWidth / 2
                let knobX = max(0, min(width, width * CGFloat(progress)))
                let clampedX = max(half, min(width - half, knobX))
                scrubPreviewCard(imageHeight: imageHeight) {
                    ScrubPreviewViewHost(view: previewView)
                }
                .position(x: clampedX, y: cardHeight / 2)
            }
            .frame(height: cardHeight)
            .padding(.bottom, 12)
            .transition(.opacity)
        } else {
            scrubClock(font: .system(size: Self.centredClockSize, weight: .medium))
                .transition(.opacity)
                .padding(.bottom, 16)
        }
    }

    /// Where the knob is pointing, in two sizes depending on whether a frame stands above it.
    ///
    /// Sodalite#151 round 2: no readout beside it any more. A clock that comes in two sizes, in two
    /// places, chosen by a thumbnail that may or may not have arrived yet, is a fine thing to be a
    /// clock and the wrong thing to hang a gesture's feedback on. That lives in `timeRow` now.
    private func scrubClock(font: Font) -> some View {
        Text(scrubTime)
            .font(font)
            .monospacedDigit()
            .foregroundStyle(.white)
            .fixedSize()
    }

    /// Preview height at the fixed card width from the frame's own (SAR-corrected) aspect, so a
    /// 4:3 DVD stays 4:3 instead of being stretched to 16:9. Clamped; degenerate frames use 16:9.
    static func previewImageHeight(for image: CGImage) -> CGFloat {
        guard image.width > 0, image.height > 0 else { return scrubCardWidth * 9 / 16 }
        let h = scrubCardWidth * CGFloat(image.height) / CGFloat(image.width)
        return min(max(h, scrubCardWidth * 9 / 21), scrubCardWidth)
    }

    private func scrubPreviewCard<Picture: View>(imageHeight: CGFloat,
                                                @ViewBuilder picture: () -> Picture) -> some View {
        VStack(spacing: Self.cardClockSpacing) {
            picture()
                .frame(width: Self.scrubCardWidth, height: imageHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.Theme.hairline, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.5), radius: 12, y: 4)

            let clockFont = Font.system(size: Self.cardClockSize, weight: .semibold)
            scrubClock(font: clockFont)
                .frame(height: Self.cardClockRowHeight)
        }
    }

    /// "1×" / "1.5×", deliberately not localized (× glyph + arabic digits are universal).
    static func speedLabel(for index: Int) -> String {
        let rate = PlayerViewModel.speedOptions[
            max(0, min(PlayerViewModel.speedOptions.count - 1, index))
        ]
        if rate == rate.rounded() {
            return "\(Int(rate))×"
        }
        // Strip trailing zeros (0.50 → 0.5)
        let s = String(format: "%.2f", rate)
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
        return "\(s)×"
    }

    static func isDefaultSpeed(_ index: Int) -> Bool {
        let rate = PlayerViewModel.speedOptions[
            max(0, min(PlayerViewModel.speedOptions.count - 1, index))
        ]
        return rate == 1.0
    }

    // MARK: - Buttons and their menu

    #if os(tvOS)
    /// The bar draws exactly the focus order, so nothing drawn is out of reach and nothing hidden is a stop.
    private var buttons: some View {
        PlayerBarButtonRow(
            order: controlsOrder,
            focus: controlsFocus,
            isMenuOpen: isMenuOpen,
            light: viewModel.artworkLight,
            skipLabel: skipSegmentLabel ?? "",
            nextLabel: nextEpisodeLabel,
            countdown: nextEpisodeCountdownProgress
        )
        .equatable()
        .overlay(alignment: .bottomTrailing) {
            if isMenuOpen {
                PlayerMenuPanel(viewModel: viewModel, episodeImageURL: episodeImageURL)
                    .padding(.bottom, PlayerBarMetrics.button + PlayerBarMetrics.menuGap)
                    // Out of the button it belongs to.
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
    }
    #endif
}

// MARK: - Transport Track Button Label

/// A track button's always-visible icon + width-animated text label (revealed when `showsLabel`).
/// Driven by an explicit `isFocused` flag, not `@Environment(\.isFocused)`, because transport-bar
/// focus lives in `PlayerViewModel.controlsFocus`, not the SwiftUI focus system.
// MARK: - Title Overlay

struct PlayerTitleOverlay: View {
    let item: JellyfinItem
    let spoilerPolicy: SpoilerPolicy

    var body: some View {
        let lines = PlayerTitleLines(item: item, spoilerPolicy: spoilerPolicy)
        VStack(alignment: .leading, spacing: 4) {
            Text(lines.header)
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .lineLimit(1)

            if let subtitle = lines.subtitle {
                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 80)
        .padding(.top, 60)
    }
}

// MARK: - Paused Glyph

/// Sodalite#93: in Live TV on tvOS the only thing on screen that says "paused" rather than "stalled".
/// Sits at the leading edge of the time row; films and episodes have `PauseMark` instead. The iOS touch controls carry their own
/// play/pause button in that same row and need no second glyph beside it.
struct PausedGlyph: View {
    var body: some View {
        Image(systemName: "pause.fill")
            .fontWeight(.medium)
            .foregroundStyle(.white.opacity(0.7))
            .transition(.opacity.combined(with: .scale(scale: 0.6)))
    }
}

#if os(tvOS)
/// Two short bars at the top left while a stored title is paused; dimmer once the controls are gone.
struct PauseMark: View {
    let isDimmed: Bool

    var body: some View {
        HStack(spacing: 9) {
            ForEach(0..<2, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 4).frame(width: 9, height: 32)
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.65), radius: 5, y: 1)
        .opacity(isDimmed ? 0.45 : 0.85)
        .padding(.leading, 90)
        .padding(.top, 72)
        .accessibilityElement()
        .accessibilityLabel(Text("downloads.state.paused"))
    }
}
#endif

/// Hosts the engine's compositor preview view inside the scrub card.
private struct ScrubPreviewViewHost: UIViewRepresentable {
    let view: AetherScrubPreviewView

    func makeUIView(context: Context) -> AetherScrubPreviewView {
        view.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: AetherScrubPreviewView, context: Context) {}
}

#endif
