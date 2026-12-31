import SwiftUI

/// An episode of the season on screen that has not come out yet.
nonisolated struct UpcomingEpisode: Identifiable, Equatable, Sendable {
    let number: Int
    /// As sent. Only its day counts (`HomeUpcoming.airDay`).
    let airDate: String
    /// Whole days from today, 0 on the day itself.
    let days: Int
    var id: String { "upcoming-episode-\(number)" }

    /// What is still to come after the library's own episodes. Jellyfin's schedule names them where a
    /// metadata plugin keeps one, Seerr's everywhere else. Nothing without a date, and nothing that is
    /// already here or already out.
    static func list(
        library: [JellyfinItem], schedule: [SeerrEpisode], now: Date, calendar: Calendar
    ) -> [UpcomingEpisode] {
        // An episode may be here before its day, and a file can hold more than one.
        let here = library.filter { !isAnnounced($0, now: now, calendar: calendar) }.compactMap(\.indexNumber)
        let last = here.max() ?? 0
        let announced = library.filter { isAnnounced($0, now: now, calendar: calendar) }
            .compactMap { item in item.indexNumber.flatMap { number in item.premiereDate.map { (number, $0) } } }
        var seen = Set<Int>()
        return (announced + schedule.compactMap { episode in episode.airDate.map { (episode.episodeNumber, $0) } })
            .compactMap { number, date in
                guard number > last,
                      let days = HomeUpcoming.daysUntil(date, now: now, calendar: calendar), days >= 0,
                      seen.insert(number).inserted else { return nil }
                return UpcomingEpisode(number: number, airDate: date, days: days)
            }
            .sorted { $0.number < $1.number }
    }

    /// An entry of Jellyfin's schedule: there is no file, and its day has not passed.
    static func isAnnounced(_ item: JellyfinItem, now: Date, calendar: Calendar) -> Bool {
        guard item.isVirtual, let days = HomeUpcoming.daysUntil(item.premiereDate, now: now, calendar: calendar)
        else { return false }
        return days >= 0
    }

    private func day(_ calendar: Calendar) -> Date? { HomeUpcoming.airDay(airDate).flatMap(calendar.date(from:)) }

    /// "Coming Jan 3".
    func coming(calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard days > 0, let day = day(calendar) else { return String(localized: "upcoming.today") }
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return String(localized: "upcoming.coming \(day.formatted(style.locale(locale)))")
    }

    /// "3 days", worded by the system. Nothing on the day itself.
    func remaining(calendar: Calendar = .current, locale: Locale = .current) -> String? {
        guard days > 0 else { return nil }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = .day
        formatter.unitsStyle = .full
        var calendar = calendar
        calendar.locale = locale
        formatter.calendar = calendar
        return formatter.string(from: DateComponents(day: days))
    }

    /// "Jan 3, 2027".
    func date(calendar: Calendar = .current, locale: Locale = .current) -> String {
        guard let day = day(calendar) else { return "" }
        var style = Date.FormatStyle.dateTime.year().month(.abbreviated).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return day.formatted(style.locale(locale))
    }
}

#if os(tvOS)
/// Stands in the episode row like the others: a clock on the accent's own dark, and when it comes. It
/// takes the focus, so the row can be walked to its end, and does nothing when pressed.
struct UpcomingEpisodeCard: View {
    let episode: UpcomingEpisode
    /// Passed on as for `EpisodeLandscapeCard`.
    let isFocused: Bool

    @Environment(\.appearanceTheme) private var theme
    @Environment(\.dependencies) private var dependencies

    private var size: CGSize {
        let card = LayoutMetrics.tv.tileSize(cardScale: dependencies.appearancePreferences.cardScale)
        return CGSize(width: card.width - 2 * EpisodeCardStroke.ringMargin,
                      height: card.height - 2 * EpisodeCardStroke.ringMargin)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            picture
                .padding(EpisodeCardStroke.ringMargin)
            VStack(alignment: .leading, spacing: 2) {
                Text("spoiler.episodeNumber \(episode.number)")
                    .cardTitleStyle()
                    .lineLimit(1)
                Text(verbatim: episode.date())
                    .cardSubtitleStyle()
                    .foregroundStyle(.tertiary)
            }
            .frame(width: size.width, alignment: .leading)
            .padding(.horizontal, EpisodeCardStroke.ringMargin)
        }
        .accessibilityElement(children: .combine)
    }

    private var picture: some View {
        let accent = theme.palette.control.color
        return ZStack {
            Color.black.opacity(0.55)
            LinearGradient(
                colors: [accent.opacity(0.10), accent.opacity(0.34)], startPoint: .topTrailing, endPoint: .bottomLeading)
            Image(systemName: "clock")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.white.opacity(isFocused ? 0.9 : 0.6))
                .padding(.bottom, 18)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 10) {
                Text(verbatim: episode.coming())
                    .foregroundStyle(.white)
                Spacer(minLength: 0)
                if let remaining = episode.remaining() {
                    Text(verbatim: remaining)
                        .foregroundStyle(theme.palette.foreground.color)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(accent))
                }
            }
            .font(AppType.font(size: 21, weight: 650))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
        .overlay {
            RoundedRectangle(cornerRadius: ArtworkCorner.radius)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
        .overlay(MediaFocusRing(cornerRadius: ArtworkCorner.radius, isFocused: isFocused))
        .neutralLight(isFocused: isFocused)
    }
}
#endif
