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
            // Stays in place, unseen, under the filmstrip: building it again on Select would hold up
            // the seek it asks for.
            HStack(alignment: .bottom, spacing: 16) {
                PlayerBarTitle(lines: PlayerBarLines(item: viewModel.item, spoilerPolicy: viewModel.spoilerPolicy))
                Spacer(minLength: 40)

                // The focus is read in here only, so moving it redraws the buttons and nothing around them.
                PlayerBarScope { buttons }
            }
            .padding(.bottom, PlayerBarMetrics.titleGap)
            .opacity(viewModel.isSeekBrowsing ? 0 : 1)
            .accessibilityHidden(viewModel.isSeekBrowsing)

            PlayerBarTrack(viewModel: viewModel)
            PlayerBarTimes(viewModel: viewModel)
                .padding(.top, PlayerBarMetrics.timesGap)
        }
        .padding(.horizontal, PlayerBarMetrics.marginX)
        .padding(.bottom, PlayerBarMetrics.marginBottom)
        .animation(.easeInOut(duration: 0.2), value: viewModel.isSeekBrowsing)
    }
    #endif

    private static let scrubCardWidth: CGFloat = 320

    /// Live TV's preview card: its height at the fixed width from the frame's own (SAR-corrected)
    /// aspect, so a 4:3 picture stays 4:3. Clamped; degenerate frames use 16:9.
    static func previewImageHeight(for image: CGImage) -> CGFloat {
        guard image.width > 0, image.height > 0 else { return scrubCardWidth * 9 / 16 }
        let h = scrubCardWidth * CGFloat(image.height) / CGFloat(image.width)
        return min(max(h, scrubCardWidth * 9 / 21), scrubCardWidth)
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
            focus: viewModel.controlsFocus,
            isMenuOpen: viewModel.isDropdownOpen,
            light: viewModel.artworkLight,
            skipLabel: skipSegmentLabel ?? "",
            nextLabel: nextEpisodeLabel,
            countdown: nextEpisodeCountdownProgress
        )
        .equatable()
        .overlay(alignment: .bottomTrailing) {
            if viewModel.isDropdownOpen {
                PlayerMenuPanel(viewModel: viewModel, episodeImageURL: episodeImageURL)
                    .padding(.bottom, PlayerBarMetrics.button + PlayerBarMetrics.menuGap)
                    // There at once: a film leaves the interface 24 pictures a second, so even a quick
                    // fade in is three pictures late.
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(viewModel.isDropdownOpen ? nil : .easeOut(duration: 0.12), value: viewModel.isDropdownOpen)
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

#endif
