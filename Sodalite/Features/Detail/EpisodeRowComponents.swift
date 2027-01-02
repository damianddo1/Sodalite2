import SwiftUI

/// Sub-components extracted from SeriesDetailView. SeasonTab receives the season-bar FocusState as a parameter, so nothing here reaches into the view's focus state.

// MARK: - Season Tab

#if !os(tvOS)
struct SeasonTab: View {
    let id: String
    let name: String
    let isSelected: Bool
    var focusedID: FocusState<String?>.Binding
    let action: () -> Void

    private var isFocused: Bool { focusedID.wrappedValue == id }

    var body: some View {
        Button { action() } label: {
            Text(name)
                .font(.subheadline)
                .fontWeight(isSelected ? .bold : .regular)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(tabBackground)
                )
                // A resting edge on the selected tab, so the bar says which season is showing even
                // where its fill is too quiet to draw its own shape (Sodalite#146 round 4). The
                // QUIET edge, not the pills' `hairline`: those float over whatever the scraper
                // found, this sits below the fold on a ground the app draws itself. The fill stays
                // `restFill` for the same reason it always was, the focus lift here goes to white
                // rather than to the tint.
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color.Theme.panelEdge, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(SeasonTabButtonStyle())
        .focused(focusedID, equals: id)
    }

    private var tabBackground: Color {
        if isFocused { return Color.Theme.focusFill }
        if isSelected { return Color.Theme.restFill }
        return .clear
    }
}

#endif

// MARK: - Button Styles

struct EpisodeCardButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var hasFocus
    @Environment(\.holdsMenu) private var holdsMenu
    private var isFocused: Bool { hasFocus || holdsMenu }

    func makeBody(configuration: Configuration) -> some View {
        // Stroke drawn inside EpisodeLandscapeCard so it hugs the thumbnail only, not the caption below.
        configuration.label
            .ringedCardLift(isFocused: isFocused)
    }
}

#if os(tvOS)
/// A season on Apple TV, in the look of the bar at the top: the one that is open in faint glass, the
/// selected one in white.
struct SeasonCapsuleStyle: ButtonStyle {
    let isSelected: Bool
    /// Keeps the white while the focus is elsewhere for a moment, on a press that is being carried out.
    var staysLit = false
    @Environment(\.isFocused) private var hasFocus
    @Environment(\.holdsMenu) private var holdsMenu
    private var isLit: Bool { hasFocus || holdsMenu || staysLit }

    func makeBody(configuration: Configuration) -> some View {
        // As wide as it is when selected, so that the seasons after it stay where they are.
        configuration.label.font(AppType.tabSelected).hidden()
            .overlay {
                configuration.label
                    .font(isSelected ? AppType.tabSelected : AppType.tab)
                    .fixedSize()
                    .foregroundStyle(isLit ? Color(red: 0.043, green: 0.043, blue: 0.059) : .white.opacity(isSelected ? 1 : 0.68))
            }
            .lineLimit(1)
            .padding(.horizontal, 28)
            .frame(height: 56)
            .background(Capsule().fill(.white.opacity(isLit ? 1 : isSelected ? 0.18 : 0)))
            .animation(isLit ? .easeIn(duration: 0.12) : .easeOut(duration: 0.1), value: isLit)
            .focusResponse(.chip, isFocused: isLit)
    }
}

/// The seasons of a show on Apple TV. Moving along it opens them, see `SeasonPicker`. It keeps its focus to
/// itself, so that a step along it draws the bar again and not the whole page.
struct SeasonBar: View {
    let seasons: [JellyfinItem]
    /// The season whose episodes are on screen.
    let open: String?
    let picker: SeasonPicker
    /// Not from the buttons, whose way down leads to the episodes.
    let isReachable: Bool
    let inset: CGFloat
    @Binding var hasFocus: Bool
    let pick: (String) -> Void
    let enter: (String) -> Void
    let leaveUp: () -> Void
    let menu: (JellyfinItem) -> GlassMenu?
    @FocusState private var focused: String?

