#if os(iOS)
import SwiftUI

struct PhoneCalendarRef: Identifiable, Hashable { let id = 0 }

/// The release calendar on the iPhone, the folding iPhone and the iPad. The month, the day and the filter are
/// kept by the store, so folding, turning or resizing only moves them to other places.
struct PhoneCalendarPage: View {
    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var light = ArtworkLight.neutral
    @State private var opened: CalendarDestination?
    @State private var isSettingUp = false
    @State private var isFindingEpisode = false
    /// On the closed folding phone: the whole month in the place of the week.
    @State private var isMonthOpen = false
    @State private var isForward = true

    private var store: ReleaseCalendarStore { dependencies.releaseCalendar }
    private var pictures: ReleasePictures { ReleasePictures(dependencies, appState) }
    private var actions: ReleaseActions { ReleaseActions(dependencies: dependencies, appState: appState) }

    var body: some View {
        let poster = store.releases(on: store.selected).first.flatMap { pictures.poster($0.item) }
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry), metrics = PhoneCalendarMetrics(space)
            Group {
                switch metrics.layout {
                case .stack: stack(space, metrics)
                case .strip: strip(space, metrics)
                case .halves: halves(space, metrics)
                case .book: book(space, metrics)
                case .columns: columns(space, metrics)
                }
            }
            .frame(width: space.size.width, height: space.size.height, alignment: .topLeading)
            .ignoresSafeArea()
            .toolbar {
                if metrics.arrows == .bar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { turnMonth(-1) } label: { Image(systemName: "chevron.left") }
                            .accessibilityLabel(Text("calendar.previousMonth"))
                        Button { turnMonth(1) } label: { Image(systemName: "chevron.right") }
                            .accessibilityLabel(Text("calendar.nextMonth"))
                    }
                }
            }
        }
        .background { PhonePicturedGround(art: nil, light: light, height: 0, isDimmed: false) }
        .task(id: poster) { await takeLight(of: poster) }
        .foregroundStyle(.white)
        .hidesToolbarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onChange(of: scenePhase) { _, phase in if phase == .active { store.wake() } }
        .detailCover(item: $opened) { CalendarDestinationView(destination: $0) }
        .navigationDestination(isPresented: $isSettingUp) { SeerrSettingsView() }
    }

    // MARK: - Where things stand

    private func stack(_ space: PhonePageSpace, _ metrics: PhoneCalendarMetrics) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                month(metrics)
                turning(day(metrics))
            }
            .padding(.top, metrics.keepsHead ? 6 : metrics.top)
            .padding(.leading, metrics.leading)
            .padding(.trailing, metrics.trailing)
            .padding(.bottom, space.metrics.bottom + space.insets.bottom)
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .mask {
            VStack(spacing: 0) {
                if metrics.keepsHead { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8) }
                Color.black
            }
        }
        .padding(.top, metrics.keepsHead ? metrics.top + PhoneMetrics.touch : 0)
        .overlay(alignment: .topLeading) {
            if metrics.keepsHead {
                head(metrics)
                    .padding(.top, metrics.top)
                    .padding(.leading, metrics.leading)
                    .padding(.trailing, metrics.trailing)
            }
        }
    }

    private func strip(_ space: PhonePageSpace, _ metrics: PhoneCalendarMetrics) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Button { withAnimation(move) { isMonthOpen.toggle() } } label: {
                        HStack(spacing: 8) {
                            Text(verbatim: store.month.name()).phoneText(.hero(metrics.name)).lineLimit(1).minimumScaleFactor(0.7)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white.opacity(0.7))
                                .rotationEffect(.degrees(isMonthOpen ? 180 : 0))
                        }
                        .frame(minHeight: PhoneMetrics.touch)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "\(store.month.name()) \(String(store.month.year))"))
                    .accessibilityHint(Text(isMonthOpen ? "calendar.showWeek" : "calendar.showMonth"))
                    Spacer(minLength: 0)
                    if isMonthOpen { monthArrows } else { dayArrows }
                }
                if isMonthOpen {
                    filters
                    VStack(spacing: 6) {
                        weekdays(metrics)
                        PhoneCalendarDays(store: store, metrics: metrics, glow: glow) { pick($0) }
                    }
                    .transition(.opacity)
                } else {
                    week(metrics).transition(.opacity)
                }
                turning(day(metrics))
            }
            .padding(.top, metrics.top)
            .padding(.leading, metrics.leading)
            .padding(.trailing, metrics.trailing)
            .padding(.bottom, space.metrics.bottom + space.insets.bottom)
        }
        .scrollEdgeEffectHidden(true, for: .top)
    }

    private func halves(_ space: PhonePageSpace, _ metrics: PhoneCalendarMetrics) -> some View {
        let releases = store.releases(on: store.selected)
        return ZStack(alignment: .topLeading) {
            month(metrics)
                .frame(width: metrics.width, alignment: .topLeading)
                .padding(.top, metrics.top)
                .padding(.leading, metrics.leading)
            Group {
                if let first = releases.first, releases.count == 1 {
                    // Alone, it takes the whole half.
                    VStack(alignment: .leading, spacing: 12) {
                        heading
                        hero(first, metrics, height: metrics.hero - 62)
                    }
                } else {
                    HStack(alignment: .top, spacing: 22) {
                        if let first = releases.first {
                            hero(first, metrics, height: metrics.hero)
                                .frame(width: 290)
                        }
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 12) {
                                heading
                                rest(releases, metrics)
                            }
                            .padding(.bottom, space.metrics.bottom + space.insets.bottom)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
            }
            .id(store.selected)
            .transition(.opacity)
            .animation(move, value: store.selected)
            .contentShape(Rectangle())
            .modifier(CalendarSwipe(turn: turn))
            .padding(.leading, metrics.leading)
            .padding(.trailing, metrics.trailing)
            .padding(.top, metrics.day)
        }
    }

    private func columns(_ space: PhonePageSpace, _ metrics: PhoneCalendarMetrics) -> some View {
        HStack(alignment: .top, spacing: metrics.day - metrics.leading - metrics.width) {
            ScrollView(.vertical, showsIndicators: false) {
                month(metrics)
                    .padding(.top, metrics.top)
                    .padding(.bottom, space.metrics.bottom + space.insets.bottom)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectHidden(true, for: .top)
            // The light of the open day goes past the edge of the month.
            .scrollClipDisabled()
            .frame(width: metrics.width)
            ScrollView(.vertical, showsIndicators: false) {
                turning(day(metrics))
                    .padding(.top, metrics.top)
                    .padding(.bottom, space.metrics.bottom + space.insets.bottom)
            }
            .scrollEdgeEffectHidden(true, for: .top)
        }
        .padding(.leading, metrics.leading)
        .padding(.trailing, metrics.trailing)
    }

    /// Two pages. Nothing to read or press is on the crease or under the bar at the side.
    private func book(_ space: PhonePageSpace, _ metrics: PhoneCalendarMetrics) -> some View {
        ZStack(alignment: .topLeading) {
            month(metrics)
                .frame(width: metrics.width, alignment: .topLeading)
                .padding(.top, metrics.top)
                .padding(.leading, metrics.leading)
            ZStack {
                PhoneCalendarLeaf(
                    store: store, day: store.selected, metrics: metrics, pictures: pictures, actions: actions,
                    dayArrows: AnyView(dayArrows), open: open, play: play, ask: ask, jump: pick)
                    .id(store.selected)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .modifier(active: CalendarPageTurn(amount: 1), identity: CalendarPageTurn(amount: 0)),
                        // The page underneath waits until it is covered.
                        removal: .opacity.animation(.linear(duration: 0.1).delay(0.45))))
            }
            .frame(width: space.size.width - metrics.day, height: space.size.height)
            .animation(move, value: store.selected)
            .clipped()
            .contentShape(Rectangle())
            .modifier(CalendarSwipe(turn: turn))
            .offset(x: metrics.day)
        }
    }

    // MARK: - The month

    private func month(_ metrics: PhoneCalendarMetrics) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if metrics.isOneLine {
                HStack(spacing: 4) {
                    // As wide as the longest month, so that the arrows stay under the finger.
                    ZStack(alignment: .leading) {
                        ForEach(0..<12, id: \.self) { name(store.month.adding($0), metrics) }.hidden()
                        name(store.month, metrics)
                    }
                    monthArrows.padding(.leading, 6)
                    Spacer(minLength: 8)
                    filters
                }
            } else {
                if !metrics.keepsHead { head(metrics) }
                if metrics.arrows == .filters {
                    HStack(spacing: 4) {
                        filters
                        Spacer(minLength: 0)
                        monthArrows
                    }
                } else {
                    filters
                }
            }
            VStack(spacing: 6) {
                weekdays(metrics)
                PhoneCalendarDays(store: store, metrics: metrics, glow: glow) { pick($0) }
            }
            .padding(.top, 2)
        }
    }

    private func head(_ metrics: PhoneCalendarMetrics) -> some View {
        HStack(spacing: 4) {
            name(store.month, metrics)
                .padding(.leading, metrics.nameInset)
                // The two arrows in the system's bar.
                .padding(.trailing, metrics.arrows == .bar ? 96 : 0)
            Spacer(minLength: 0)
            if metrics.arrows == .name { monthArrows }
        }
        .frame(minHeight: PhoneMetrics.touch)
    }

    private func name(_ month: CalendarMonth, _ metrics: PhoneCalendarMetrics) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: month.name()).phoneText(.hero(metrics.name))
            Text(verbatim: String(month.year)).phoneText(.wideTitle).foregroundStyle(.white.opacity(0.6))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var monthArrows: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", "calendar.previousMonth") { turnMonth(-1) }
            arrow("chevron.right", "calendar.nextMonth") { turnMonth(1) }
        }
    }

    private func turnMonth(_ step: Int) { withAnimation(move) { store.turnMonth(step) } }

    private var dayArrows: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", "calendar.previousDay") { turn(-1) }
            arrow("chevron.right", "calendar.nextDay") { turn(1) }
        }
    }

    private func arrow(_ symbol: String, _ label: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.14), in: Circle())
                .frame(width: PhoneMetrics.touch, height: PhoneMetrics.touch)
                .contentShape(Rectangle())
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityLabel(Text(label))
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            segments
            ScrollView(.horizontal, showsIndicators: false) { segments }
        }
    }

    private var segments: some View {
        HStack(spacing: 0) {
            ForEach(ReleaseFilter.allCases, id: \.self) { filter in
                let isOn = store.filter == filter
                Button { store.show(filter) } label: {
                    Text(verbatim: filter.title)
                        .phoneText(.facts)
                        .fontWeight(isOn ? .semibold : .medium)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 13)
                        .frame(minHeight: 32)
                        .background { if isOn { Capsule().fill(.white.opacity(0.2)) } }
                        .opacity(isOn ? 1 : 0.78)
                        .frame(minHeight: PhoneMetrics.touch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background { Color.clear.appGlass(in: Capsule(), shade: 0.2, isDrawn: true).padding(.vertical, 2) }
    }

    private func weekdays(_ metrics: PhoneCalendarMetrics) -> some View {
        let sunday = store.month.first.adding(-store.month.first.weekday)
        return HStack(spacing: metrics.gap) {
            ForEach(0..<7, id: \.self) { index in
                Text(verbatim: metrics.style.title == nil ? sunday.adding(index).weekdayLetter() : sunday.adding(index).weekdayShort())
                    .font(AppType.font(size: 12, weight: 560))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }

    private func week(_ metrics: PhoneCalendarMetrics) -> some View {
        let sunday = store.selected.adding(-store.selected.weekday)
        return HStack(spacing: metrics.gap) {
            ForEach(0..<7, id: \.self) { index in
                PhoneCalendarCell(
                    store: store, day: sunday.adding(index), style: metrics.style, pictures: pictures, glow: glow,
                    weekday: sunday.adding(index).weekdayLetter()) { pick($0) }
                    .frame(height: 68)
            }
        }
    }

    private var glow: Color { light.one.color }

    /// The page stands in the light of the day's first title.
    private func takeLight(of poster: URL?) async {
        var found = ArtworkLight.neutral
        if let poster {
            await ImageCache.prefetch([poster], auth: ImageAuth.snapshot(dependencies.sessionRegistry))
            guard let reading = await PhoneGlow.reading(of: [poster], card: nil) else { return }
            found = reading.light
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.5)) { light = found }
    }

    // MARK: - The day

    private func turning(_ content: some View) -> some View {
        ZStack(alignment: .topLeading) {
            content
                .id(store.selected)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .offset(x: isForward ? 40 : -40).combined(with: .opacity), removal: .opacity))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(move, value: store.selected)
        .contentShape(Rectangle())
        .modifier(CalendarSwipe(turn: turn))
    }

    private func day(_ metrics: PhoneCalendarMetrics) -> some View {
        let releases = store.releases(on: store.selected)
        return VStack(alignment: .leading, spacing: 12) {
            heading
            if let first = releases.first { hero(first, metrics, height: metrics.hero) }
            rest(releases, metrics)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heading: some View {
        PhoneCalendarHeading(day: store.selected, count: store.releases(on: store.selected).count)
    }

    @ViewBuilder
    private func rest(_ releases: [Release], _ metrics: PhoneCalendarMetrics) -> some View {
        if releases.isEmpty {
            PhoneCalendarEmpty(store: store, day: store.selected, jump: pick)
        } else {
            ForEach(releases.dropFirst()) { release in
                PhoneCalendarRow(
                    release: release, standing: release.standing(store.asked), poster: pictures.poster(release.item),
                    size: metrics.row, canAsk: actions.canAsk(release), open: { open(release) }, ask: { ask(release) })
            }
        }
    }

    private func hero(_ release: Release, _ metrics: PhoneCalendarMetrics, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        return Color(white: 0.09)
            .frame(height: height)
            .overlay {
                AsyncCachedImage(url: pictures.large(release.item)) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.clear }
            }
            .overlay { PhoneCalendarShade() }
            .clipShape(shape)
            .contentShape(shape)
            .onTapGesture { open(release) }
            .overlay(alignment: .bottomLeading) {
                PhoneCalendarTitle(
                    release: release, standing: release.standing(store.asked), size: metrics.title, actions: actions,
                    open: { open(release) }, play: { play(release) }, ask: { ask(release) })
                    .padding(16)
            }
            .overlay { shape.strokeBorder(.white.opacity(0.1), lineWidth: 0.5).allowsHitTesting(false) }
    }

    // MARK: - Doing

    private var move: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.55) }

    private func pick(_ day: CalendarDay) {
        isForward = day > store.selected
        withAnimation(move) { store.select(day) }
    }

    private func turn(_ step: Int) {
        isForward = step > 0
        Task { await store.turnDay(step) }
    }

    private func open(_ release: Release) { opened = CalendarDestination(entry: pictures.entry(release)) }

    private func ask(_ release: Release) {
        if release.standing(store.asked) == .requested { return actions.offer(release) }
        if !actions.ask(release) { isSettingUp = true }
    }

    private func play(_ release: Release) {
        guard !isFindingEpisode else { return }
        isFindingEpisode = true
        Task {
            opened = await actions.play(release, pictures)
            isFindingEpisode = false
        }
    }
}

// MARK: - The days

private struct PhoneCalendarDays: View {
    let store: ReleaseCalendarStore
    let metrics: PhoneCalendarMetrics
    let glow: Color
    let pick: (CalendarDay) -> Void

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies

    var body: some View {
        let month = store.month, pictures = ReleasePictures(dependencies, appState)
        let height = (metrics.grid - metrics.gap * CGFloat(month.weeks - 1)) / CGFloat(month.weeks)
        let style = {
            var style = metrics.style
            // Its number and two lines of its title have to fit over each other.
            if let title = style.title, height < style.number + title * 2.9 + style.inset * 2 { style.titleLines = 1 }
            return style
        }()
        VStack(spacing: metrics.gap) {
            ForEach(0..<month.weeks, id: \.self) { week in
                HStack(spacing: metrics.gap) {
                    ForEach(0..<7, id: \.self) { weekday in
                        let day = month.first.adding(week * 7 + weekday - month.first.weekday)
                        if month.contains(day) {
                            PhoneCalendarCell(store: store, day: day, style: style, pictures: pictures, glow: glow, pick: pick)
                        } else {
                            Color.clear.accessibilityHidden(true)
                        }
                    }
                }
                .frame(height: height)
                .zIndex(month.week(of: store.selected) == week && month.contains(store.selected) ? 1 : 0)
            }
        }
        .id(month)
        .transition(.opacity)
        .overlay {
            if store.isInTrouble {
                PhoneTrouble(text: Text("calendar.unavailable")) { await store.retry() }
                    .padding(.vertical, 24)
                    .background(Color(red: 0.07, green: 0.07, blue: 0.09).opacity(0.94), in: RoundedRectangle(cornerRadius: 24))
            } else if !store.isLoaded {
                NexusLoader(.inline)
            }
        }
    }
}

private struct PhoneCalendarCell: View {
    let store: ReleaseCalendarStore
    let day: CalendarDay
    let style: CalendarDayStyle
    let pictures: ReleasePictures
    let glow: Color
    var weekday: String?
    let pick: (CalendarDay) -> Void

    var body: some View {
        let releases = store.releases(on: day), isOn = day == store.selected
        let shape = RoundedRectangle(cornerRadius: style.corner)
        Button { pick(day) } label: {
            CalendarDayFace(
                day: day, release: releases.first, count: releases.count,
                url: releases.first.flatMap { pictures.day($0.item, isWide: style.isWide) },
                isToday: day == store.today, isPast: day < store.today, style: style, weekday: weekday)
                .equatable()
                .overlay { if isOn { shape.strokeBorder(.white.opacity(0.95), lineWidth: 2) } }
                // The light is around the day, not in it, also where the day has no picture to cover it.
                .background { if isOn { shape.fill(Color(red: 0.11, green: 0.11, blue: 0.13)) } }
                .background { if isOn { shape.fill(glow).blur(radius: 13).opacity(0.9) } }
                .contentShape(shape)
        }
        .buttonStyle(PhonePressStyle())
        .zIndex(isOn ? 1 : 0)
        .accessibilityLabel(Text(verbatim: store.spoken(day)))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Pieces of a day

private struct PhoneCalendarHeading: View {
    let day: CalendarDay
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: day.title()).phoneText(.hero(21)).lineLimit(1).minimumScaleFactor(0.7)
            if count > 0 { Text("calendar.releases \(count)").phoneText(.facts).foregroundStyle(.white.opacity(0.7)) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PhoneCalendarShade: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0), location: 0.2),
                .init(color: Color(red: 0.02, green: 0.02, blue: 0.03).opacity(0.92), location: 0.96),
            ], startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }
}

