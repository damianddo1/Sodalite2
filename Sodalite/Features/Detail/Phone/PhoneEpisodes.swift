#if os(iOS)
import SwiftUI

/// The seasons of a show as buttons, and the episodes of the chosen one opening at the next.
struct PhoneEpisodes<SeasonMenu: View, EpisodeMenu: View>: View {
    let seasons: [JellyfinItem]
    let selectedSeason: String?
    let episodes: [JellyfinItem]
    let upcoming: [UpcomingEpisode]
    let isLoading: Bool
    /// The one Play starts.
    let next: String?
    let space: PhonePageSpace
    let isPlayed: (JellyfinItem) -> Bool
    /// Marked in this session, so its place in the episode no longer counts.
    let wasMarked: (JellyfinItem) -> Bool
    let choose: (JellyfinItem) -> Void
    let play: (JellyfinItem) -> Void
    /// Where the pictures come from, if not from the library.
    var picture: ((JellyfinItem) -> URL?)?
    @ViewBuilder let seasonMenu: (JellyfinItem) -> SeasonMenu
    @ViewBuilder let episodeMenu: (JellyfinItem) -> EpisodeMenu

    @Environment(\.dependencies) private var dependencies

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Their room is kept, so the episodes do not move when they come.
            if !seasons.isEmpty { chips } else if isLoading { Color.clear.frame(height: PhoneMetrics.touch + 6) }
            if episodes.isEmpty, upcoming.isEmpty {
                if isLoading { blanks }
            } else {
                PhoneStrip(
                    space: space, start: start, pictures: episodes.map(url),
                    first: episodes.firstIndex { $0.id == start } ?? 0, card: space.metrics.wide.width
                ) {
                    ForEach(episodes) { episode in
                        PhoneEpisodeCard(
                            episode: episode, picture: url(episode),
                            isPlayed: isPlayed(episode), wasMarked: wasMarked(episode), size: space.metrics.wide,
                            play: { play(episode) }
                        ) { episodeMenu(episode) }
                    }
                    ForEach(upcoming) { PhoneUpcomingCard(episode: $0, size: space.metrics.wide) }
                }
                // Another season is another row, which begins at its own place.
                .id(episodes.first?.seasonId ?? selectedSeason)
            }
        }
        .padding(.top, 14)
        .phoneSection("episodes")
    }

    private func url(_ episode: JellyfinItem) -> URL? {
        if let picture { picture(episode) } else { dependencies.jellyfinImageService.episodeThumbnailURL(for: episode) }
    }

    /// The row opens at the next episode, and at the first where none is next.
    private var start: String? {
        guard let next, let index = episodes.firstIndex(where: { $0.id == next }), index > 0 else { return nil }
        return next
    }

    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(seasons) { season in
                        let isOn = season.id == selectedSeason
                        PhoneChip(title: Text(verbatim: season.name), isOn: isOn) { choose(season) }
                            .contentShape(.contextMenuPreview, Capsule())
                            .contextMenu { seasonMenu(season) }
                            .id(season.id)
                    }
                }
            }
            .contentMargins(.horizontal, space.metrics.margin, for: .scrollContent)
            .modifier(PhoneRowEnd(rail: space.rail))
            .onChange(of: selectedSeason, initial: true) { old, new in
                guard let new else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(40))
                    if old == new { return proxy.scrollTo(new, anchor: .center) }
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(new, anchor: .center) }
                }
            }
        }
        .padding(.top, 6)
    }

    private var blanks: some View {
        PhoneStrip(space: space) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: PhoneMetrics.wideCorner)
                    .fill(.white.opacity(0.07))
                    .frame(width: space.metrics.wide.width, height: space.metrics.wide.height)
                    .padding(.bottom, 74)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One of a few choices in a line, of which one is on.