    private var marked: String? { picker.picked ?? open }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(seasons) { season in
                        Button { enter(season.id) } label: { Text(season.name) }
                            .buttonStyle(SeasonCapsuleStyle(
                                isSelected: marked == season.id, staysLit: picker.isEntering && picker.picked == season.id))
                            .focused($focused, equals: season.id)
                            // `disabled` and not `focusable(false)`, see `View.focusSuppressed`.
                            .disabled(!SeasonPicker.canFocus(
                                season.id, marked: marked, isInside: focused != nil, isReachable: isReachable, count: seasons.count))
                            // Play can be too far to the side for the engine to find it.
                            .onFocusMoveUp(active: true, leaveUp)
                            .holdMenu { menu(season) }
                            .id(season.id)
                    }
                }
                // The lifted capsule would be cut off at the edges.
                .padding(.horizontal, inset)
                .padding(.vertical, 12)
            }
            .onAppear { proxy.scrollTo(marked, anchor: .center) }
            .onChange(of: open) { if focused == nil { proxy.scrollTo(marked, anchor: .center) } }
            .onChange(of: focused) { old, new in
                picker.tab = new
                if hasFocus != (new != nil) { hasFocus = new != nil }
                guard let new else { return }
                withAnimation { proxy.scrollTo(new, anchor: .center) }
                // Coming in changes nothing.
                if old != nil { pick(new) }
            }
            .onChange(of: picker.focusRequests) { focused = marked }
        }
        .focusSection()
    }
}
#endif

struct SeasonTabButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        // Asymmetric stroke: 50ms fade-in delay, 0 fade-out. A residual wrong-tab transition slipping past the onMoveCommand prime never shows the stroke, the 50ms window lets the DispatchQueue fallback land focus on the right tab first. 50ms is sub-perceptual.
        configuration.label
            // Not `.focusStroke`: this stroke carries its own asymmetric timing, which the shared
            // modifier has no place for. The width is the same 3.
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(.tint, lineWidth: FocusStroke.width)
                    .opacity(isFocused ? 1 : 0)
                    .animation(
                        isFocused
                            ? .easeIn(duration: 0.15).delay(0.05)
                            : .easeOut(duration: 0.1),
                        value: isFocused
                    )
            )
            .focusResponse(.chip, isFocused: isFocused)
    }
}

// MARK: - Episode Landscape Card

/// Loading placeholder mirroring EpisodeLandscapeCard's 360x202 thumbnail + caption lines, with one sweeping highlight.
struct EpisodeSkeletonCard: View {
    @State private var shimmer = false

    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var hSizeClass
    private var cardSize: CGSize {
        LayoutMetrics.current(hSizeClass)
            .tileSize(cardScale: dependencies.appearancePreferences.cardScale)
    }

    /// What is left for the artwork once the ring has its margin. The CARD keeps `cardSize`, so the
    /// row's spacing, the scroll aim and every tile measurement stay exactly where they were.
    private var artworkSize: CGSize {
        CGSize(width: cardSize.width - 2 * EpisodeCardStroke.ringMargin,
               height: cardSize.height - 2 * EpisodeCardStroke.ringMargin)
    }
    private var synopsisWidth: CGFloat { cardSize.width - 28 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.Theme.surface)
                .frame(width: cardSize.width, height: cardSize.height)
                .overlay(shimmerOverlay.clipShape(RoundedRectangle(cornerRadius: 12)))

            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.Theme.surface)
                    .frame(width: min(220, cardSize.width), height: 14)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.Theme.surface)
                    .frame(width: min(90, cardSize.width), height: 11)
            }
            .frame(width: cardSize.width, alignment: .leading)

            // Synopsis placeholder at EpisodeSynopsisBox's three-line height so the row keeps its height on swap.
            Text(" ")
                .font(.caption)
                .lineLimit(3, reservesSpace: true)
                .frame(width: synopsisWidth, alignment: .topLeading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.Theme.surface))
                .overlay(shimmerOverlay.clipShape(RoundedRectangle(cornerRadius: 12)))
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: false)) {
                shimmer = true
            }
        }
    }

    private var shimmerOverlay: some View {
        LinearGradient(
            colors: [.clear, Color.white.opacity(0.08), .clear],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(width: 180)
        .offset(x: shimmer ? cardSize.width : -180)
    }
}

