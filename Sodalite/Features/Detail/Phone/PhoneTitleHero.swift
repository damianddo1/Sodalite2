#if os(iOS)
import SwiftUI

/// What a title's page says before its rows.
struct PhoneTitleHero<Buttons: View>: View {
    let space: PhonePageSpace
    let poster: URL?
    var symbol = "film"
    let logo: URL?
    let name: String
    /// Year, rating and length.
    var facts: [String] = []
    /// Under the facts. Nil while they may still come, which keeps a line free for them.
    var genres: [String]? = []
    /// The episode in front, or where a title stands.
    var eyebrow: String?
    var scores = TitleScores()
    /// Where a title that is not in the library stands.
    var mark: String?
    /// Video, audio and size.
    var details: [String] = []
    var story: String?
    var isStoryHidden = false
    var reveal: () -> Void = {}
    var credits: [TitleCreditLine] = []
    /// What is still on its way. Its room is kept, so that nothing moves under a finger when it comes.
    var awaited: PhoneHeroParts = []
    @ViewBuilder let buttons: () -> Buttons

    var body: some View {
        let hero = PhoneHeroMetrics(size: space.size, margin: space.metrics.margin, title: name)
        Group {
            if hero.isOpen { open(hero) } else { narrow(hero) }
        }
        .padding(.top, hero.top)
        .frame(maxWidth: .infinity, minHeight: hero.height, alignment: .bottomLeading)
        // Open, the rows begin well below the poster.
        .padding(.bottom, hero.isOpen ? 28 : 0)
        // What comes late fades in where it belongs. The lines around it make room at once and do not slide.
        .transaction(value: Arrival(scores: scores, details: details, credits: credits.map(\.names), facts: facts, genres: genres, story: story, awaited: awaited)) {
            $0.animation = nil
        }
        .accessibilityElement(children: .contain)
    }

    private struct Arrival: Equatable {
        let scores: TitleScores
        let details: [String]
        let credits: [String]
        let facts: [String]
        let genres: [String]?
        let story: String?
        let awaited: PhoneHeroParts
    }

    private func narrow(_ hero: PhoneHeroMetrics) -> some View {
        VStack(alignment: .leading, spacing: hero.gap) {
            HStack(alignment: .bottom, spacing: hero.words - space.metrics.margin - hero.poster.width) {
                PhonePoster(url: poster, symbol: symbol, size: hero.poster)
                heading(hero)
            }
            lines
            buttons()
            storyLine(hero)
            creditLines
        }
        .padding(.leading, space.metrics.margin)
        .padding(.trailing, space.metrics.margin + space.rail)
    }

