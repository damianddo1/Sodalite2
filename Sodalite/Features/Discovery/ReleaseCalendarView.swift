#if os(tvOS)
import SwiftUI

/// The release calendar on the Apple TV: the month at the left, and at the right the day that has the focus.
struct ReleaseCalendarView: View {
    fileprivate enum Area: Hashable { case head, month, day }

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var stage = ArtworkStage()
    @State private var opened: CalendarDestination?
    /// Where the focus is. What it cannot sensibly reach from there is out of its way.
    @State private var area = Area.month
    /// Counts up to send the focus from a pressed day to its titles.
    @State private var entering = 0

    private var store: ReleaseCalendarStore { dependencies.releaseCalendar }

    var body: some View {
        NavigationStack {
            page.toolbar(.hidden, for: .navigationBar)
        }
    }

    private var page: some View {
        HStack(alignment: .top, spacing: 70) {
            VStack(alignment: .leading, spacing: 0) {
                CalendarHead(store: store, area: $area).disabled(area == .day)
                CalendarMonthGrid(store: store, area: $area) { if !store.releases(on: store.selected).isEmpty { entering += 1 } }
                    .padding(.top, 20)
            }
            .frame(width: 1180)
            CalendarDayPanel(store: store, area: $area, entering: entering) { opened = $0 }
                .frame(width: 510)
        }
        .padding(.leading, 80)
        .padding(.top, 46)
        .frame(width: 1920, height: 1080, alignment: .topLeading)
        .artworkGlowLayer()
        .environment(\.artworkStage, stage)
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .background {
            // While a button has the focus, the day's own picture stays behind the page.
            HomeBackdrop(
                stage: stage,
                heroURL: store.releases(on: store.selected).first.flatMap {
                    DiscoveryArtwork(images: dependencies.jellyfinImageService)
                        .backdrop(ReleasePictures(dependencies, appState).entry($0), width: 960)
                },
                isDeep: true,
                backdropURL: { dependencies.jellyfinImageService.backdropURL(for: $0, maxWidth: 960) },
                onLight: { _ in })
        }
        .onExitCommand { dismiss() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { store.wake() } }
        .detailCover(item: $opened) { CalendarDestinationView(destination: $0) }
    }
}

// MARK: - Over the month

private struct CalendarHead: View {
    let store: ReleaseCalendarStore
    @Binding var area: ReleaseCalendarView.Area
    private enum Control: Hashable { case back, forward, filter(ReleaseFilter) }
    @FocusState private var focus: Control?

    var body: some View {
        HStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(verbatim: store.month.name())
                    .font(AppType.font(size: 60, weight: AppType.Weight.display))
                    .tracking(AppType.pageTitleTracking)
                Text(verbatim: String(store.month.year))
                    .font(AppType.font(size: 30, weight: AppType.Weight.control))
                    .foregroundStyle(.white.opacity(0.62))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            arrow("chevron.left", "calendar.previousMonth", -1).focused($focus, equals: .back).padding(.leading, 12)
            arrow("chevron.right", "calendar.nextMonth", 1).focused($focus, equals: .forward)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(ReleaseFilter.allCases, id: \.self) { filter in
                    Button(filter.title) { store.show(filter) }
                        .buttonStyle(CalendarChoiceStyle(isOn: store.filter == filter))
                        .focused($focus, equals: .filter(filter))
                        .accessibilityAddTraits(store.filter == filter ? .isSelected : [])
                }
            }
            .padding(6)
            .appGlass(in: Capsule(), shade: 0.12, isDrawn: true)
        }
        .frame(height: 74)
        .focusSection()
        .onChange(of: focus) { _, now in if now != nil { area = .head } }
    }

    private func arrow(_ symbol: String, _ label: LocalizedStringKey, _ step: Int) -> some View {
        Button { store.turnMonth(step) } label: { Image(systemName: symbol).accessibilityLabel(Text(label)) }
            .buttonStyle(CalendarChoiceStyle(isOn: false, isRound: true))
    }
}

private struct CalendarChoiceStyle: ButtonStyle {
    let isOn: Bool
    var isRound = false
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppType.font(size: 25, weight: isOn ? 620 : AppType.Weight.control))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, isRound ? 0 : 26)
            .frame(width: isRound ? 54 : nil, height: 54)
            .foregroundStyle(isFocused ? Color(red: 0.043, green: 0.043, blue: 0.059) : .white.opacity(isOn || isRound ? 1 : 0.76))
            .background { Capsule().fill(.white.opacity(isFocused ? 0.95 : isOn ? 0.18 : isRound ? 0.1 : 0)) }
            .scaleEffect(configuration.isPressed ? 0.96 : isFocused ? 1.05 : 1)
            .animation(.easeOut(duration: 0.16), value: isFocused)
    }
}

