#if os(iOS)
import SwiftUI

/// One title of the banner, with everything it shows.
struct PhoneBannerTitle: Identifiable, Equatable {
    let item: JellyfinItem
    let art: URL?
    let logo: URL?
    /// False for a title that is not in the library: only its page can be opened.
    let isPlayable: Bool

    var id: String { item.originKey }
}

/// The top of the iPhone's Home. Its picture is the page's ground (`PhoneGround`); here are the words, the
/// buttons and the dots.
struct PhoneHero: View {
    let titles: [PhoneBannerTitle]
    let state: PhoneHomeLight
    let metrics: PhoneMetrics
    let rail: CGFloat
    let cover: HomeCover
    let open: (JellyfinItem) -> Void
    let play: (JellyfinItem) -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @ShellPageIsShown private var pageIsShown
    /// By title, so new contents leave the one on screen where it is.
    @State private var shownID: String?
    @State private var isDragging = false

    private static let dwell: Duration = .seconds(8.5)
    /// For this run of the app, so Home comes back on the title it left.
    private static var remembered: String?

    private var index: Int { titles.firstIndex { $0.id == shownID } ?? 0 }
    private var turnsByItself: Bool {
        titles.count > 1 && state.showsBanner && pageIsShown && !cover.isUp && !isDragging && !reduceMotion && !voiceOver
            && scenePhase == .active
    }

    var body: some View {
        let title = titles[index]
        VStack(alignment: .leading, spacing: 10) {
            words(title)
                .id(title.id)
                .transition(.opacity)
            dots
        }
        .foregroundStyle(.white)
        .padding(.leading, metrics.margin)
        // Open wide it is counted from the edge of the screen, so that no word stands on the fold.
        .padding(.trailing, metrics.heroTrailing + (metrics.shape == .openWide ? 0 : rail))
        .padding(.bottom, 16)
        .padding(.top, 110)
        .frame(maxWidth: .infinity, minHeight: metrics.hero, alignment: .bottomLeading)
        .contentShape(Rectangle())
        .onTapGesture { open(title.item) }
        .gesture(PhoneSidewaysSwipe(changed: { isDragging = $0 }) { step($0) })
        .accessibilityElement(children: .contain)
        .onAppear { if shownID == nil { shownID = Self.remembered } }
        .task(id: "\(title.id)|\(title.art?.absoluteString ?? "")") { await light(title) }
        .task(id: "\(title.id)|\(turnsByItself)") {
            guard turnsByItself else { return }
            try? await Task.sleep(for: Self.dwell)
            guard !Task.isCancelled else { return }
            // Never a turn to a picture that is still on its way.
            if let next = titles[(index + 1) % titles.count].art { _ = await PhoneHomeLight.picture(next, auth) }
            if !Task.isCancelled { step(1) }
        }
    }

    private var auth: ImageAuth { ImageAuth.snapshot(dependencies.sessionRegistry) }

    private func step(_ by: Int) { show((index + by + titles.count) % titles.count) }

    private func show(_ index: Int) {
        guard titles.indices.contains(index) else { return }
        Self.remembered = titles[index].id
        withAnimation(.easeInOut(duration: 0.35)) { shownID = titles[index].id }
    }

    /// The title's picture and its colors, for the whole page.
    private func light(_ title: PhoneBannerTitle) async {
        guard let url = title.art, let picture = await PhoneHomeLight.picture(url, auth) else { return }
        let light = await PhoneGlow.reading(of: [url], card: nil)?.light ?? .neutral
        guard !Task.isCancelled else { return }
        state.banner(.init(url: url, image: picture), light: light)
        // What the title's page begins with and Home does not show.
        if let poster = dependencies.jellyfinImageService.posterURL(for: title.item) { _ = await PhoneHomeLight.picture(poster, auth) }
    }

    // MARK: - Words

    @ViewBuilder
    private func words(_ title: PhoneBannerTitle) -> some View {
        let item = title.item
        VStack(alignment: .leading, spacing: 10) {
            PhoneLogo(url: title.logo, name: item.name, size: metrics.titleSize)
            Group {
                let facts = item.bannerFacts
                if !facts.isEmpty {
                    Text(verbatim: facts.joined(separator: " · ")).phoneText(.facts).opacity(0.84).lineLimit(2)
                }
                if let story = item.overview, !story.isEmpty {
                    Text(verbatim: story).phoneText(.body).opacity(0.9).lineSpacing(3).lineLimit(2)
                        .frame(maxWidth: 520, alignment: .leading)
                }
            }
            .shadow(color: .black.opacity(0.6), radius: 4.5, y: 1)
            buttons(title).padding(.top, 4)
        }
    }

    private func buttons(_ title: PhoneBannerTitle) -> some View {
        let item = title.item.marked(PhoneMarks.shared.mark(of: title.item))
        let isFavorite = item.userData?.isFavorite == true
        return HStack(spacing: 10) {
            if title.isPlayable {
                Button { play(title.item) } label: {
                    Label { Text("detail.play") } icon: { Image(systemName: "play.fill") }
                }
                .buttonStyle(PhoneButtonStyle(height: metrics.button, look: .white))
            }
            Button("home.hero.details") { open(title.item) }
                .buttonStyle(PhoneButtonStyle(height: metrics.button, look: .glass))
            if title.isPlayable {
                Button { MediaMarks.setFavorite(!isFavorite, title.item, dependencies) } label: {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                }
                .buttonStyle(PhoneButtonStyle(height: metrics.button, look: .round))
                .accessibilityLabel(Text(isFavorite ? "contextMenu.unfavorite" : "contextMenu.favorite"))
            }
        }
    }

