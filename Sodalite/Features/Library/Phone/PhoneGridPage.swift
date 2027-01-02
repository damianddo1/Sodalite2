#if os(iOS)
import SwiftUI

/// Asks a grid to bring one card up. A new number asks again.
struct PhoneGridJump: Equatable {
    let index: Int
    let number: Int
}

/// The letters beside a grid that is in the order of its titles.
struct PhoneLetters {
    let letters: [String]
    let inUse: Set<String>?
    let rejected: (letter: String, attempt: Int)?
    let onLetter: (String) -> Void
    let onCommit: (String) -> Void
}

/// A full page of cards on the iPhone: its name, how many there are, and the cards, over the soft colors of
/// the first. No card glows here.
struct PhoneGridPage<Bar: View>: View {
    let title: String
    let count: Int?
    let cells: Int
    var isWide = false
    /// Nil for a card that is still on its way.
    let card: (Int) -> RowCard?
    let open: (Int) -> Void
    let menu: (Int, RowCard) -> GlassMenu?
    var appeared: (Int) -> Void = { _ in }
    var disappeared: (Int) -> Void = { _ in }
    var letters: PhoneLetters?
    var jump: PhoneGridJump?
    /// In the place of the cards.
    var status: AnyView?
    var foot: AnyView?
    @ViewBuilder var bar: Bar

    @State private var light = PhoneTitleLight()
    @State private var position = ScrollPosition()
    @State private var plan = PhoneGridPlan(columns: 3)
    @State private var offset = PhoneGridOffset()
    @State private var isScrolled = false
    @State private var ahead = PhonePicturesAhead()
    @Environment(\.dependencies) private var dependencies

    private var hasBar: Bool { Bar.self != EmptyView.self }