// MARK: - The month

private struct CalendarMonthGrid: View {
    let store: ReleaseCalendarStore
    @Binding var area: ReleaseCalendarView.Area
    let enter: () -> Void

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @FocusState private var focus: CalendarDay?
    @FocusState private var isOnRetry: Bool

    private static let gap: CGFloat = 10
    private static let height: CGFloat = 842
    private static let width: CGFloat = 1180

    var body: some View {
        let month = store.month, weeks = month.weeks
        let start = month.first.adding(-month.first.weekday)
        let days = (0..<weeks * 7).map { start.adding($0) }
        let size = CGSize(
            width: (Self.width - Self.gap * 6) / 7,
            height: (Self.height - Self.gap * CGFloat(weeks - 1)) / CGFloat(weeks))
        let pictures = ReleasePictures(dependencies, appState)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: Self.gap) {
                ForEach(0..<7, id: \.self) { index in
                    Text(verbatim: start.adding(index).weekdayName())
                        .font(AppType.font(size: 22, weight: AppType.Weight.control))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                        .frame(width: size.width, alignment: .leading)
                }
            }
            .accessibilityHidden(true)
            ZStack(alignment: .topLeading) {
                ForEach(Array(days.enumerated()), id: \.element) { index, day in
                    cell(day, in: month, size: size, pictures, isLastWeek: index >= (weeks - 1) * 7)
                        .offset(
                            x: CGFloat(index % 7) * (size.width + Self.gap),
                            y: CGFloat(index / 7) * (size.height + Self.gap))
                }
            }
            .frame(width: Self.width, height: Self.height, alignment: .topLeading)
            .overlay { if !store.isLoaded { CalendarWaiting(store: store, isOnRetry: $isOnRetry) } }
            .focusSection()
        }
        .defaultFocus($focus, store.selected)
        .onAppear { if focus == nil { focus = store.selected } }
        .onChange(of: focus) { _, day in
            guard let day else { return }
            area = .month
            store.select(day)
        }
        // A month that did not come has one thing to press, and nothing behind it in the way.
        .onChange(of: store.isInTrouble) { _, isInTrouble in
            guard area == .month else { return }
            if isInTrouble { isOnRetry = true } else { focus = store.selected }
        }
        .onChange(of: isOnRetry) { _, isOn in if isOn { area = .month } }
        // What arrived moved the day before the viewer did.
        .onChange(of: store.selected) { _, day in if area == .month, focus != day { focus = day } }
    }

    @ViewBuilder
    private func cell(
        _ day: CalendarDay, in month: CalendarMonth, size: CGSize, _ pictures: ReleasePictures, isLastWeek: Bool
    ) -> some View {
        let isOwn = month.contains(day)
        let releases = isOwn ? store.releases(on: day) : []
        CalendarDayCell(
            face: CalendarDayFace(
                day: day, release: releases.first, count: releases.count,
                url: releases.first.flatMap { pictures.day($0.item, isWide: true) },
                isToday: day == store.today, isPast: day < store.today,
                style: CalendarDayStyle(corner: 16, number: 24, more: 22, title: 22, isWide: true, inset: 11)),
            size: size, isOwn: isOwn, isMarked: area != .month && day == store.selected, entry: releases.first.map(pictures.entry),
            words: store.spoken(day), press: enter)
        .equatable()
        .focused($focus, equals: day)
        // From beside or above the month, the way in is the day that is open. The days before the 1st are never
        // stepped on, or Up would lead into last month where it should reach the filters.
        .disabled(store.isInTrouble || area != .month && day != store.selected || day < month.first)
        .onMoveCommand { direction in
            switch direction {
            case .left where day.weekday == 0 || day.day == 1: focus(on: day.adding(-1))
            case .down where isLastWeek: focus(on: day.adding(7))
            default: break
            }
        }
    }

    /// A day the focus cannot walk to by itself: the end of the line above, or the next month.
    private func focus(on day: CalendarDay) {
        store.select(day)
        focus = day
    }
}