    private var dots: some View {
        HStack(spacing: 0) {
            if titles.count > 1 {
                ForEach(titles.indices, id: \.self) { page in
                    Button { show(page) } label: {
                        Capsule()
                            .fill(.white.opacity(page == index ? 1 : 0.45))
                            .frame(width: page == index ? 26 : 7, height: 7)
                            .padding(.horizontal, 4)
                            .frame(height: PhoneMetrics.touch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: titles[page].item.name))
                    .accessibilityAddTraits(page == index ? .isSelected : [])
                }
            }
        }
        .frame(height: PhoneMetrics.touch)
        .padding(EdgeInsets(top: -8, leading: -7, bottom: -16, trailing: 0))
    }
}

/// Turns the banner. It begins only when the finger moves sideways: a SwiftUI drag beside the page's own
/// scrolling began for every direction, and the page then often stayed where it was.
private struct PhoneSidewaysSwipe: UIGestureRecognizerRepresentable {
    let changed: (Bool) -> Void
    /// One title on or one back.
    let turned: (Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began: changed(true)
        case .ended:
            changed(false)
            let way = pan.translation(in: pan.view)
            if abs(way.x) > max(40, abs(way.y)) { turned(way.x < 0 ? 1 : -1) }
        case .cancelled, .failed: changed(false)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let way = pan.translation(in: pan.view)
            return abs(way.x) > abs(way.y)
        }
    }
}

extension JellyfinItem {
    /// Whatever the server knows, in the order Apple TV's banner has it.
    var bannerFacts: [String] {
        var parts: [String] = []
        if let year = productionYear { parts.append(String(year)) }
        if let rating = officialRating, !rating.isEmpty { parts.append(rating) }
        if type == .movie, let runtime = runTimeTicks, runtime > 0 { parts.append(runtime.ticksToDurationDisplay) }
        let genres = (genres ?? []).prefix(2)
        if !genres.isEmpty { parts.append(genres.joined(separator: ", ")) }
        if let score = communityRating, score > 0 {
            parts.append("★ " + score.formatted(.number.precision(.fractionLength(1))))
        }
        return parts
    }
}

/// The title's logo, or its name until the logo is there and where it has none.
struct PhoneLogo: View {
    let url: URL?
    let name: String
    let size: CGFloat
    /// The name's own size and lines, where they differ from the logo's.
    var nameSize: CGFloat?
    var lines = 3
    /// The width the name has, where that is narrow.
    var width: CGFloat?
    @State private var failed = false

    var body: some View {
        AsyncCachedImage(url: url, onLoadFailed: { failed = $0 }, trimsTransparentMargin: true) { image, own in
            logo(image, own)
        } placeholder: {
            if let copy = url.flatMap({ ImageCache.shared.copy(of: ImageCache.trimmedKey(for: $0)) }) {
                logo(Image(uiImage: copy.image), copy.image.size)
            } else {
                written
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityAddTraits(.isHeader)
    }

    private func logo(_ image: Image, _ own: CGSize) -> some View {
        let ratio = own.height > 0 ? own.width / own.height : 3
        // The same area for every logo, so a wide one is not tiny beside a square one.
        let height = min(size * 2.7, (size * size * 14 / max(ratio, 0.5)).squareRoot())
        return image.resizable().aspectRatio(contentMode: .fit)
            .frame(maxWidth: size * 8, maxHeight: height, alignment: .bottomLeading)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 1)
    }

    private var written: some View {
        Text(verbatim: name)
            .phoneText(.hero(nameSize ?? size), keeping: name, in: width ?? 0)
            .lineLimit(lines)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .shadow(color: .black.opacity(0.6), radius: 4.5, y: 1)
            // Kept out of sight while a logo is on its way, or the name would jump into it.
            .opacity(url == nil || failed ? 1 : 0)
    }
}

/// Play in white, the others in glass.
struct PhoneButtonStyle: ButtonStyle {
    enum Look { case white, glass, round }

    let height: CGFloat
    let look: Look
    @Environment(\.dynamicTypeSize) private var textSize

    func makeBody(configuration: Configuration) -> some View {
        // Grows with the text, so large text never leaves its button.
        let small = height < 44
        let grown = max(height, PhoneText.control.scaled(textSize) * 1.5 + (small ? 14 : 22))
        configuration.label
            .labelStyle(PhoneLabelStyle())
            .phoneText(small ? .facts : .control)
            .fontWeight(.semibold)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, look == .round ? 0 : small ? 16 : 20)
            .frame(width: look == .round ? grown : nil, height: grown)
            .foregroundStyle(look == .white ? Color(red: 0.043, green: 0.043, blue: 0.059) : .white)
            .background { if look == .white { Capsule().fill(.white.opacity(0.93)) } }
            .modifier(PhoneGlassBackground(isOn: look != .white))
            .padPointer()
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.2), value: configuration.isPressed)
            .padding(.vertical, max(0, (PhoneMetrics.touch - grown) / 2))
            .contentShape(Rectangle())
            .padding(.vertical, -max(0, (PhoneMetrics.touch - grown) / 2))
    }
}

private struct PhoneGlassBackground: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn { content.appGlass(in: Capsule()) } else { content }
    }
}

private struct PhoneLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 9) {
            configuration.icon
            configuration.title
        }
    }
}
#endif
