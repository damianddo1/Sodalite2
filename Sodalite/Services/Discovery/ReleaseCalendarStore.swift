import Foundation

/// The release calendar of whoever is signed in: what was loaded, and the month, day and filter they stand on.
/// It outlives the page, so turning or folding the device changes none of them.
@MainActor @Observable
final class ReleaseCalendarStore {
    typealias Fetch = @MainActor (
        _ from: CalendarDay, _ to: CalendarDay, _ identity: CacheIdentity, _ isAsked: Bool
    ) async throws -> ReleaseCalendar

    /// Whether the service has a calendar right now. Without one there is no tile.
    private(set) var isOffered = false
    private(set) var next: ReleaseCalendar.Next?
    private(set) var today: CalendarDay
    private(set) var month: CalendarMonth
    private(set) var selected: CalendarDay
    private(set) var filter = ReleaseFilter.all

    private var days: [CalendarDay: [Release]] = [:]
    private var loaded: Set<CalendarMonth> = []
    private var failed: Set<CalendarMonth> = []

    @ObservationIgnored let asked: RequestStore
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let zone: () -> TimeZone
    @ObservationIgnored private var identity: CacheIdentity?
    @ObservationIgnored private var running: [CalendarMonth: Task<Void, Never>] = [:]
    @ObservationIgnored private var fetched: [CalendarMonth: Date] = [:]
    /// The day was chosen for the viewer, who has not moved since: what arrives may still better it.
    @ObservationIgnored private var isSettling = false

    /// How long a month is taken as it is.
    private static let lifetime: TimeInterval = 10 * 60
    /// How many months a search for the next release goes on for.
    private static let reach = 4

    init(
        asked: RequestStore, now: @escaping () -> Date = Date.init,
        zone: @escaping () -> TimeZone = { .autoupdatingCurrent }, fetch: @escaping Fetch
    ) {
        self.asked = asked
        self.now = now
        self.zone = zone
        self.fetch = fetch
        let today = CalendarDay.today(now(), timeZone: zone())
        self.today = today
        selected = today
        month = CalendarMonth(today)
    }

    // MARK: - Who and when

    /// Another person's calendar is never shown, not even for a moment.
    func activate(_ identity: CacheIdentity?) {
        guard identity != self.identity else { return }
        self.identity = identity
        running.values.forEach { $0.cancel() }
        running = [:]
        fetched = [:]
        days = [:]
        loaded = []
        failed = []
        next = nil
        isOffered = false
        filter = .all
        goToToday()
    }

    /// For the tile: asks for this month and the next, and learns whether there is a calendar at all.
    func prepare(isAsked: Bool = false) async {
        today = CalendarDay.today(now(), timeZone: zone())
        let first = CalendarMonth(today)
        if !isAsked, isOffered, isFresh(first) { return }
        guard let identity else { return }
        await load(first, through: first.adding(1), isAsked: isAsked)
        // A new day, or a new person, while it was on its way.
        guard identity == self.identity else { return }
        isOffered = loaded.contains(first) && !failed.contains(first)
    }

    /// Opening the calendar starts on today, or on the next day something comes out.
    func open() {
        today = CalendarDay.today(now(), timeZone: zone())
        filter = .all
        goToToday()
        Task { await settle() }
    }

    /// The device slept over midnight, or the page was away for a while.
    func wake() {
        today = CalendarDay.today(now(), timeZone: zone())
        Task { await settle() }
    }

    private func goToToday() {
        selected = today
        month = CalendarMonth(today)
        isSettling = true
        choose()
    }

    // MARK: - What is there

    func releases(on day: CalendarDay) -> [Release] {
        guard let all = days[day] else { return [] }
        return filter == .all ? all : all.filter { $0.fits(filter, asked) }
    }

    var isLoaded: Bool { loaded.contains(month) }
    /// The month on screen could not be loaded.
    var isInTrouble: Bool { failed.contains(month) && !isLoaded }

    /// The first day after this one with something on it, as far as is loaded.
    func releaseDay(after day: CalendarDay) -> CalendarDay? {
        days.keys.filter { $0 > day && !releases(on: $0).isEmpty }.min()
    }

    func releaseDay(before day: CalendarDay) -> CalendarDay? {
        days.keys.filter { $0 < day && !releases(on: $0).isEmpty }.max()
    }

    /// What an empty day points to.
    func nextUp(after day: CalendarDay) -> ReleaseCalendar.Next? {
        if let date = releaseDay(after: day), let first = releases(on: date).first {
            return .init(date: date, title: first.item.title)
        }
        guard filter == .all, let next, next.date > day else { return nil }
        return next
    }