    var body: some View {
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry)
            let place = PhoneGridMetrics(
                size: space.size, insets: space.insets, window: PhoneLayout.windowInsets.top, margin: space.metrics.margin,
                buttons: PhoneLayout.windowButtons)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    heading(space).padding(.top, hasBar ? place.title : place.plainTitle)
                    if let status {
                        status.frame(maxWidth: .infinity, minHeight: max(200, space.size.height * 0.5))
                    } else {
                        cards(space, covered: hasBar ? place.bar.maxY : place.plainTitle - 10)
                    }
                    if let foot { foot.frame(maxWidth: .infinity).padding(.vertical, 24) }
                }
                .padding(.leading, space.metrics.margin)
                .padding(.trailing, space.metrics.margin + space.rail)
                .frame(width: space.size.width, alignment: .leading)
                .padding(.bottom, space.metrics.bottom + space.insets.bottom)
                .coordinateSpace(.named(Self.space))
            }
            .scrollPosition($position)
            // The letters keep the edge, and the scroll bar stands between them and the cards.
            .phoneScrollBar(
                space, top: hasBar ? place.title : place.plainTitle,
                beside: letters != nil && status == nil ? place.strip.trailing + PhoneLetterStrip.width : 0)
            .scrollEdgeEffectHidden(true, for: .top)
            .ignoresSafeArea()
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: {
                offset.value = $1
                ahead.offset = $1
                if isScrolled != ($1 > 40) { isScrolled = $1 > 40 }
            }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { offset.mover?.cancel() }
                if phase == .interacting || phase == .decelerating { offset.held = nil }
            }
            .onChange(of: space.size, initial: true) { old, new in
                ahead.height = new.height
                guard old != new else { return }
                hold()
            }
            .onChange(of: jump) { _, jump in
                guard let jump else { return }
                offset.held = jump.index
                go(to: jump.index)
            }
            .overlay(alignment: .top) { PhoneTopShade(isShown: isScrolled, metrics: space.metrics, isStrong: true) }
            .overlay(alignment: .topLeading) {
                if hasBar, !place.isInSystemBar {
                    bar
                        .environment(\.phoneBarHeight, place.bar.height)
                        .frame(maxWidth: place.bar.width, alignment: .leading)
                        .padding(.leading, place.bar.minX)
                        .padding(.top, place.bar.minY - max(0, (PhoneMetrics.touch - place.bar.height) / 2))
                        .ignoresSafeArea()
                }
            }
            .toolbar {
                if hasBar, place.isInSystemBar {
                    ToolbarItem(placement: .principal) {
                        bar
                            .environment(\.phoneBarHeight, place.bar.height)
                            .frame(width: place.bar.width, alignment: .leading)
                            .environment(\.colorScheme, .dark)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if let letters, status == nil {
                    PhoneLetterStrip(letters: letters)
                        .padding(place.strip)
                        .ignoresSafeArea()
                }
            }
        }
        .background { PhoneTitleGround(state: light, poster: card(0)?.pictures.first) }
        .foregroundStyle(.white)
        .hidesToolbarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.phonePicturesAhead, ahead)
        .onAppear { ahead.start(ImageAuth.snapshot(dependencies.sessionRegistry)) }
        .onDisappear { ahead.rest() }
        .keepsPhoneMarks()
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .tint(.white)
    }

    private static var space: String { "phoneGrid" }

    private func heading(_ space: PhonePageSpace) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: title)
                .phoneText(space.metrics.shape == .short ? .hero(27) : .pageTitle)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
            // Keeps its line while the number is not known, so the cards do not move.
            Text("library.bar.count \(count ?? 0)")
                .phoneText(.facts)
                .monospacedDigit()
                .opacity(count == nil ? 0 : 0.76)
                .accessibilityHidden(count == nil)
        }
    }

    // MARK: - Cards

    private func cards(_ space: PhonePageSpace, covered: CGFloat) -> some View {
        // The room for the letters is kept with every order, so nothing shifts when they come and go.
        let width = space.size.width - space.metrics.margin * 2 - space.rail - 10
        let line: CGFloat = space.metrics.isOpen ? 20 : 16
        let columns = isWide ? space.metrics.filling(width, isWide: true).columns : PhoneGridPlan.columns(
            width: width, poster: space.metrics.poster.width, spacing: space.metrics.spacing, shape: space.metrics.shape)
        let metrics = space.metrics.filling(width, columns: columns, isWide: isWide)
        let side = isWide ? metrics.wide.width : metrics.poster.width
        return LazyVGrid(
            columns: Array(repeating: GridItem(.fixed(side), spacing: metrics.spacing, alignment: .top), count: columns),
            alignment: .leading, spacing: line
        ) {
            ForEach(0..<cells, id: \.self) { index in
                cell(index, metrics)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if plan.card != $0 { plan.card = $0 } }
                    .onAppear {
                        appeared(index)
                        if index % columns == 0 { load(after: index, columns) }
                    }
                    .onDisappear {
                        disappeared(index)
                        if index % columns == 0 { ahead.remove(PhoneGridOffset.row(index)) }
                    }
            }
        }
        .padding(.top, 16)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).minY } action: { plan.top = $0 + 16 }
        .onChange(of: [CGFloat(columns), line, covered], initial: true) {
            var new = PhoneGridPlan(columns: columns, top: plan.top, card: plan.card, spacing: line)
            new.covered = covered
            // What was on top is read off the old measurements.
            if plan.card > 0, plan != new, offset.held == nil { offset.held = top }
            plan = new
        }
    }

    @ViewBuilder
    private func cell(_ index: Int, _ metrics: PhoneMetrics) -> some View {
        if let card = card(index) {
            PhoneCard(card: card, metrics: metrics, open: { open(index) }, menu: { menu(index, $0) })
        } else {
            let size = isWide ? metrics.wide : metrics.poster
            VStack(alignment: .leading, spacing: 0) {
                RoundedRectangle(cornerRadius: isWide ? PhoneMetrics.wideCorner : PhoneMetrics.posterCorner)
                    .fill(.white.opacity(0.07)).frame(width: size.width, height: size.height)
                if !isWide {
                    Text(verbatim: " ").phoneText(.cardTitle).padding(.top, 8)
                    Text(verbatim: " ").phoneText(.cardDetail)
                }
            }
            .accessibilityHidden(true)
        }
    }

    /// The pictures of the next lines, while the cards on screen load their own.
    private func load(after index: Int, _ columns: Int) {
        let next = (index + columns..<min(max(index + columns, cells), index + columns * 4)).map { card($0)?.pictures.first }
        ahead.set(PhoneGridOffset.row(index)) { $0 = .init(pictures: next, visible: next.count, top: .greatestFiniteMagnitude) }
    }

    // MARK: - Place

    /// Nil at the top of the page.
    private var top: Int? { offset.value > 40 ? plan.first(at: offset.value, of: cells) : nil }

    /// Opened, closed or turned: the line that was on top stays there, though it has other cards beside it.
    private func hold() {
        guard let index = offset.held ?? top else { return }
        offset.held = index
        go(to: index)
    }

    private func go(to index: Int) {
        offset.mover?.cancel()
        offset.mover = Task {
            for turn in 0..<6 {
                position.scrollTo(y: plan.offset(of: index))
                try? await Task.sleep(for: .milliseconds(turn < 3 ? 30 : 90))
                if Task.isCancelled { return }
            }
        }
    }
}

/// Written on every frame of a scroll, and read by no view.
@MainActor
private final class PhoneGridOffset {
    var value: CGFloat = 0
    /// The card that was on top before the phone was opened, closed or turned, until the next touch.
    var held: Int?
    var mover: Task<Void, Never>?

    static func row(_ index: Int) -> UUID {
        rows[index] ?? { let id = UUID(); rows[index] = id; return id }()
    }
    private static var rows: [Int: UUID] = [:]
}

extension EnvironmentValues {
    @Entry var phoneBarHeight: CGFloat = 48
}