struct EpisodeLandscapeCard: View {
    let episode: JellyfinItem
    let imageURL: URL?

    /// The episode the page's Play button acts on, resolved by the page's own playTarget so the ring and the button cannot claim different cards.
    var isPlayTarget: Bool = false

    /// Passed explicitly (focusedEpisodeID == episode.id): @Environment(\.isFocused) in a Button label is unreliable on tvOS.
    var isFocused: Bool = false
    @Environment(\.holdsMenu) private var holdsMenu
    private var isLit: Bool { isFocused || holdsMenu }

    /// Passed explicitly so the badge live-updates from the VM override map (the immutable episode.userData wouldn't change in-session).
    var isPlayed: Bool = false

    /// Same reason as isPlayed; also the only feedback the context-menu favorite toggle has.
    var isFavorite: Bool = false

    /// The viewer's own watched or unwatched mark from this session, which is a different fact from
    /// `isPlayed` and the only one that may hide the resume indicator (`DetailViewModel.wasMarkedPlayedInSession`).
    var justMarkedPlayed: Bool = false

    @Environment(\.appearanceTheme) private var appearanceTheme
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #if os(tvOS)
    private static let corner = ArtworkCorner.radius
    #else
    private static let corner: CGFloat = 12
    #endif
    private var spoilerPolicy: SpoilerPolicy {
        dependencies.spoilerPolicy(userID: appState.activeUser?.id)
    }
    private var cardSize: CGSize {
        LayoutMetrics.current(hSizeClass)
            .tileSize(cardScale: dependencies.appearancePreferences.cardScale)
    }

