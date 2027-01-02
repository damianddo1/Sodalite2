import SwiftUI

/// The pictures of a release, each asked for at the size it is drawn in: a month holds thirty of them.
struct ReleasePictures {
    let images: JellyfinImageService
    let serverID: String

    @MainActor
    init(_ dependencies: DependencyContainer, _ appState: AppState) {
        images = dependencies.jellyfinImageService
        serverID = appState.cacheIdentity?.serverID ?? ""
    }

    func entry(_ release: Release) -> DiscoveryEntry { DiscoveryEntry(release.item, serverID: serverID) }

    /// For a day of the month. `isWide` where the day is clearly wider than it is high.
    func day(_ item: DiscoveryItem, isWide: Bool) -> URL? {
        picture(item, backdropFirst: isWide, poster: .w342, backdrop: .w780, width: isWide ? 480 : 342)
    }

    func poster(_ item: DiscoveryItem) -> URL? {
        picture(item, backdropFirst: false, poster: .w342, backdrop: .w780, width: 342)
    }

    func large(_ item: DiscoveryItem) -> URL? {
        picture(item, backdropFirst: true, poster: .w780, backdrop: .w1280, width: ImageWidth.fullBleed)
    }

    private func picture(
        _ item: DiscoveryItem, backdropFirst: Bool, poster: SeerrImageURL.PosterSize,
        backdrop: SeerrImageURL.BackdropSize, width: Int
    ) -> URL? {
        let art = item.images
        switch art.source {
        case .tmdb:
            let upright = SeerrImageURL.poster(path: art.poster.path, size: poster)
            let wide = SeerrImageURL.backdrop(path: art.backdrop.path, size: backdrop)
            return backdropFirst ? wide ?? upright : upright ?? wide
        case .jellyfin:
            guard item.isInLibrary, let id = item.jellyfinID else { return nil }
            let has = (poster: art.poster == .inLibrary, backdrop: art.backdrop == .inLibrary)
            guard has.poster || has.backdrop else { return nil }
            let type: ImageType = has.backdrop && (backdropFirst || !has.poster) ? .backdrop : .primary
            return images.imageURL(itemID: id, serverID: serverID, imageType: type, tag: "discovery", maxWidth: width)
        case nil: return nil
        }
    }
}

/// How the days of a month are drawn on this screen.
nonisolated struct CalendarDayStyle: Equatable, Sendable {
    let corner: CGFloat
    let number: CGFloat
    let more: CGFloat
    /// Nil where a title could not be read.
    let title: CGFloat?
    let isWide: Bool
    var inset: CGFloat = 5
    var titleLines = 2
}

/// One day of the month: its first title's picture, as strong as the release is big, and how many more there are.
struct CalendarDayFace: View, Equatable {
    let day: CalendarDay
    let release: Release?
    let count: Int
    let url: URL?
    let isToday: Bool
    let isPast: Bool
    let style: CalendarDayStyle
    /// Under the number, on the strip of one week.
    var weekday: String?

    private static let ground = Color(red: 0.055, green: 0.055, blue: 0.075)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.corner)
        ZStack {
            if let release {
                Self.ground
                picture(release)
                veil(release)
            } else {
                Color.white.opacity(0.025)
            }
        }
        .overlay(alignment: .topLeading) { number }
        .overlay(alignment: .topTrailing) {
            if count > 1 {
                Text(verbatim: "+\(count - 1)")
                    .font(AppType.font(size: style.more, weight: 620))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.9), radius: 3)
                    .padding(.horizontal, style.inset)
                    .padding(.top, style.inset)
            }
        }
        .overlay(alignment: .bottomLeading) { foot }
        .clipShape(shape)
        .opacity(isPast ? 0.45 : 1)
    }

    private func picture(_ release: Release) -> some View {
        Color.clear.overlay {
            AsyncCachedImage(url: url) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.clear }
        }
        .clipped()
    }

    @ViewBuilder
    private func veil(_ release: Release) -> some View {
        let dark = Color(red: 0.03, green: 0.03, blue: 0.045)
        switch release.size {
        case .big:
            LinearGradient(
                stops: [
                    .init(color: dark.opacity(0.62), location: 0), .init(color: dark.opacity(0), location: 0.4),
                    .init(color: dark.opacity(style.title == nil ? 0.2 : 0.86), location: 0.92),
                ], startPoint: .top, endPoint: .bottom)
        case .medium:
            LinearGradient(colors: [dark.opacity(0.5), dark.opacity(0.64)], startPoint: .top, endPoint: .bottom)
        case .small:
            LinearGradient(colors: [dark.opacity(0.76), dark.opacity(0.82)], startPoint: .top, endPoint: .bottom)
        }
    }

    private var number: some View {
        Text(verbatim: "\(day.day)")
            .font(AppType.font(size: style.number, weight: release?.size == .big || isToday ? 680 : 540))
            .foregroundStyle(isToday ? Color(red: 0.09, green: 0.067, blue: 0.04) : .white.opacity(release == nil ? 0.6 : 0.95))
            .shadow(color: .black.opacity(isToday || release == nil ? 0 : 0.8), radius: 3)
            .padding(.horizontal, isToday ? style.number * 0.34 : 0)
            .padding(.vertical, isToday ? style.number * 0.08 : 0)
            .background { if isToday { Capsule().fill(Color.Theme.nexusAmber) } }
            .padding(.leading, isToday ? style.inset - 1 : style.inset + 1)
            .padding(.top, isToday ? style.inset - 1 : style.inset)
    }

    @ViewBuilder
    private var foot: some View {
        if let weekday {
            Text(verbatim: weekday)
                .font(AppType.font(size: style.more, weight: 560))
                .foregroundStyle(.white.opacity(0.8))
                .shadow(color: .black.opacity(release == nil ? 0 : 0.9), radius: 3)
                .padding(.leading, style.inset + 1)
                .padding(.bottom, style.inset)
        } else if let size = style.title, let release {
            let big = release.size == .big
            // A long word is never broken in two.
            let isLong = release.item.title.split(whereSeparator: \.isWhitespace).contains { $0.count > 9 }
            Text(verbatim: release.item.title)
                .font(AppType.font(size: size * (big && !isLong && style.titleLines > 1 ? 1.08 : 1), weight: big ? isLong ? 640 : 700 : release.size == .medium ? 600 : 480))
                .tracking(isLong ? -size * 0.035 : 0)
                .foregroundStyle(release.size == .small ? Color(white: 0.7) : .white)
                .shadow(color: .black.opacity(0.7), radius: 3)
                .lineLimit(style.titleLines)
                .minimumScaleFactor(style.titleLines == 1 ? 0.84 : 1)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, style.inset + 1)
                .padding(.bottom, style.inset)
        }
    }
}