extension PhoneMetrics {
    func filling(_ width: CGFloat, columns: Int, isWide: Bool) -> PhoneMetrics {
        let drawn = isWide ? wide : poster
        let side = max(1, ((width - spacing * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down))
        let card = CGSize(width: side, height: (side * drawn.height / drawn.width).rounded())
        var metrics = self
        if isWide { metrics.wide = card } else { metrics.poster = card }
        return metrics
    }
}

// MARK: - Letters

/// # and A to Z along the right edge. A tap or a drag brings up the titles of a letter, and the letter
/// under the finger shows large beside it.
private struct PhoneLetterStrip: View {
    /// Of the letters, and of their touch: the scroll bar beside them is held with a finger too.
    static let width: CGFloat = 18

    let letters: PhoneLetters
    @State private var dragged: String?

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height, step = height / CGFloat(max(1, letters.letters.count))
            VStack(spacing: 0) {
                ForEach(letters.letters, id: \.self) { letter in
                    Text(verbatim: letter)
                        .font(AppType.font(size: min(11, step * 0.72), weight: 640))
                        .opacity(dragged == letter ? 1 : letters.inUse?.contains(letter) != false ? 0.9 : 0.3)
                        .scaleEffect(dragged == letter ? 1.35 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .shadow(color: .black.opacity(0.7), radius: 3)
            .frame(width: Self.width)
            .overlay(alignment: .topLeading) {
                if let dragged, let index = letters.letters.firstIndex(of: dragged) {
                    Text(verbatim: dragged)
                        .font(AppType.font(size: 30, weight: 700))
                        .frame(width: 62, height: 62)
                        .background(Color(white: 0.16).opacity(0.96), in: Circle())
                        .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
                        .offset(x: -78, y: min(max(0, (CGFloat(index) + 0.5) * step - 31), max(0, height - 62)))
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let index = Int(value.location.y / max(1, step))
                        let letter = letters.letters[min(max(index, 0), letters.letters.count - 1)]
                        guard letter != dragged else { return }
                        dragged = letter
                        letters.onLetter(letter)
                    }
                    .onEnded { _ in
                        if let dragged { letters.onCommit(dragged) }
                        withAnimation(.easeOut(duration: 0.2)) { dragged = nil }
                    })
            .sensoryFeedback(.selection, trigger: dragged) { $1 != nil }
        }
        .frame(width: Self.width)
        .foregroundStyle(.white)
        .accessibilityElement()
        .accessibilityLabel(Text("library.alphabetRail.label"))
        .accessibilityAdjustableAction { direction in
            let all = letters.letters, now = spoken.flatMap(all.firstIndex(of:)) ?? 0
            let next = all[min(max(now + (direction == .increment ? 1 : -1), 0), all.count - 1)]
            spoken = next
            letters.onCommit(next)
        }
        .accessibilityValue(Text(verbatim: spoken ?? ""))
    }

    @State private var spoken: String?
}

// MARK: - The bar

/// One control of a bar over a grid. Its menu is Apple's own.
struct PhoneBarMenu: View {
    let control: LibraryFilterChoices.Control

    var body: some View {
        Menu {
            PhoneChoiceMenu(menu: control.menu)
        } label: {
            PhoneBarLabel(isSet: control.isSet) { Text(verbatim: control.title) }
        }
    }
}

struct PhoneBarLabel<Label: View>: View {
    var isSet = false
    @ViewBuilder let label: Label
    @Environment(\.phoneBarHeight) private var height

    var body: some View {
        label
            .phoneText(height < 44 ? .facts : .control)
            .fontWeight(isSet ? .bold : .medium)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.white.opacity(isSet ? 1 : 0.82))
            .padding(.horizontal, height < 44 ? 8.5 : 9)
            .frame(minWidth: 40, minHeight: max(height, PhoneMetrics.touch))
            .contentShape(Rectangle())
    }
}

/// A list of choices with Apple's own mark on the current one.
struct PhoneChoiceMenu: View {
    let menu: () -> GlassMenu

    var body: some View {
        let menu = menu()
        ForEach(menu.groups.indices, id: \.self) { group in
            Section {
                ForEach(menu.groups[group].indices, id: \.self) { index in
                    let item = menu.groups[group][index]
                    Toggle(isOn: Binding(get: { item.isChecked }, set: { _ in item.run() })) { Text(verbatim: item.title) }
                }
            } header: {
                if group == 0 { Text(verbatim: menu.title) }
            }
        }
    }
}

/// The glass a grid's controls lie on. It scrolls sideways where they do not fit.
struct PhoneGridBar<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.phoneBarHeight) private var height
    @State private var isLonger = false
    @State private var width: CGFloat = 300

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) { content }.padding(.horizontal, 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onScrollGeometryChange(for: Bool.self) {
            $0.contentSize.width - $0.contentOffset.x > $0.containerSize.width + 4
        } action: { isLonger = $1 }
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(isLonger ? 0 : 1)], startPoint: .leading, endPoint: .trailing).frame(width: 34)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(Capsule())
        .background { Color.clear.frame(height: height).appGlass(in: Capsule(), shade: 0.36) }
        // As wide as what is in it, up to the room there is.
        .frame(maxWidth: width)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
#endif