    private func open(_ hero: PhoneHeroMetrics) -> some View {
        HStack(alignment: .bottom, spacing: 0) {
            PhonePoster(url: poster, symbol: symbol, size: hero.poster)
                .frame(width: hero.words - space.metrics.margin, alignment: .leading)
            VStack(alignment: .leading, spacing: hero.gap) {
                heading(hero)
                lines
                storyLine(hero)
                creditLines
                buttons()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { PhoneWordShade().padding(EdgeInsets(top: -90, leading: -70, bottom: -90, trailing: -110)) }
        }
        .padding(.leading, space.metrics.margin)
        .padding(.trailing, space.metrics.margin + space.rail)
    }

    private func heading(_ hero: PhoneHeroMetrics) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PhoneLogo(
                url: logo, name: name, size: hero.logo, nameSize: hero.name, lines: 6,
                width: space.size.width - hero.words - space.metrics.margin - space.rail)
            if let eyebrow { Text(verbatim: eyebrow).phoneText(.control).lineLimit(2).modifier(PhoneWordShadow()) }
            if !facts.isEmpty {
                let line = Text(verbatim: facts.joined(separator: " · "))
                // One line if a touch of tightening allows it; large text takes the lines it needs.
                ViewThatFits(in: .horizontal) {
                    line.lineLimit(1)
                    line.tracking(-0.45).lineLimit(1)
                    line.lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
                .phoneText(.facts).opacity(0.9).modifier(PhoneWordShadow())
            }
            if genres?.isEmpty != true {
                Text(verbatim: genres?.joined(separator: " · ") ?? " ")
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .phoneText(.facts).opacity(0.9).modifier(PhoneWordShadow())
                    .accessibilityHidden(genres == nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A line with nothing in it leaves no gap.
    @ViewBuilder
    private var lines: some View {
        // Until the better source has answered, or a score would change in plain sight.
        let awaitsScores = awaited.contains(.scores), scores = awaitsScores && scores.imdb == nil ? TitleScores() : scores
        let awaitsDetails = awaited.contains(.details)
        if scores != TitleScores() || mark != nil || !details.isEmpty || awaitsScores || awaitsDetails {
            VStack(alignment: .leading, spacing: 7) {
                if scores != TitleScores() || mark != nil {
                    PhoneScores(scores: scores, mark: mark).modifier(PhoneFadeIn())
                } else if awaitsScores {
                    PhoneScores(scores: TitleScores(tomatoes: 50)).hidden()
                }
                if !details.isEmpty {
                    HStack(spacing: 10) { ForEach(details, id: \.self) { Text(verbatim: $0) } }
                        .minimumScaleFactor(0.7)
                        .accessibilityElement(children: .combine)
                        .modifier(PhoneFadeIn())
                } else if awaitsDetails {
                    Text(verbatim: " ").hidden()
                }
            }
            .phoneText(.cardDetail)
            .fontWeight(.semibold)
            .lineLimit(1)
            .modifier(PhoneWordShadow())
        }
    }

    @ViewBuilder
    private func storyLine(_ hero: PhoneHeroMetrics) -> some View {
        if let story, !story.isEmpty { PhoneStory(text: story, lines: hero.story, isHidden: isStoryHidden, reveal: reveal) }
        else if awaited.contains(.story) { PhoneStory(text: Array(repeating: " ", count: hero.story).joined(separator: "\n"), lines: hero.story).hidden() }
    }

    @ViewBuilder
    private var creditLines: some View {
        if !credits.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(credits) { line in
                    (Text(verbatim: line.label + "  ").foregroundStyle(.white.opacity(0.64)) + Text(verbatim: line.names))
                        .lineLimit(1)
                        .accessibilityLabel(Text(verbatim: "\(line.label), \(line.names)"))
                }
            }
            .phoneText(.facts)
            .modifier(PhoneWordShadow())
            .modifier(PhoneFadeIn())
        } else if awaited.contains(.credits) {
            VStack(spacing: 3) { ForEach(0..<2, id: \.self) { _ in Text(verbatim: " ") } }.phoneText(.facts).hidden()
        }
    }
}

/// The parts of a title that come after its name and poster.
struct PhoneHeroParts: OptionSet {
    let rawValue: Int
    static let scores = Self(rawValue: 1), details = Self(rawValue: 2), story = Self(rawValue: 4), credits = Self(rawValue: 8)
}

/// Shows what has just come in softly, in its place.
private struct PhoneFadeIn: ViewModifier {
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.3)) { isShown = true } }
    }
}

/// Keeps words readable over a picture.
struct PhoneWordShadow: ViewModifier {
    func body(content: Content) -> some View { content.shadow(color: .black.opacity(0.6), radius: 4.5, y: 1) }
}