private struct CalendarDayCell: View, Equatable {
    let face: CalendarDayFace
    let size: CGSize
    /// Not a day of the month beside this one, which only leads there.
    let isOwn: Bool
    let isMarked: Bool
    let entry: DiscoveryEntry?
    let words: String
    let press: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.face == rhs.face && lhs.size == rhs.size && lhs.isOwn == rhs.isOwn && lhs.isMarked == rhs.isMarked
            && lhs.words == rhs.words
    }

    @Environment(\.dependencies) private var dependencies

    var body: some View {
        FocusableCard(action: press, exposesButtonSemantics: true, pressesAsButton: true) { isFocused in
            Group {
                if isOwn {
                    face.equatable()
                        .overlay {
                            RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(isMarked ? 0.7 : 0), lineWidth: 2)
                        }
                        .overlay(MediaFocusRing(cornerRadius: 16, isFocused: isFocused))
                        .artworkLight(light, isFocused: isFocused)
                } else {
                    Color.clear
                }
            }
            .frame(width: size.width, height: size.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: words))
        }
        .zIndex(isMarked ? 1 : 0)
    }

    private var light: ArtworkSource {
        guard let entry else { return ArtworkSource() }
        return ArtworkSource(
            face.url, item: entry.card,
            backdropURL: DiscoveryArtwork(images: dependencies.jellyfinImageService).backdrop(entry, width: 960))
    }
}

/// While a month is on its way, and when it did not come.
private struct CalendarWaiting: View {
    let store: ReleaseCalendarStore
    let isOnRetry: FocusState<Bool>.Binding

    var body: some View {
        if store.isInTrouble {
            VStack(spacing: 26) {
                Text("calendar.unavailable").font(AppType.body)
                Button("home.retry") { Task { await store.retry() } }
                    .focused(isOnRetry)
                    .buttonStyle(CalendarChoiceStyle(isOn: true))
            }
            .padding(44)
            .background { RoundedRectangle(cornerRadius: 28).fill(Color(red: 0.07, green: 0.07, blue: 0.09).opacity(0.94)) }
        } else {
            NexusLoader(.page)
        }
    }
}

// MARK: - The day

private struct CalendarDayPanel: View {
    private enum Spot: Hashable { case main, details, row(String), ask(String) }

    let store: ReleaseCalendarStore
    @Binding var area: ReleaseCalendarView.Area
    let entering: Int
    let open: (CalendarDestination) -> Void

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @FocusState private var focus: Spot?
    @State private var isSettingUp = false
    @State private var isFindingEpisode = false

    private var actions: ReleaseActions { ReleaseActions(dependencies: dependencies, appState: appState) }

