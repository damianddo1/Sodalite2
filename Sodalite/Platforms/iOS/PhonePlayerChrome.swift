import SwiftUI

/// The controls of the iPhone's player. Sideways they lie over the picture and leave it alone when they go;
/// upright, tall and half folded they stand under it and only grow dim.
///
/// Mounted at the window's own size and position by `PhonePlayerStage`. Nothing in here may ask SwiftUI for a
/// safe area: inside AVKit it is wrong for seconds at a time (Sodalite#15), so the layout carries UIKit's.
struct PhonePlayerChrome: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var barBottom: CGFloat = 0

    /// Everything but the bar steps aside for the thumbnails.
    private var isBrowsing: Bool { viewModel.isSeekBrowsing }
    /// Something else has the screen.
    private var isCleared: Bool {
        viewModel.isHoldingFast || viewModel.isDropdownOpen || viewModel.isNextUpVisible || viewModel.isLoading
    }
    private var isShown: Bool { viewModel.showControls && !isCleared }
    private var strength: Double { isCleared ? 0 : isShown || layout.isWide ? (isShown ? 1 : 0) : 0.42 }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if layout.isWide { shade }
            PhoneFilmstrip(viewModel: viewModel, layout: layout, barBottom: barBottom)
            if layout.isWide {
                playButton.position(x: layout.size.width / 2, y: layout.size.height / 2)
                    .modifier(Fades(isShown: isShown && !isBrowsing))
            }
            controls
                .frame(width: layout.controls.width, height: layout.controls.height,
                       alignment: layout.isWide ? .bottom : .top)
                .offset(x: layout.controls.minX, y: layout.controls.minY + (layout.isWide && strength == 0 && !reduceMotion ? 16 : 0))
                .opacity(strength)
                .allowsHitTesting(strength > 0)
            // While the film waits, closing it is all there is to do.
            topBar.modifier(Fades(isShown: (isShown && !isBrowsing) || viewModel.isLoading))
            PhonePauseMark(viewModel: viewModel, layout: layout)
            PhoneSkipMark(viewModel: viewModel, layout: layout)
            PhoneSpeedMark(viewModel: viewModel, layout: layout)
            skipIntro
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        .animation(.easeOut(duration: 0.25), value: strength)
        .animation(.easeOut(duration: 0.2), value: isBrowsing)
    }

    static let space = "phonePlayer"

    private var shade: some View {
        LinearGradient(stops: [
            .init(color: .black.opacity(0.42), location: 0), .init(color: .clear, location: 0.24),
            .init(color: .clear, location: 0.46), .init(color: .black.opacity(0.78), location: 1),
        ], startPoint: .top, endPoint: .bottom)
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(false)
    }

    // MARK: - Close, picture in picture, Fit and Fill, AirPlay

    private var topBar: some View {
        HStack(spacing: 11) {
            // Closing takes this very view away, so it waits until the touch is over.
            PhonePlayerButton(label: "player.phone.close", size: layout.topButton) {
                DispatchQueue.main.async { onDismiss() }
            } icon: { Image(systemName: "xmark").font(.system(size: layout.topButton * 0.39, weight: .semibold)) }
            if !viewModel.isLoading { pictureButtons }
            Spacer(minLength: 0)
            if !viewModel.isLoading, viewModel.preferences.playerControls.isVisible(.airPlay, in: .topBar) {
                AirPlayRouteButton(tint: .white)
                    .frame(width: layout.topButton, height: layout.topButton)
                    .background { PhonePlayerGlass(shape: Circle()) }
                    .accessibilityLabel(Text("playerControls.control.airPlay"))
            }
        }
        .padding(.leading, layout.topLeading)
        .padding(.trailing, layout.topTrailing)
        .padding(.top, layout.top)
        .frame(width: layout.size.width)
    }

    @ViewBuilder
    private var pictureButtons: some View {
        if viewModel.isPiPAvailable, viewModel.preferences.playerControls.isVisible(.pip, in: .transport) {
            PhonePlayerButton(label: "player.pip", size: layout.topButton) {
                DispatchQueue.main.async { viewModel.requestPictureInPicture() }
            } icon: { Image(systemName: "pip.enter").font(.system(size: layout.topButton * 0.39, weight: .semibold)) }
                .disabled(!viewModel.isPiPPossible)
                .opacity(viewModel.isPiPPossible ? 1 : 0.45)
        }
        if layout.allowsFill, viewModel.preferences.playerControls.isVisible(.picture, in: .transport) {
            let fills = viewModel.pictureMode == .fill
            PhonePlayerButton(label: fills ? "player.phone.fit" : "player.phone.fill", size: layout.topButton) {
                viewModel.selectPictureMode(fills ? .original : .fill)
                viewModel.showControlsTemporarily()
            } icon: {
                Image(systemName: fills ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: layout.topButton * 0.36, weight: .semibold))
            }
        }
    }

    // MARK: - Title, bar, times and buttons

    @ViewBuilder
    private var controls: some View {
        let hides = isBrowsing ? 0.0 : 1.0
        if layout.isWide {
            VStack(spacing: 0) {
                HStack(alignment: .bottom, spacing: 20) {
                    title.frame(maxWidth: .infinity, alignment: .leading)
                    buttons(gap: 11)
                }
                .opacity(hides)
                .allowsHitTesting(!isBrowsing)
                bar.padding(.top, 6)
                PhonePlayerTimes(viewModel: viewModel)
            }
        } else {
            VStack(spacing: 0) {
                title.frame(maxWidth: .infinity, alignment: .leading).opacity(hides)
                HStack(spacing: 34) {
                    skipButton(-1)
                    playButton
                    skipButton(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(hides)
                .allowsHitTesting(!isBrowsing)
                bar
                PhonePlayerTimes(viewModel: viewModel)
                buttons(gap: 18).padding(.top, 14)
                    .opacity(hides)
                    .allowsHitTesting(!isBrowsing)
            }
        }
    }

    private var bar: some View {
        PhonePlayerBar(viewModel: viewModel)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).maxY } action: { bottom in
                // The box slides a little as it comes and goes, and the strip must not follow that.
                barBottom = bottom
            }
    }

    private var title: some View {
        let lines = PhonePlayerLines(item: viewModel.item, spoilerPolicy: viewModel.spoilerPolicy)
        return VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: lines.title)
                .font(AppType.font(size: layout.titleSize, weight: 680))
                .tracking(-0.02 * layout.titleSize)
            if let detail = lines.detail {
                Text(verbatim: detail).font(AppType.font(size: 14, weight: 540)).opacity(0.8)
            }
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }

    private var playButton: some View {
        PhonePlayerButton(label: viewModel.isPlaying ? "player.phone.pause" : "player.phone.play", size: layout.playButton) {
            viewModel.togglePlayPause(raisesControls: true)
        } icon: {
            // The mark follows what is asked for, not the moment the film needs to stop.
            Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: layout.playButton * 0.41, weight: .medium))
                .contentTransition(.identity)
        }
    }

    private func skipButton(_ direction: Int) -> some View {
        let seconds = viewModel.preferences.skipSeconds(direction: direction)
        return PhonePlayerButton(label: direction < 0 ? "player.phone.back \(seconds)" : "player.phone.forward \(seconds)",
                                 size: layout.roundButton) {
            viewModel.seekJumpByConfiguredInterval(direction: direction)
            viewModel.showControls = true
        } icon: {
            Image(systemName: SkipGlyph.name(seconds: seconds, direction: direction))
                .font(.system(size: layout.roundButton * 0.46, weight: .medium))
        }
    }

    private func buttons(gap: CGFloat) -> some View {
        // The same buttons as on Apple TV, for the same reasons.
        let order = viewModel.barFocusOrder
        return HStack(spacing: gap) {
            if order.contains(.nextEpisodeButton) {
                PhonePlayerButton(label: "player.nextEpisode", size: layout.roundButton) {
                    Task { await viewModel.playNextEpisode() }
                } icon: { Image(systemName: "forward.end.fill").font(.system(size: layout.roundButton * 0.38, weight: .medium)) }
                    .padding(.trailing, 8)
            }
            if order.contains(.subtitleButton) { menuButton("player.subtitles", "captions.bubble", focus: .subtitleButton) }
            if order.contains(.audioButton) { menuButton("player.audio", "waveform", focus: .audioButton) }
            if order.contains(.moreButton) { menuButton("library.bar.more", "slider.horizontal.3", focus: .moreButton) }
        }
    }

    private func menuButton(_ label: LocalizedStringKey, _ symbol: String, focus: PlayerViewModel.ControlsFocus) -> some View {
        PhonePlayerButton(label: label, size: layout.roundButton) {
            viewModel.showControls = true
            viewModel.activateControl(focus)
        } icon: { Image(systemName: symbol).font(.system(size: layout.roundButton * 0.42, weight: .medium)) }
    }

    // MARK: - Skip Intro

    @ViewBuilder
    private var skipIntro: some View {
        if let segment = viewModel.activeSkipSegment, !isCleared, !isBrowsing, !viewModel.showNextEpisodeOverlay {
            let picture = layout.picture(fills: viewModel.pictureMode == .fill && layout.allowsFill)
            let right = layout.isWide ? layout.size.width - layout.controls.maxX : 16
            let bottom = layout.isWide
                ? layout.size.height - layout.controls.maxY + (isShown ? 140 : 12) : layout.size.height - picture.maxY + 14
            PhonePlayerCapsule(title: segment.kind.buttonLabel, symbol: "forward.end.fill") { viewModel.skipActiveSegment() }
                .padding(.trailing, right)
                .padding(.bottom, bottom)
                .frame(width: layout.size.width, height: layout.size.height, alignment: .bottomTrailing)
                .transition(.opacity)
        }
    }

    private struct Fades: ViewModifier {
        let isShown: Bool
        func body(content: Content) -> some View { content.opacity(isShown ? 1 : 0).allowsHitTesting(isShown) }
    }
}