/// The large title with its line and its one button.
private struct PhoneCalendarTitle: View {
    let release: Release
    let standing: Release.State?
    let size: CGFloat
    let actions: ReleaseActions
    let open: () -> Void
    let play: () -> Void
    let ask: () -> Void

    var body: some View {
        let title = release.item.title
        VStack(alignment: .leading, spacing: 4) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title)
                        .phoneText(.hero(title.count > 18 ? (size * 0.78).rounded() : size))
                        .lineLimit(3)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.leading)
                    if let line = release.line {
                        Text(verbatim: line).phoneText(.control).foregroundStyle(.white.opacity(0.86)).multilineTextAlignment(.leading)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            button.padding(.top, 8)
        }
    }

    @ViewBuilder
    private var button: some View {
        switch standing {
        case .ready where actions.canPlay(release):
            Button(action: play) { Label("detail.play", systemImage: "play.fill") }
                .buttonStyle(PhoneMainButtonStyle(height: 44, grows: false))
        case .ready:
            Text("request.season.inLibrary").phoneText(.control).foregroundStyle(.white.opacity(0.76))
        case .requested:
            Button(action: ask) {
                Label { Text("discovery.mark.requested").foregroundStyle(Color(red: 1, green: 0.76, blue: 0.48)) } icon: {
                    Image(systemName: "clock").foregroundStyle(Color.Theme.nexusAmber)
                }
            }
            .buttonStyle(PhoneMainButtonStyle(height: 44, grows: false, isPrimary: false))
        case .available where actions.canAsk(release):
            Button(action: ask) { Label("catalog.button.request", systemImage: "plus") }
                .buttonStyle(PhoneMainButtonStyle(height: 44, grows: false))
        case .available, nil: EmptyView()
        }
    }
}