/// Behind the words beside a large poster.
struct PhoneWordShade: View {
    var body: some View {
        EllipticalGradient(
            stops: [
                .init(color: Color(red: 0.024, green: 0.024, blue: 0.04).opacity(0.62), location: 0),
                .init(color: Color(red: 0.024, green: 0.024, blue: 0.04).opacity(0.42), location: 0.55),
                .init(color: .clear, location: 1),
            ], center: .center)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct PhonePoster: View {
    let url: URL?
    var fallback: URL?
    let symbol: String
    let size: CGSize
    var corner: CGFloat = 13

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner)
        AsyncCachedImage(url: url, fallbackURL: fallback) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            // The card that was tapped had it already, under another address.
            if let copy = url.flatMap({ ImageCache.shared.copy(of: $0) }) {
                Image(uiImage: copy.image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Rectangle().fill(Color.Theme.surface)
                    Image(systemName: symbol).font(.system(size: size.width * 0.24)).foregroundStyle(.white.opacity(0.35))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
        .background { shape.fill(.black.opacity(0.5)).shadow(color: .black.opacity(0.45), radius: 14, y: 10) }
        .accessibilityHidden(true)
    }
}

/// A few lines of a story. A tap opens it in full, and another closes it.
struct PhoneStory: View {
    let text: String
    var lines = 2
    var isHidden = false
    var reveal: () -> Void = {}
    @State private var isOpen = false

    var body: some View {
        Button {
            if isHidden { reveal() } else { withAnimation(.easeInOut(duration: 0.25)) { isOpen.toggle() } }
        } label: {
            Text(verbatim: text)
                .phoneText(.body)
                .opacity(0.94)
                .lineSpacing(3)
                .lineLimit(isOpen ? nil : lines)
                .multilineTextAlignment(.leading)
                .modifier(PhoneWordShadow())
                .spoilerVeil(isHidden: isHidden, style: .text)
                .frame(maxWidth: 620, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Two lines are a little under what a finger needs.
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .padding(.vertical, -3)
        .accessibilityLabel(Text(verbatim: isHidden ? String(localized: "spoiler.hidden") : text))
    }
}

/// The scores with their source's mark. The last ones make way where the line is too long.
struct PhoneScores: View {
    let scores: TitleScores
    var mark: String?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(Array(scores.shortened.enumerated()), id: \.offset) { _, scores in line(scores) }
        }
    }

    private func line(_ scores: TitleScores) -> some View {
        let height = (PhoneText.cardDetail.scaled(textSize) * 1.2).rounded()
        return HStack(spacing: 12) {
            if let imdb = scores.imdb {
                HStack(spacing: 6) {
                    Text(verbatim: "IMDb")
                        .font(AppType.font(size: PhoneText.mark.scaled(textSize), weight: 800))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.96, green: 0.77, blue: 0.09)))
                    Text(verbatim: imdb.formatted(.number.precision(.fractionLength(1))))
                }
                .accessibilityElement(children: .combine)
            }
            if let star = scores.star {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill").foregroundStyle(.yellow)
                    Text(verbatim: star.formatted(.number.precision(.fractionLength(1))))
                }
                .accessibilityElement(children: .combine)
            }
            if let tomatoes = scores.tomatoes {
                RottenTomatoesLabel(score: tomatoes, iconHeight: height)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "Rotten Tomatoes \(tomatoes) %"))
            }
            if let letterboxd = scores.letterboxd {
                let score = letterboxd.formatted(.number.precision(.fractionLength(1)))
                HStack(spacing: 6) {
                    LetterboxdMark(height: (height * 0.72).rounded())
                    Text(verbatim: score)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Letterboxd \(score)"))
            }
            if let metacritic = scores.metacritic {
                HStack(spacing: 6) {
                    Image("Metacritic").resizable().scaledToFit().frame(width: height, height: height)
                    Text(verbatim: "\(metacritic)")
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Metacritic \(metacritic)"))
            }
            if let mark {
                Text(verbatim: mark)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.62), in: Capsule())
            }
        }
        .fixedSize()
    }
}

// MARK: - Buttons

/// The one button that leads on from a title's page: Play, Request, or how far a request has come.
struct PhoneMainButton {
    let title: Text
    let symbol: String
    /// "S1, E4 · 23m", or only the episode where there is less room.
    var detail: String?
    var shortDetail: String?
    var progress: Double?
    var isLoading = false
    /// White, and otherwise glass with an orange symbol.
    var isPrimary = true
    let action: () -> Void
}

struct PhoneIcon: Identifiable {
    let id: String
    let symbol: String
    /// What it stands for, not what pressing it does: VoiceOver adds "selected" where it is on.
    let label: LocalizedStringKey
    var isOn = false
    let action: () -> Void
}

/// Play and the icons beside it, in one line where they fit and otherwise under it.
struct PhoneButtonBar<More: View>: View {
    let main: PhoneMainButton?
    let icons: [PhoneIcon]
    let space: PhonePageSpace
    var hasMore = true
    @ViewBuilder let more: () -> More