struct PhoneChip: View {
    let title: Text
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title
                .phoneText(.control)
                .fontWeight(.medium)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 17)
                .frame(minHeight: 38)
                .background { if isOn { Capsule().fill(.white.opacity(0.18)) } }
                .overlay { if isOn { Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.5) } }
                .opacity(isOn ? 1 : 0.72)
                .frame(minHeight: PhoneMetrics.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct PhoneEpisodeCard<Menu: View>: View {
    let episode: JellyfinItem
    let picture: URL?
    let isPlayed: Bool
    let wasMarked: Bool
    let size: CGSize
    let play: () -> Void
    @ViewBuilder let menu: () -> Menu

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState

    var body: some View {
        let policy = dependencies.spoilerPolicy(userID: appState.activeUser?.id)
        let title = [episode.indexNumber.map { "\($0)." }, policy.visibleTitle(of: episode)].compactMap { $0 }.joined(separator: " ")
        let shape = RoundedRectangle(cornerRadius: PhoneMetrics.wideCorner)
        Button(action: play) {
            VStack(alignment: .leading, spacing: 0) {
                AsyncCachedImage(url: picture) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    ZStack {
                        Rectangle().fill(Color.Theme.surface)
                        Image(systemName: "play.rectangle").font(.system(size: 26)).foregroundStyle(.white.opacity(0.4))
                    }
                }
                .frame(width: size.width, height: size.height)
                .spoilerVeil(for: episode, style: .image)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
                .overlay(alignment: .topTrailing) {
                    if isPlayed {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(Color.Theme.nexusInk)
                            .frame(width: 21, height: 21)
                            .background(Color.Theme.nexusOrange, in: Circle())
                            .padding(9)
                    }
                }
                .overlay(alignment: .bottom) {
                    if let progress {
                        PhoneProgress(progress: progress, pictures: [picture].compactMap { $0 })
                            .padding(.horizontal, 12)
                            .padding(.bottom, 11)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: title.isEmpty ? policy.displayName(of: episode) : title)
                        .phoneText(.control)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let ticks = episode.runTimeTicks, ticks > 0 {
                        Text(verbatim: ticks.ticksToDurationDisplay).phoneText(.wideDetail).opacity(0.72).fixedSize()
                    }
                }
                .lineLimit(1)
                .padding(.top, 9)
                let story = episode.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                Text(verbatim: story.isEmpty ? " " : story)
                    .phoneText(.facts)
                    .fontWeight(.regular)
                    .opacity(0.8)
                    .lineLimit(3, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                    .spoilerVeil(for: episode, style: .text)
                    .padding(.top, 3)
            }
            .foregroundStyle(.white)
            .frame(width: size.width, alignment: .leading)
        }
        .buttonStyle(PhonePressStyle())
        .contentShape(.contextMenuPreview, shape)
        .contextMenu(menuItems: menu)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isPlayed ? Text("accessibility.watched") : Text(verbatim: progress?.remaining ?? ""))
    }

    private var progress: RowCard.Progress? {
        guard !wasMarked else { return nil }
        return ResumeIndicator.fraction(
            playedPercentage: episode.userData?.playedPercentage, playbackPositionTicks: episode.userData?.playbackPositionTicks
        ).map { RowCard.Progress(fraction: $0, remaining: episode.resumeRemainingTicks?.ticksToDurationDisplay) }
    }
}

/// An episode that has not come out yet: a clock, its day and the days left. It does nothing.
private struct PhoneUpcomingCard: View {
    let episode: UpcomingEpisode
    let size: CGSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PhoneMetrics.wideCorner), accent = Color.Theme.nexusOrange
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Color.black.opacity(0.55)
                LinearGradient(
                    colors: [accent.opacity(0.10), accent.opacity(0.34)], startPoint: .topTrailing, endPoint: .bottomLeading)
                Image(systemName: "clock")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.bottom, 16)
            }
            .overlay(alignment: .bottom) {
                HStack(spacing: 8) {
                    Text(verbatim: episode.coming())
                    Spacer(minLength: 0)
                    if let remaining = episode.remaining() {
                        Text(verbatim: remaining)
                            .foregroundStyle(Color.Theme.nexusInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(accent, in: Capsule())
                    }
                }
                .phoneText(.wideDetail)
                .fontWeight(.semibold)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.bottom, 11)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
            Text("spoiler.episodeNumber \(episode.number)").phoneText(.control).lineLimit(1).padding(.top, 9)
            Text(verbatim: episode.date()).phoneText(.facts).fontWeight(.regular).opacity(0.8).padding(.top, 3)
        }
        .foregroundStyle(.white)
        .frame(width: size.width, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
#endif