private struct PhoneCalendarRow: View {
    let release: Release
    let standing: Release.State?
    let poster: URL?
    let size: CGSize
    let canAsk: Bool
    let open: () -> Void
    let ask: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Color.white.opacity(0.08)
                        .frame(width: size.width, height: size.height)
                        .overlay {
                            AsyncCachedImage(url: poster) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.clear }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: release.item.title).phoneText(.wideTitle).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if let line = release.line {
                            Text(verbatim: line).phoneText(.cardDetail).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PhonePressStyle())
            switch standing {
            case .available where canAsk:
                Button("catalog.button.request", action: ask)
                    .phoneText(.facts)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 13)
                    .frame(minHeight: 32)
                    .background(.white.opacity(0.17), in: Capsule())
                    .frame(minHeight: PhoneMetrics.touch)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "\(String(localized: "catalog.button.request")), \(release.item.title)"))
            case .ready, .requested:
                Text(verbatim: standing?.title ?? "")
                    .phoneText(.facts)
                    .foregroundStyle(standing == .requested ? Color.Theme.nexusAmber : .white.opacity(0.74))
                    .lineLimit(1)
                    .fixedSize()
            case .available, nil: EmptyView()
            }
        }
        .frame(minHeight: size.height)
    }
}

private struct PhoneCalendarEmpty: View {
    let store: ReleaseCalendarStore
    let day: CalendarDay
    let jump: (CalendarDay) -> Void