    /// What is left for the artwork once the ring has its margin. The CARD keeps `cardSize`, so the
    /// row's spacing, the scroll aim and every tile measurement stay exactly where they were.
    private var artworkSize: CGSize {
        CGSize(width: cardSize.width - 2 * EpisodeCardStroke.ringMargin,
               height: cardSize.height - 2 * EpisodeCardStroke.ringMargin)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                AsyncCachedImage(url: imageURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle()
                        .fill(Color.Theme.surface)
                        .overlay(
                            Image(systemName: "play.rectangle")
                                .font(.system(size: 30))
                                .foregroundStyle(.tertiary)
                        )
                }
                .frame(width: artworkSize.width, height: artworkSize.height)
                // Sodalite#50: veiled before the clip, else the blur bleeds past the tile edge and
                // eats the focus stroke. Progress bar and badges stay sharp, they are the user's
                // own state rather than content.
                .spoilerVeil(for: episode, style: .image)
                .clipShape(RoundedRectangle(cornerRadius: Self.corner))
                #if os(tvOS)
                .overlay(MediaFocusRing(cornerRadius: Self.corner, isFocused: isLit))
                #endif
                .overlay(
                    // Outer stroke (MediaCard pattern): no inner bite, leaves the progress bar fully visible.
                    RoundedRectangle(cornerRadius: Self.corner + strokeWidth)
                        .strokeBorder(strokeStyle, lineWidth: strokeWidth)
                        .padding(-strokeWidth)
                        .animation(.easeInOut(duration: 0.2), value: isLit)
                )

                if let fraction = resumeFraction {
                    ResumeProgressBar(fraction: fraction,
                                      remaining: remainingLabel,
                                      posterWidth: LayoutMetrics.current(hSizeClass).posterSize.width)
                        .frame(width: artworkSize.width, height: artworkSize.height)
                }

                ArtworkStateBadges(
                    isFavorite: isFavorite,
                    isPlayed: isPlayed,
                    posterWidth: LayoutMetrics.current(hSizeClass).posterSize.width
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)

                #if os(tvOS)
                label
                #endif
            }
            .frame(width: artworkSize.width, height: artworkSize.height)
            .artworkLight(ArtworkSource(imageURL), isFocused: isLit)
            // The ring's room, inside the card rather than outside it.
            .padding(EpisodeCardStroke.ringMargin)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    // No separator glyph: the accent colour is what sets the token off the title here.
                    let token = EpisodeMetadataFormatter.seasonEpisode(season: nil,
                                                                       episode: episode.indexNumber)
                    if !token.isEmpty {
                        Text(verbatim: token)
                            .cardTitleStyle()
                            .foregroundStyle(.tint)
                            .fontWeight(.semibold)
                    }
                    // A veiled name next to its own number token says nothing, so it draws nothing.
                    if let title = spoilerPolicy.visibleTitle(of: episode) {
                        Text(title)
                            .cardTitleStyle()
                            .lineLimit(1)
                    } else if token.isEmpty {
                        Text(spoilerPolicy.displayName(of: episode))
                            .cardTitleStyle()
                            .lineLimit(1)
                    }
                }

                if let runtime = episode.runTimeTicks {
                    // The total stays on a started episode too (Sodalite#193): the badge on the
                    // artwork is the time left, this line is the episode's length, and the badge
                    // drops out where the locale's label does not fit beside the track.
                    Text(runtime.ticksToDurationDisplay)
                        .cardSubtitleStyle()
                        .foregroundStyle(.tertiary)
                }
            }
            // Inset with the artwork above it, so the episode number still starts on its left edge.
            .frame(width: artworkSize.width, alignment: .leading)
            .padding(.horizontal, EpisodeCardStroke.ringMargin)
        }
    }

    /// Capsule and label go together, and both read the session's own mark-watched rather than
    /// `isPlayed`: marking an episode watched in the context menu has to clear the indicator without
    /// a refetch, while a server `played` that came WITH a position is a re-watch and keeps it.
    private var resumeFraction: Double? {
        guard !justMarkedPlayed else { return nil }
        return ResumeIndicator.fraction(playedPercentage: episode.userData?.playedPercentage,
                                        playbackPositionTicks: episode.userData?.playbackPositionTicks)
    }

    private var remainingLabel: String? {
        guard !justMarkedPlayed else { return nil }
        return episode.resumeRemainingTicks?.ticksToDurationDisplay
    }

    private var stroke: EpisodeCardStroke {
        .role(isFocused: isLit, isPlayTarget: isPlayTarget)
    }

    #if os(tvOS)
    @ViewBuilder private var label: some View {
        if let label = EpisodeCardLabel.of(
            isPlayTarget: isPlayTarget, positionTicks: justMarkedPlayed ? 0 : episode.userData?.playbackPositionTicks ?? 0) {
            Text(label.title)
                .font(AppType.font(size: 20, weight: 600))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(.black.opacity(0.62)))
                .padding(10)
                // Up to the badges on the other side.
                .frame(maxWidth: artworkSize.width - 100, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    #endif

    /// Focus takes the semantic media role, the play target a green that is neither of the two accent
    /// roles on this row (the tint on the episode token, the focus role on the ring next door).
    private var strokeStyle: AnyShapeStyle {
        switch stroke {
        // On Apple TV the thin ring and the glow say it, as on every other card.
        #if os(tvOS)
        case .focused: return AnyShapeStyle(Color.clear)
        #else
        case .focused: return AnyShapeStyle(appearanceTheme.palette.focus.color)
        #endif
        case .playTarget: return AnyShapeStyle(Color.Theme.success.opacity(0.8))
        case .none: return AnyShapeStyle(Color.clear)
        }
    }

    private var strokeWidth: CGFloat { stroke.lineWidth }
}

// MARK: - Episode Synopsis Box

/// Navigable per-card synopsis box (mirrors ExpandableTextBox). Always reserves three lines so columns stay equal height; an overview-less episode renders non-focusable reserved space, no focusable-but-empty dead end.
struct EpisodeSynopsisBox: View {
    let episode: JellyfinItem
    let text: String
    @State private var showFullText = false
    @FocusState private var isFocused: Bool

    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    private var isSpoilerHidden: Bool {
        SpoilerReveal.isHidden(episode, dependencies: dependencies, appState: appState)
    }
    /// Matches the episode card width (card width minus the 14pt horizontal padding each side) so
    /// the synopsis column lines up under its card, Large Cards included: the padding stays put and
    /// the text column takes the growth, so the box still measures exactly one card.
    private var synopsisWidth: CGFloat {
        LayoutMetrics.current(hSizeClass)
            .tileSize(cardScale: dependencies.appearancePreferences.cardScale).width - 28
    }

    private var hasText: Bool { !text.isEmpty }

    var body: some View {
        Group {
            if hasText {
                Text(text)
            } else {
                // Visible placeholder, not an invisible spacer: an overview-less column looks broken next to filled ones (Sodalite#15). Non-focusable, nothing to expand.
                Text("detail.noDescription")
                    .italic()
            }
        }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(3, reservesSpace: true)
            .multilineTextAlignment(.leading)
            .frame(width: synopsisWidth, alignment: .topLeading)
            // Sodalite#50: only the text is veiled, so the material and the focus stroke stay sharp.
            .spoilerVeil(for: episode, style: .text)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                // Material base for the full-bleed backdrop redesign (ExpandableTextBox rationale).
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.ultraThinMaterial)
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isFocused ? Color.Theme.focusFill : .clear)
                }
            )
            .focusStroke(cornerRadius: 12, isFocused: isFocused)
            .focusResponse(.inline, isFocused: isFocused)
            .focusableSurface(hasText)
            .focused($isFocused)
            .stableTap(isFocused: isFocused) {
                guard hasText else { return }
                // Sodalite#50: the first Select uncovers, the second expands as before. One reveal
                // covers this episode's still too, both resolve through the same key.
                if isSpoilerHidden {
                    SpoilerReveal.reveal(episode, dependencies: dependencies, appState: appState)
                    return
                }
                showFullText = true
            }
            .fullScreenCoverCompat(isPresented: $showFullText) {
                TextOverlay(text: text, isPresented: $showFullText)
            }
    }
}