    var body: some View {
        let day = store.selected, releases = store.releases(on: day)
        let pictures = ReleasePictures(dependencies, appState)
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: day.title())
                        .font(AppType.font(size: 42, weight: 680))
                        .tracking(-0.8)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if !releases.isEmpty {
                        Text("calendar.releases \(releases.count)")
                            .font(AppType.font(size: 25, weight: AppType.Weight.control))
                            .foregroundStyle(.white.opacity(0.66))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if let first = releases.first {
                    main(first, pictures)
                    ForEach(releases.dropFirst()) { row($0, pictures) }
                } else if store.isLoaded {
                    empty(after: day)
                }
            }
            .frame(width: 510, alignment: .leading)
            .padding(.vertical, 6)
            .padding(.bottom, 50)
        }
        .scrollClipDisabled()
        .frame(height: 1030, alignment: .top)
        .focusSection()
        .onChange(of: focus) { _, now in if now != nil { area = .day } }
        .onChange(of: entering) { _, _ in focus = .main }
        .navigationDestination(isPresented: $isSettingUp) { SeerrSettingsView() }
    }

    private func main(_ release: Release, _ pictures: ReleasePictures) -> some View {
        let title = release.item.title, standing = release.standing(store.asked)
        return Color(white: 0.09)
            .frame(width: 510, height: 430)
            .overlay {
                AsyncCachedImage(url: pictures.large(release.item)) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.clear }
            }
            .overlay {
                LinearGradient(
                    stops: [.init(color: .black.opacity(0), location: 0.2), .init(color: Color(red: 0.02, green: 0.02, blue: 0.03).opacity(0.94), location: 0.86)],
                    startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: title)
                        .font(AppType.font(size: title.count > 18 ? 36 : 46, weight: AppType.Weight.display))
                        .tracking(-0.9)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    if let line = release.line {
                        Text(verbatim: line)
                            .font(AppType.font(size: 24, weight: AppType.Weight.control))
                            .foregroundStyle(.white.opacity(0.84))
                            .lineLimit(2)
                    }
                    HStack(spacing: 18) {
                        if let button = button(release, standing, pictures) { button.focused($focus, equals: .main) }
                        Button("home.hero.details") { open(CalendarDestination(entry: pictures.entry(release))) }
                            .buttonStyle(HomeHeroButtonStyle())
                            .focused($focus, equals: hasButton(release, standing) ? .details : .main)
                    }
                    .padding(.top, 14)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 26)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .id(release.id)
            .transition(.opacity)
    }

    private func hasButton(_ release: Release, _ standing: Release.State?) -> Bool {
        switch standing {
        case .ready: actions.canPlay(release)
        case .requested: true
        case .available: actions.canAsk(release)
        case nil: false
        }
    }

    private func button(_ release: Release, _ standing: Release.State?, _ pictures: ReleasePictures) -> AnyView? {
        guard let standing, hasButton(release, standing) else { return nil }
        switch standing {
        case .ready:
            return AnyView(Button {
                guard !isFindingEpisode else { return }
                isFindingEpisode = true
                Task {
                    open(await actions.play(release, pictures))
                    isFindingEpisode = false
                }
            } label: { Label("detail.play", systemImage: "play.fill") }
                .buttonStyle(HomeHeroButtonStyle(isPrimary: true)))
        case .requested:
            return AnyView(Button { actions.offer(release) } label: {
                Label { Text(verbatim: standing.title).foregroundStyle(Color(red: 1, green: 0.76, blue: 0.48)) } icon: {
                    Image(systemName: "clock").foregroundStyle(Color.Theme.nexusAmber)
                }
            }
            .buttonStyle(HomeHeroButtonStyle()))
        case .available:
            return AnyView(Button { ask(release) } label: { Label("catalog.button.request", systemImage: "plus") }
                .buttonStyle(HomeHeroButtonStyle(isPrimary: true)))
        }
    }

    private func ask(_ release: Release) { if !actions.ask(release) { isSettingUp = true } }

    private func row(_ release: Release, _ pictures: ReleasePictures) -> some View {
        let standing = release.standing(store.asked), entry = pictures.entry(release), poster = pictures.poster(release.item)
        let asks = standing == .available && actions.canAsk(release)
        return HStack(spacing: 12) {
            FocusableCard(
                action: { open(CalendarDestination(entry: entry)) }, exposesButtonSemantics: true, pressesAsButton: true
            ) { isFocused in
                HStack(spacing: 18) {
                    Color.white.opacity(0.06)
                        .frame(width: 54, height: 78)
                        .overlay {
                            AsyncCachedImage(url: poster) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.clear }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: release.item.title)
                            .font(AppType.font(size: 27, weight: 600))
                            .lineLimit(asks ? 2 : 1)
                            .minimumScaleFactor(0.85)
                        if let line = release.line {
                            Text(verbatim: line).font(AppType.cardSubtitle).foregroundStyle(.white.opacity(0.66)).lineLimit(1)
                        }
                        if let standing, standing != .available {
                            Text(verbatim: standing.title)
                                .font(AppType.font(size: 22, weight: 560))
                                .foregroundStyle(standing == .requested ? Color.Theme.nexusAmber : .white.opacity(0.72))
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 16).fill(Color(red: 0.11, green: 0.11, blue: 0.13).opacity(isFocused ? 0.94 : 0))
                }
                .overlay(MediaFocusRing(cornerRadius: 16, isFocused: isFocused))
                .artworkLight(ArtworkSource(poster, item: entry.card), isFocused: isFocused)
                .accessibilityElement(children: .combine)
            }
            .focused($focus, equals: .row(release.id))
            if asks {
                Button("catalog.button.request") { ask(release) }
                    .buttonStyle(CalendarChoiceStyle(isOn: true))
                    .focused($focus, equals: .ask(release.id))
                    .accessibilityLabel(Text(verbatim: "\(String(localized: "catalog.button.request")), \(release.item.title)"))
            }
        }
    }

    private func empty(after day: CalendarDay) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("calendar.empty").font(AppType.font(size: 34, weight: AppType.Weight.heading))
            if let next = store.nextUp(after: day) {
                Text("calendar.nextUp \(next.title) \(next.date.short())")
                    .font(AppType.body)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(.top, 20)
        .accessibilityElement(children: .combine)
    }
}
#endif