    var body: some View {
        let grows = !space.metrics.isOpen
        ViewThatFits(in: .horizontal) {
            HStack(spacing: gap) {
                button(main?.detail, grows: grows)
                capsule
            }
            HStack(spacing: gap) {
                button(main?.shortDetail, grows: grows)
                capsule
            }
            VStack(alignment: .leading, spacing: 10) {
                button(main?.detail, grows: true)
                capsule
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Beside a full set of icons an open phone's half has not a point to spare.
    private var gap: CGFloat { space.metrics.shape == .openWide && icons.count > 3 ? 8 : 10 }

    @ViewBuilder
    private func button(_ detail: String?, grows: Bool) -> some View {
        if let main {
            Button(action: main.action) {
                HStack(spacing: 8) {
                    if main.isLoading {
                        ProgressView().controlSize(.small).tint(main.isPrimary ? .black : .white)
                    } else {
                        Image(systemName: main.symbol)
                            .foregroundStyle(main.isPrimary ? PhoneMainButtonStyle.ink : Color.Theme.nexusAmber)
                    }
                    main.title
                    if let detail { Text(verbatim: detail).fontWeight(.medium).opacity(0.62) }
                }
            }
            .buttonStyle(PhoneMainButtonStyle(
                height: space.metrics.button, grows: grows, minimum: icons.count > 3 ? 104 : space.metrics.shape == .openWide ? 132 : 112,
                isPrimary: main.isPrimary, progress: main.progress))
            .accessibilityLabel(main.detail.map { main.title + Text(verbatim: ", \($0)") } ?? main.title)
        }
    }

    @ViewBuilder
    private var capsule: some View {
        if !icons.isEmpty || hasMore {
            HStack(spacing: 0) {
                ForEach(icons) { icon in
                    Button(action: icon.action) { PhoneIconFace(symbol: icon.symbol, height: space.metrics.button) }
                        .buttonStyle(PhonePressStyle())
                        .accessibilityLabel(Text(icon.label))
                        .accessibilityAddTraits(icon.isOn ? .isSelected : [])
                }
                if hasMore {
                    Menu(content: more) { PhoneIconFace(symbol: "ellipsis", height: space.metrics.button) }
                        .menuOrder(.fixed)
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("detail.more"))
                }
            }
            .padding(.horizontal, 1)
            .background { Color.clear.appGlass(in: Capsule()).frame(height: space.metrics.button) }
            .fixedSize()
            .padding(.vertical, -max(0, (PhoneMetrics.touch - space.metrics.button) / 2))
        }
    }
}

private struct PhoneIconFace: View {
    let symbol: String
    let height: CGFloat

    var body: some View {
        Image(systemName: symbol)
            // Some symbols bring a "selected" of their own.
            .accessibilityHidden(true)
            .font(.system(size: height < 44 ? 17 : 19, weight: .medium))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: PhoneMetrics.touch, height: max(PhoneMetrics.touch, height))
            .contentShape(Rectangle())
    }
}

struct PhoneMainButtonStyle: ButtonStyle {
    static let ink = Color(red: 0.043, green: 0.043, blue: 0.059)

    let height: CGFloat
    let grows: Bool
    var minimum: CGFloat = 112
    var isPrimary = true
    var progress: Double?
    @Environment(\.dynamicTypeSize) private var textSize

    func makeBody(configuration: Configuration) -> some View {
        let small = height < 44
        let grown = max(height, PhoneText.control.scaled(textSize) * 1.5 + (small ? 14 : 22))
        let face = configuration.label
            .phoneText(small ? .facts : .control)
            .fontWeight(.semibold)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, small ? 12 : 14)
            .frame(minWidth: minimum, maxWidth: grows ? .infinity : nil)
            .frame(height: grown)
        Group {
            if isPrimary {
                face
                    .foregroundStyle(Self.ink)
                    .background {
                        Color.white.opacity(0.93)
                            .overlay(alignment: .bottomLeading) {
                                if let progress {
                                    GeometryReader { geometry in
                                        Self.ink.opacity(0.7)
                                            .frame(width: geometry.size.width * min(max(progress, 0), 1), height: 4)
                                            .frame(maxHeight: .infinity, alignment: .bottom)
                                    }
                                }
                            }
                            .clipShape(Capsule())
                    }
            } else {
                face.foregroundStyle(.white).appGlass(in: Capsule())
            }
        }
        .padPointer()
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .animation(.spring(duration: 0.3, bounce: 0.2), value: configuration.isPressed)
        .padding(.vertical, max(0, (PhoneMetrics.touch - grown) / 2))
        .contentShape(Rectangle())
        .padding(.vertical, -max(0, (PhoneMetrics.touch - grown) / 2))
    }
}
#endif