// MARK: - Episode Row Aim

/// Which card the episode row aims at when focus enters it. Three entries read it (a move down from
/// the season bar, the one-shot redirect that catches a focus arriving from anywhere else, and the
/// return from the player), so it is one memory and one resolver rather than a rule per entry.
///
/// The memory is written on the way OUT of the row, never on the way in, else it would answer the
/// entry redirect with the card that redirect is still resolving. The player writes it too: an
/// in-session item switch happens behind the modal, and without that write the row still names the
/// episode the session was STARTED from, which is what dropped a viewer who binged 10 through 20
/// back on 10.
struct EpisodeRowAim: Equatable {
    private(set) var rememberedID: String?

    /// Focus left the row on `id`.
    mutating func focusLeft(_ id: String) {
        rememberedID = id
    }

    /// The player moved the session onto `id` (auto-advance, queue, season picker) while the row sat behind it.
    mutating func sessionMoved(to id: String) {
        rememberedID = id
    }

    /// The card an entry lands on: the remembered one while the loaded season still holds it (the
    /// filter is what makes a memory from another season fall through), else the series' current
    /// episode, else the start of the row.
    func target(in episodeIDs: [String], currentEpisodeID: String?) -> String? {
        if let rememberedID, episodeIDs.contains(rememberedID) {
            return rememberedID
        }
        if let currentEpisodeID, episodeIDs.contains(currentEpisodeID) {
            return currentEpisodeID
        }
        return episodeIDs.first
    }
}

// MARK: - Season Picker

/// Which season the bar on Apple TV marks, and when the page follows. The mark moves at once, as in the bar at
/// the top (`TopBarShell.pick`); the episodes change once the viewer has stopped there, and quick presses pass
/// the seasons in between without loading them.
@MainActor @Observable
final class SeasonPicker {
    /// The marked season while its episodes are still to come. Nil is the one that is open.
    private(set) var picked: String?
    /// The viewer pressed Down or Select before the episodes were there, and goes to them when they are.
    private(set) var isEntering = false
    /// Counted up to bring the focus into the bar.
    private(set) var focusRequests = 0
    /// Where the focus is in the bar.
    @ObservationIgnored var tab: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let rest: Duration

    init(rest: Duration = TopBarMetrics.pageRest) { self.rest = rest }

    /// The focus has moved along the bar to `season`.
    func pick(_ season: String, open: String?, load: @escaping (String) async -> Bool) {
        guard season != picked ?? open else { return }
        follow(season == open ? nil : season, after: rest, load: load, arrived: {})
    }