    var body: some View {
        if store.isLoaded {
            VStack(alignment: .leading, spacing: 6) {
                Text("calendar.empty").phoneText(.rowTitle)
                if let next = store.nextUp(after: day) {
                    Button { jump(next.date) } label: {
                        Text("calendar.nextUp \(next.title) \(next.date.short())")
                            .phoneText(.body)
                            .foregroundStyle(.white.opacity(0.76))
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: PhoneMetrics.touch, alignment: .topLeading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - The right page of the open book

private struct PhoneCalendarLeaf: View {
    let store: ReleaseCalendarStore
    /// Its own, so that the page being turned away keeps what was on it.
    let day: CalendarDay
    let metrics: PhoneCalendarMetrics
    let pictures: ReleasePictures
    let actions: ReleaseActions
    let dayArrows: AnyView
    let open: (Release) -> Void
    let play: (Release) -> Void
    let ask: (Release) -> Void
    let jump: (CalendarDay) -> Void
    @State private var restHeight: CGFloat = 0

    var body: some View {
        let releases = store.releases(on: day)
        ZStack(alignment: .topLeading) {
            Color.Theme.phoneGround
            if let first = releases.first {
                Color.clear
                    .overlay {
                        AsyncCachedImage(url: pictures.large(first.item)) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.clear }
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture { open(first) }
            }
            shades
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    PhoneCalendarHeading(day: day, count: releases.count)
                    Spacer(minLength: 8)
                    dayArrows
                }
                if let first = releases.first {
                    Spacer(minLength: 12)
                    PhoneCalendarTitle(
                        release: first, standing: first.standing(store.asked), size: metrics.title, actions: actions,
                        open: { open(first) }, play: { play(first) }, ask: { ask(first) })
                    if releases.count > 1 {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 10) {
                                ForEach(releases.dropFirst()) { release in
                                    PhoneCalendarRow(
                                        release: release, standing: release.standing(store.asked), poster: pictures.poster(release.item),
                                        size: metrics.row, canAsk: actions.canAsk(release), open: { open(release) }, ask: { ask(release) })
                                }
                            }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { restHeight = $0 }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        // Four titles under the first; a longer day scrolls.
                        .frame(height: min(restHeight, 272))
                        // It would draw on under the edge of the page.
                        .mask {
                            VStack(spacing: 0) {
                                Color.black
                                if restHeight > 272 {
                                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18)
                                }
                            }
                        }
                        .padding(.top, 16)
                    }
                } else {
                    PhoneCalendarEmpty(store: store, day: day, jump: jump).padding(.top, 26)
                    Spacer(minLength: 0)
                }
            }
            .padding(.top, metrics.top + 6)
            .padding(.leading, 30)
            .padding(.trailing, metrics.trailing)
            .padding(.bottom, 26)
        }
    }

    private var shades: some View {
        let ground = Color(red: 0.02, green: 0.02, blue: 0.03)
        return ZStack {
            LinearGradient(
                stops: [
                    .init(color: ground.opacity(0.72), location: 0), .init(color: ground.opacity(0.1), location: 0.24),
                    .init(color: ground.opacity(0.24), location: 0.42), .init(color: ground.opacity(0.93), location: 0.8),
                ], startPoint: .top, endPoint: .bottom)
            LinearGradient(
                stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0), location: 0.09)],
                startPoint: .leading, endPoint: .trailing)
        }
        .allowsHitTesting(false)
    }
}

private struct CalendarPageTurn: ViewModifier {
    /// 1 where the page still stands up from the crease.
    let amount: Double

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(-38 * amount), axis: (x: 0, y: 1, z: 0), anchor: .leading, perspective: 0.6)
            .opacity(1 - 0.7 * amount)
    }
}

/// A swipe over the day leads to the next or the last day with releases. Scrolling stays as it is.
private struct CalendarSwipe: ViewModifier {
    let turn: (Int) -> Void

    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { drag in
                let way = drag.translation
                guard abs(way.width) > 50, abs(way.width) > abs(way.height) * 1.8 else { return }
                turn(way.width < 0 ? 1 : -1)
            })
    }
}
#endif