/// "S1, E4 · No Signal" under the show, or "2026 · 2h 14m" under the film.
struct PhonePlayerLines: Equatable {
    let title: String
    let detail: String?

    init(item: JellyfinItem, spoilerPolicy: SpoilerPolicy = .disabled) {
        let lines = PlayerTitleLines(item: item, spoilerPolicy: spoilerPolicy)
        title = lines.header
        guard item.seriesName == nil else { detail = lines.subtitle; return }
        let length = item.runTimeTicks.flatMap { $0 > 0 ? $0.ticksToDurationDisplay : nil }
        let parts = [lines.subtitle, length].compactMap(\.self)
        detail = parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

// MARK: - Marks

/// All a pause shows over the picture.
private struct PhonePauseMark: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout

    var body: some View {
        let isShown = viewModel.isHeldPaused && !viewModel.isSeekBrowsing && !viewModel.isNextUpVisible
            && !viewModel.isLoading && !viewModel.showControls && !viewModel.isDropdownOpen
        HStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { _ in RoundedRectangle(cornerRadius: 2).frame(width: 5, height: 18) }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.65), radius: 4, y: 1)
        .opacity(isShown ? 0.6 : 0)
        .animation(.easeInOut(duration: 0.3), value: isShown)
        .padding(.leading, layout.topLeading + 4)
        .padding(.top, layout.isWide || layout.mode == .folded ? layout.top + 6 : layout.picture(fills: false).minY + 14)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("downloads.state.paused"))
        .accessibilityHidden(!isShown)
    }
}