    /// Down or Select on `season`, or on the one the focus is on. `arrived` runs once its episodes are there,
    /// at once when they already are.
    func enter(_ season: String? = nil, open: String?, load: @escaping (String) async -> Bool, arrived: @escaping () -> Void) {
        guard let season = season ?? picked ?? tab ?? open else { return }
        guard season != open else {
            follow(nil, after: nil, load: load, arrived: {})
            return arrived()
        }
        follow(season, after: nil, load: load, arrived: arrived)
        isEntering = true
    }

    /// The viewer went elsewhere before the episodes were there. They still come, and the focus stays.
    func stay() { if isEntering { isEntering = false } }

    func takeFocus() { focusRequests += 1 }

    private func follow(
        _ season: String?, after rest: Duration?, load: @escaping (String) async -> Bool, arrived: @escaping () -> Void
    ) {
        task?.cancel()
        (picked, isEntering) = (season, false)
        guard let season else { return }
        task = Task {
            if let rest { try? await Task.sleep(for: rest) }
            guard !Task.isCancelled else { return }
            let isThere = await load(season)
            guard !Task.isCancelled else { return }
            let enters = isEntering
            // Where they did not come, the mark goes back to the season that is on screen.
            (picked, isEntering) = (nil, false)
            if isThere, enters { arrived() }
        }
    }

    /// Whether the focus engine may choose a season. Coming in, it finds only the marked one, however far to
    /// the side it is; the others are there once the focus is inside. A single season leads nowhere.
    nonisolated static func canFocus(_ season: String, marked: String?, isInside: Bool, isReachable: Bool, count: Int) -> Bool {
        count > 1 && (isInside || (isReachable && season == marked))
    }
}

/// What Up leads to from the episodes: the open season, or Play where there is only one.
nonisolated enum EpisodeUpMove: Equatable {
    case seasonBar, play

    static func target(seasons: Int) -> EpisodeUpMove { seasons > 1 ? .seasonBar : .play }
}

/// The words on the card of the episode Play would start.
nonisolated enum EpisodeCardLabel: Equatable {
    case `continue`, upNext

    static func of(isPlayTarget: Bool, positionTicks: Int64) -> EpisodeCardLabel? {
        guard isPlayTarget else { return nil }
        return positionTicks > 0 ? .continue : .upNext
    }

    var title: LocalizedStringKey { self == .continue ? "detail.episode.continue" : "player.upNext" }
}

// MARK: - Episode Card Stroke

/// What the ring around an episode card says, and how thick it is saying it.
///
/// It used to carry three meanings, two of which always landed on the same card: the page resolves
/// its play target from the selected episode first, so "selected" and "what Play does" were one
/// answer drawn twice, in two colours. Focus wins over the play target, because a ring answers "you
/// are here" before it answers "this is where Play goes". On Apple TV a second ring looked like a second
/// cursor, so there only the focused card has one, and words mark the play target (`EpisodeCardLabel`).
enum EpisodeCardStroke: CaseIterable {
    case none
    case playTarget
    case focused

    static func role(isFocused: Bool, isPlayTarget: Bool, ringsPlayTarget: Bool = Self.ringsPlayTarget) -> EpisodeCardStroke {
        if isFocused { return .focused }
        return isPlayTarget && ringsPlayTarget ? .playTarget : .none
    }

    static var ringsPlayTarget: Bool {
        #if os(tvOS)
        false
        #else
        true
        #endif
    }

    var lineWidth: CGFloat {
        switch self {
        case .none: return 0
        case .playTarget: return 3
        case .focused: return 4
        }
    }

    /// The margin a card reserves around its artwork for its own ring.
    ///
    /// The stroke is drawn OUTSIDE the artwork so it does not bite into it or cover the resume bar
    /// (Sodalite#134), and it used to be drawn outside the CARD as well, which is a different thing
    /// and the reason a lifted card lost its ring: iOS builds a long-press preview by snapshotting
    /// the view's bounds, and three of the ring's four sides were beyond them (reported on the
    /// iPhone, 2026-09-14). Reserving the widest stroke keeps the ring off the artwork and inside
    /// the card, and reserving it CONSTANTLY, rather than per state, is what stops the artwork
    /// resizing when a card takes focus.
    static var ringMargin: CGFloat { allCases.map(\.lineWidth).max() ?? 0 }
}