// MARK: - Words

extension ReleaseCalendarStore {
    /// "Thursday, January 14. 2 Releases. Stranger Things, New Season · 8 Episodes. Dune, Digital"
    func spoken(_ day: CalendarDay) -> String {
        let releases = releases(on: day)
        let head = [day.spoken(), day == today ? String(localized: "calendar.isToday") : nil].compactMap { $0 }
        // Nothing is known yet about a month that has not come.
        guard !releases.isEmpty || isLoaded || !month.contains(day) else { return head.joined(separator: ". ") }
        guard !releases.isEmpty else { return (head + [String(localized: "calendar.noReleases")]).joined(separator: ". ") }
        let titles = releases.map { [$0.item.title, $0.line].compactMap { $0 }.joined(separator: ", ") }
        return (head + [String(localized: "calendar.releases \(releases.count)")] + titles).joined(separator: ". ")
    }
}

extension Release.State {
    var title: String {
        switch self {
        case .ready: String(localized: "request.season.inLibrary")
        case .requested: String(localized: "discovery.mark.requested")
        case .available: String(localized: "catalog.button.request")
        }
    }
}

// MARK: - What a release leads to

/// A title's own page, or the same page with what came out that day already starting.
struct CalendarDestination: Identifiable, Hashable {
    let entry: DiscoveryEntry
    var playing: JellyfinItem?
    var id: String { "\(entry.id)-\(playing?.id ?? "")" }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct CalendarDestinationView: View {
    let destination: CalendarDestination

    var body: some View {
        if let item = destination.playing {
            DetailRouterView(item: item, autoPlay: true)
        } else {
            DiscoveryDestination(entry: destination.entry)
        }
    }
}

@MainActor
struct ReleaseActions {
    let dependencies: DependencyContainer
    let appState: AppState

    /// Whether the title's label is a button: somebody who may not ask is not offered it.
    func canAsk(_ release: Release) -> Bool {
        guard let title = release.request else { return false }
        return !appState.isSeerrConnected || appState.activeSeerrUser?.canRequest(title.key.type) != false
    }

    func canPlay(_ release: Release) -> Bool { release.state == .ready && release.item.isInLibrary }

    /// False where Seerr has to be set up first.
    func ask(_ release: Release) -> Bool {
        guard appState.isSeerrConnected else { return false }
        if let request = request(release) { RequestDesk.ask(request, dependencies) }
        return true
    }

    /// What can still be done about a request: take it back, or ask for more seasons.
    func offer(_ release: Release) {
        guard appState.isSeerrConnected, let request = request(release) else { return }
        Task {
            await request.load()
            if let error = request.loadError { RequestDesk.say(verbatim: error) } else { RequestDesk.offer(request, dependencies) }
        }
    }

    private func request(_ release: Release) -> TitleRequest? {
        release.request.map { TitleRequest($0, dependencies, appState) }
    }

    /// The service names the show only, so the episode that came out is looked up in the library.
    func play(_ release: Release, _ pictures: ReleasePictures) async -> CalendarDestination {
        let entry = pictures.entry(release)
        return CalendarDestination(entry: entry, playing: await episode(of: release) ?? entry.card)
    }

    private func episode(of release: Release) async -> JellyfinItem? {
        guard !release.isMovie, let show = release.item.jellyfinID, let season = release.season,
              let user = appState.cacheIdentity?.userID else { return nil }
        let service = dependencies.jellyfinItemService
        guard let found = try? await service.getSeasons(seriesID: show, userID: user).items.first(where: { $0.indexNumber == season }),
              let episodes = try? await service.getEpisodes(seriesID: show, seasonID: found.id, userID: user).items
        else { return nil }
        if let number = release.episode { return episodes.first { $0.indexNumber == number } }
        return episodes.first { $0.userData?.played != true } ?? episodes.first
    }
}

// MARK: - The card on Discover

/// What the card shows: a few of the next days, each with its picture and its date.
struct CalendarTileLook: Equatable {
    struct Day: Equatable, Identifiable {
        let day: CalendarDay
        let release: Release
        let count: Int
        let url: URL?
        let isToday: Bool
        var id: CalendarDay { day }
    }

    let line: String?
    let days: [Day]

    /// Nil where the service has no calendar.
    @MainActor
    init?(_ store: ReleaseCalendarStore, _ pictures: ReleasePictures, limit: Int) {
        guard store.isOffered else { return nil }
        line = store.tileLine()
        days = store.coming(limit).map { day, releases in
            Day(day: day, release: releases[0], count: releases.count, url: pictures.poster(releases[0].item),
                isToday: day == store.today)
        }
    }
}