private struct PhoneSkipMark: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout

    var body: some View {
        let picture = layout.picture(fills: viewModel.pictureMode == .fill && layout.allowsFill)
        let mark = viewModel.skipMark
        SkipMarkSides(mark: mark) { badge, direction in
            badge
                .scaleEffect((layout.isSmall ? 64 : 76) / 136)
                .position(x: picture.minX + picture.width * (direction < 0 ? 0.16 : 0.84), y: picture.midY)
        }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// "2×" while a finger holds the picture, or the chosen speed while nothing else says it.
private struct PhoneSpeedMark: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout

    var body: some View {
        let isChosen = viewModel.activeSpeedIndex != PlayerViewModel.speedOptions.firstIndex(of: 1)
        let holds = viewModel.isHoldingFast
        // Volume and brightness have this place while they change.
        let isShown = viewModel.hudKind?.isLevel != true && (holds || isChosen && !viewModel.showControls && !viewModel.isDropdownOpen && !viewModel.isNextUpVisible)
        HStack(spacing: 6) {
            Text(verbatim: holds ? "2×" : TransportBar.speedLabel(for: viewModel.activeSpeedIndex)).monospacedDigit()
            if holds { Image(systemName: "forward.fill").font(.system(size: 12)) }
        }
        .font(AppType.font(size: 15, weight: 640))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .frame(height: layout.isSmall ? 29 : 34)
        .background { PhonePlayerGlass(shape: Capsule()) }
        .opacity(isShown ? 1 : 0)
        .animation(.easeOut(duration: 0.15), value: isShown)
        .padding(.top, layout.isWide || layout.mode == .folded ? layout.top + 5 : layout.picture(fills: false).minY + 14)
        .frame(width: layout.size.width)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The volume while a swipe or the phone's own buttons change it, or the brightness, like Apple's volume bar.
/// One place for both, so there is never more than one. Live glass, so it exists only while it shows.
struct PhoneLevelBar: View {
    let viewModel: PlayerViewModel

    var body: some View {
        let isShown = viewModel.hudKind?.isLevel == true
        let isVolume = viewModel.lastHudKind == .volume
        let level = min(max(viewModel.hudLevel, 0), 1)
        ZStack {
            if isShown {
                HStack(spacing: 11) {
                    Image(systemName: !isVolume ? "sun.max.fill" : level <= 0.001 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                          variableValue: isVolume ? level : nil)
                        .font(.system(size: 14, weight: .semibold))
                        .contentTransition(.identity)
                        .frame(width: 22)
                    GeometryReader { space in
                        Capsule().fill(.white.opacity(0.28))
                            .overlay(alignment: .leading) { Rectangle().fill(.white).frame(width: space.size.width * level) }
                            .clipShape(Capsule())
                    }
                    .frame(height: 5)
                    .animation(.easeOut(duration: 0.1), value: level)
                }
                .foregroundStyle(.white)
                .padding(.leading, 13)
                .padding(.trailing, 17)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .modifier(AppGlass(shape: Capsule(), shade: 0.1, isFrosted: true))
                .environment(\.colorScheme, .dark)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.2), value: isShown)
        .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// Glass, drawn: live glass over a film costs it frames.
struct PhonePlayerGlass<S: InsettableShape>: View {
    let shape: S

    var body: some View {
        shape.fill(.black.opacity(0.26))
            .overlay { shape.fill(.white.opacity(0.11)) }
            .overlay {
                shape.strokeBorder(LinearGradient(stops: [
                    .init(color: .white.opacity(0.30), location: 0), .init(color: .white.opacity(0.09), location: 0.45),
                    .init(color: .white.opacity(0.14), location: 1),
                ], startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
    }
}

struct PhonePlayerButton<Icon: View>: View {
    let label: LocalizedStringKey
    let size: CGFloat
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @Environment(\.phoneTouches) private var touches

    var body: some View {
        Button {
            // One of two fingers: that was play or pause, and nothing else.
            if touches?.isMuted != true { action() }
        } label: {
            icon
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background { PhonePlayerGlass(shape: Circle()) }
                .padding(max(0, (PhoneMetrics.touch - size) / 2))
                .contentShape(Circle())
        }
        .buttonStyle(PhonePlayerPress())
        .padding(-max(0, (PhoneMetrics.touch - size) / 2))
        .accessibilityLabel(Text(label))
    }
}

struct PhonePlayerCapsule: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.phoneTouches) private var touches

    var body: some View {
        Button { if touches?.isMuted != true { action() } } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium))
                Text(verbatim: title).font(AppType.font(size: 15, weight: 600))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 44)
            .background { PhonePlayerGlass(shape: Capsule()) }
            .contentShape(Capsule())
        }
        .buttonStyle(PhonePlayerPress())
    }
}

struct PhonePlayerPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padPointer()
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
