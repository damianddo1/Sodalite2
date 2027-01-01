import SwiftUI

// What takes the place of the controls on the iPhone: the next episode, waiting, and a film that stopped.

/// The next episode, with the running one small in a corner. The host moves the video; this leaves a hole
/// for it in the picture behind the words.
struct PhoneNextUp: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout
    let lines: NextUpLines
    /// "S1, E5", shorter than the line on the TV.
    let place: String?
    let label: String
    let pictures: [URL]
    let logo: URL?

    private var isStacked: Bool { !layout.isWide }

    var body: some View {
        ZStack(alignment: .topLeading) {
            backdrop
            words
                .frame(width: layout.nextUpText.width, height: layout.nextUpText.height, alignment: .bottomLeading)
                .offset(x: layout.nextUpText.minX, y: layout.nextUpText.minY)
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .topLeading)
    }

    private var backdrop: some View {
        let hole = layout.nextUpPicture
        let height = layout.fold?.videoArea.height ?? layout.size.height
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return ZStack(alignment: .topLeading) {
            Color.black
            Color(red: 0.05, green: 0.05, blue: 0.06)
                .overlay {
                    AsyncCachedImage(url: pictures.first, fallbackURL: pictures.dropFirst().first) {
                        $0.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: { Color.clear }
                }
                .overlay { if layout.fold == nil { fades } }
                .frame(width: layout.size.width, height: height)
                .clipped()
            shape.fill(.black).frame(width: hole.width, height: hole.height)
                .shadow(color: .black.opacity(0.6), radius: 22, y: 12)
                .offset(x: hole.minX, y: hole.minY)
            shape.blendMode(.destinationOut).frame(width: hole.width, height: hole.height)
                .offset(x: hole.minX, y: hole.minY)
            shape.inset(by: -1.25).stroke(.white.opacity(0.86), lineWidth: 2.5)
                .frame(width: hole.width, height: hole.height)
                .offset(x: hole.minX, y: hole.minY)
        }
        .compositingGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var fades: some View {
        ZStack {
            if layout.isWide {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0.93), location: 0.03), .init(color: .black.opacity(0.62), location: 0.36),
                    .init(color: .clear, location: 0.85),
                ], startPoint: .bottomLeading, endPoint: UnitPoint(x: 0.9, y: 0.35))
            }
            LinearGradient(stops: [
                .init(color: .black.opacity(layout.isWide ? 0.6 : 0.92), location: 0),
                .init(color: .black.opacity(layout.isWide ? 0.25 : 0.74), location: layout.isWide ? 0.25 : 0.38),
                .init(color: .clear, location: layout.isWide ? 0.5 : 0.95),
            ], startPoint: .bottom, endPoint: .top)
        }
    }

    // MARK: - Words and buttons

    private var words: some View {
        let isLarge = layout.mode == .openWide || layout.mode == .folded || layout.mode == .padWide || layout.mode == .padTall
        return VStack(alignment: .leading, spacing: 0) {
            Group {
                mark(isLarge: isLarge)
                let line = [place, lines.facts].compactMap(\.self).joined(separator: " · ")
                    .replacingOccurrences(of: "  ·  ", with: " · ")
                if !line.isEmpty {
                    Text(verbatim: line).font(AppType.font(size: 14, weight: 540)).lineLimit(1).minimumScaleFactor(0.8)
                        .opacity(0.88).padding(.top, 8)
                }
                if let title = lines.title, !title.isEmpty {
                    Text(verbatim: title).font(AppType.font(size: 21, weight: 680)).tracking(-0.3).lineLimit(2).padding(.top, 6)
                }
                if let overview = lines.overview {
                    Text(verbatim: overview).font(AppType.font(size: 15, weight: 480)).lineSpacing(2)
                        .lineLimit(layout.isWide ? 2 : 3).opacity(0.92).padding(.top, 6)
                }
            }
            .accessibilityElement(children: .combine)
            next.padding(.top, 14)
            credits
            if layout.mode == .folded { Spacer(minLength: 0) }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder
    private func mark(isLarge: Bool) -> some View {
        let name = Text(verbatim: lines.show).font(AppType.font(size: isLarge ? 40 : 30, weight: 760)).tracking(-0.8)
            .lineLimit(2).minimumScaleFactor(0.7)
        if let logo {
            AsyncCachedImage(url: logo, trimsTransparentMargin: true) { image, _ in
                image.resizable().aspectRatio(contentMode: .fit)
            } placeholder: { name }
                .frame(maxWidth: isLarge ? 300 : 230, maxHeight: isLarge ? 74 : 54, alignment: .bottomLeading)
                .accessibilityLabel(Text(verbatim: lines.show))
        } else {
            name
        }
    }

    private var next: some View {
        let counts = viewModel.preferences.autoplayNextEpisode && viewModel.preferences.autoplayCountdown
        let height: CGFloat = layout.isSmall ? 42 : 52
        return PhoneScreenButton { Task { await viewModel.playNextEpisode() } } label: {
            HStack(spacing: 10) {
                Image(systemName: "play.fill").font(.system(size: 17))
                Text(verbatim: label).font(AppType.font(size: 16, weight: 640)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                if viewModel.nextEpisodeRun != nil {
                    Text(verbatim: "\(max(1, viewModel.nextEpisodeCountdown))")
                        .font(AppType.font(size: 16, weight: 600)).monospacedDigit()
                }
            }
            .padding(.horizontal, 22)
            .frame(height: height)
            .frame(maxWidth: isStacked ? .infinity : layout.isSmall ? 212 : 260)
            .background { NextUpFill(run: viewModel.nextEpisodeRun, isSolid: !counts).clipShape(Capsule()) }
            .overlay {
                Capsule().strokeBorder(Color(red: 1, green: 178 / 255, blue: 125 / 255).opacity(0.6), lineWidth: 1)
            }
            .contentShape(Capsule())
        }
    }

    private var credits: some View {
        PhoneScreenButton { viewModel.cancelNextEpisode() } label: {
            Text("player.phone.watchCredits").font(AppType.font(size: 15, weight: 560))
                .frame(height: 44)
                .frame(maxWidth: isStacked ? .infinity : nil)
                .contentShape(Rectangle())
        }
        .padding(.top, 6)
    }
}

/// The film waits for the server: the picture dims and the Nexus loader stands in the middle of it.
struct PhonePlayerWait: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout

    var body: some View {
        let picture = layout.picture(fills: viewModel.pictureMode == .fill && layout.allowsFill)
        ZStack {
            if viewModel.spinnerKeepsPicture {
                Color(red: 5 / 255, green: 5 / 255, blue: 8 / 255).opacity(0.52)
            } else {
                Color.black
            }
            NexusLoader(.player)
                .scaleEffect(layout.mode == .openWide || layout.mode == .padWide ? 1.25 : 1)
                .position(x: picture.midX, y: picture.midY)
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .allowsHitTesting(false)
    }
}

/// Playback stopped. With a server that went away the place is kept and one tap goes on.
struct PhonePlayerStopped: View {
    let viewModel: PlayerViewModel
    let layout: PhonePlayerLayout
    let onDismiss: () -> Void

    private var title: String? {
        viewModel.canRetryAfterOutage ? String(localized: "player.phone.connectionLost.title") : viewModel.errorTitle
    }

    private var message: String {
        guard viewModel.canRetryAfterOutage, !viewModel.serverName.isEmpty, let place = viewModel.outageResumeSeconds
        else { return viewModel.errorMessage ?? "" }
        return String(localized: "player.phone.connectionLost \(viewModel.serverName) \(place.clockDisplay())")
    }

    var body: some View {
        // Half folded it stays above the fold, where the picture is.
        let height = layout.fold?.videoArea.maxY ?? layout.size.height
        ZStack {
            Color(red: 6 / 255, green: 6 / 255, blue: 9 / 255).opacity(viewModel.hasStartedPlaying ? 0.72 : 1)
            VStack(spacing: 0) {
                if let title { Text(verbatim: title).font(AppType.font(size: 23, weight: 680)).tracking(-0.3) }
                Text(verbatim: message).font(AppType.font(size: 15, weight: 480)).lineSpacing(2)
                    .foregroundStyle(.white.opacity(0.78))
                    .frame(maxWidth: 360)
                    .padding(.top, 8)
                HStack(spacing: 10) {
                    if viewModel.canRetryAfterOutage {
                        PhoneScreenButton { viewModel.retryAfterOutage() } label: {
                            capsule("home.retry").foregroundStyle(.black.opacity(0.9))
                                .background(Capsule().fill(.white.opacity(0.93)))
                        }
                    }
                    PhoneScreenButton { DispatchQueue.main.async { onDismiss() } } label: {
                        capsule("player.phone.close").background { PhonePlayerGlass(shape: Capsule()) }
                    }
                }
                .padding(.top, 18)
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .frame(width: layout.size.width, height: height)
            .position(x: layout.size.width / 2, y: height / 2)
        }
        .frame(width: layout.size.width, height: layout.size.height)
    }

    private func capsule(_ key: LocalizedStringKey) -> some View {
        Text(key).font(AppType.font(size: 15, weight: 600)).padding(.horizontal, 20).frame(height: 44).contentShape(Capsule())
    }
}

private struct PhoneScreenButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label
    @Environment(\.phoneTouches) private var touches

    var body: some View {
        Button { if touches?.isMuted != true { action() } } label: { label }.buttonStyle(PhonePlayerPress())
    }
}