    /// Up to three titles for the tile, the one it names first.
    var tileItems: [DiscoveryItem] {
        var items: [DiscoveryItem] = []
        if let next, let named = days[next.date]?.first(where: { $0.item.title == next.title }) { items.append(named.item) }
        for day in days.keys.filter({ $0 >= today }).sorted() {
            items += (days[day] ?? []).map(\.item)
        }
        return Array(items.uniqued(by: \.key).prefix(3))
    }

    /// "Harry Potter on Sunday"
    func tileLine(_ locale: Locale = .current) -> String? {
        guard let next, next.date >= today else { return nil }
        switch next.date.ordinal - today.ordinal {
        case 0: return String(localized: "calendar.today \(next.title)")
        case 1: return String(localized: "calendar.tomorrow \(next.title)")
        case 2...6: return String(localized: "calendar.on \(next.title) \(next.date.weekdayName(locale))")
        default: return String(localized: "calendar.on \(next.title) \(next.date.short(locale))")
        }
    }

    // MARK: - Moving

    func select(_ day: CalendarDay) {
        isSettling = false
        guard day != selected || month != CalendarMonth(day) else { return }
        selected = day
        let own = CalendarMonth(day)
        if own != month { month = own }
        Task { await settle() }
    }

    func turnMonth(_ step: Int) {
        month = month.adding(step)
        selected = month.contains(today) ? today : month.first
        isSettling = true
        choose()
        Task { await settle() }
    }

    func show(_ filter: ReleaseFilter) { self.filter = filter }

    /// To the next or the last day with releases. False when there is none within reach.
    @discardableResult
    func turnDay(_ step: Int) async -> Bool {
        let start = selected, filter = filter, identity = identity
        for hop in 0...Self.reach {
            guard selected == start, self.filter == filter, self.identity == identity else { return false }
            // Every month up to the one found has to be there, or a nearer day would be passed over.
            let edge = CalendarMonth(start).adding(hop * step)
            if !loaded.contains(edge) { await load(edge, isAsked: false) }
            guard loaded.contains(edge) else { return false }
            guard selected == start, self.filter == filter, self.identity == identity else { return false }
            if let found = step > 0 ? releaseDay(after: start) : releaseDay(before: start),
               step > 0 ? CalendarMonth(found) <= edge : CalendarMonth(found) >= edge {
                select(found)
                return true
            }
        }
        return false
    }

    /// While nobody has moved, the day is today or the next one with a release, in the month on screen or, from
    /// today, in the one after it.
    private func choose() {
        guard isSettling, releases(on: selected).isEmpty else { return }
        guard let found = releaseDay(after: selected.adding(-1)) else { return }
        let own = CalendarMonth(found)
        let isOpening = selected == today && month.contains(today)
        guard own == month || (isOpening && own == month.adding(1) && loaded.contains(month)) else { return }
        selected = found
        month = own
    }

    // MARK: - Loading

    func retry() async {
        await load(month, isAsked: true)
        await settle()
    }

    /// The month on screen first, then the ones beside it, so the next turn finds them there.
    private func settle() async {
        await load(month, isAsked: false)
        let here = month
        guard loaded.contains(here) else { return }
        await load(here.adding(1), isAsked: false)
        await load(here.adding(-1), isAsked: false)
    }

    private func isFresh(_ month: CalendarMonth) -> Bool {
        fetched[month].map { now().timeIntervalSince($0) < Self.lifetime } ?? false
    }

    /// At most two months at a time, which is the 62 days the service allows.
    private func load(_ first: CalendarMonth, through last: CalendarMonth? = nil, isAsked: Bool) async {
        let last = last ?? first
        if let under = running[first] {
            await under.value
            if !isAsked || loaded.contains(first) { return }
        }
        guard let identity, isAsked || !isFresh(first) else { return }
        let months = (first.index...last.index).map { CalendarMonth(index: $0) }
        let task = Task { [fetch] in
            do {
                let answer = try await fetch(first.first, last.last, identity, isAsked)
                guard !Task.isCancelled, identity == self.identity else { return }
                take(answer, for: months)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError), identity == self.identity else { return }
                failed.formUnion(months)
            }
        }
        months.forEach { running[$0] = task }
        await task.value
        for month in months where running[month] == task { running[month] = nil }
    }

    private func take(_ answer: ReleaseCalendar, for months: [CalendarMonth]) {
        var all = days.filter { !months.contains(CalendarMonth($0.key)) }
        for (day, entries) in answer.days where months.contains(CalendarMonth(day)) { all[day] = entries }
        if all != days { days = all }
        // An answer about another month may name nothing. What is known stays until this month is asked about again.
        if answer.next != nil || months.contains(CalendarMonth(today)) { next = answer.next }
        loaded.formUnion(months)
        failed.subtract(months)
        months.forEach { fetched[$0] = now() }
        choose()
    }
}
