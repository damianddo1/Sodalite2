#if os(iOS)
import SwiftUI

struct PhonePickRef: Identifiable, Hashable { let id = 0 }

/// Help Me Pick on the iPhone: every question on one page, each of which can be left out. The picks come on a
/// page of their own, so Back leads to the answers as they were.
struct PhonePickPage: View {
    private struct Asked: Identifiable, Hashable {
        let answers: PickAnswers
        var id: PickAnswers { answers }
    }

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var answers = PickAnswers()
    @State private var asked: Asked?

    private var store: DiscoveryStore { dependencies.discoveryStore }

    var body: some View {
        let moods = PickAnswers.moods(on: store.screenPage(.discover, for: appState.cacheIdentity))
        let tiles = moods?.tiles.filter { $0.rowId != nil } ?? []
        let light = tiles.first { $0.rowId == answers.moods.first } ?? tiles.first
        PhonePickFrame(poster: light.flatMap(picture)) { space, metrics in
            if space.metrics.shape == .openWide {
                // One side of the fold for the questions, the other for the moods.
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        heading(metrics)
                        kinds(metrics)
                        times(metrics)
                        show(metrics)
                    }
                    .frame(width: space.size.width / 2 - space.metrics.margin - 28, alignment: .leading)
                    Spacer(minLength: 0)
                    if !tiles.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            moodTitle(metrics)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                                ForEach(tiles) { mood($0, metrics, width: nil) }
                            }
                        }
                        .padding(.top, -14)
                        .frame(width: space.size.width / 2 - space.rail - 40)
                    }
                }
            } else {
                heading(metrics)
                kinds(metrics)
                if !tiles.isEmpty {
                    moodTitle(metrics)
                    if space.metrics.isPad {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                            ForEach(tiles) { mood($0, metrics, width: nil) }
                        }
                    } else {
                        moodRows(tiles, space, metrics)
                    }
                }
                times(metrics)
                show(metrics)
            }
        }
        .detailCover(item: $asked) { asked in
            PhonePicksPage(answers: asked.answers) {
                answers = PickAnswers()
                self.asked = nil
            }
        }
        .onAppear { if moods == nil { store.pageAppears(.discover, for: appState.cacheIdentity) } }
    }

    private func picture(_ tile: DiscoveryTile) -> URL? {
        DiscoveryArtwork(images: dependencies.jellyfinImageService).tile(tile, serverID: appState.cacheIdentity?.serverID ?? "")
    }

    private func heading(_ metrics: PhonePickMetrics) -> some View {
        PhonePickHeading(title: "pick.title", detail: "pick.phone.detail", metrics: metrics)
    }

    private func title(_ text: LocalizedStringKey, detail: LocalizedStringKey? = nil, _ metrics: PhonePickMetrics) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(text).phoneText(metrics.isSmall ? .wideTitle : .hero(18)).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).phoneText(.cardDetail).opacity(0.68) }
        }
        .padding(.top, metrics.above)
        .padding(.bottom, metrics.isSmall ? 8 : 10)
    }

    // MARK: - Movie or show

    private func kinds(_ metrics: PhonePickMetrics) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title("pick.kind.title", metrics)
            HStack(spacing: 10) {
                kind(.movie, "pick.kind.movie", "film", metrics)
                kind(.series, "pick.kind.show", "tv", metrics)
                kind(.any, "pick.kind.either", "square.stack", metrics)
            }
        }
    }

    private func kind(
        _ kind: PickAnswers.Kind, _ title: LocalizedStringKey, _ symbol: String, _ metrics: PhonePickMetrics
    ) -> some View {
        let isOn = answers.kind == kind
        return Button { answers.kind = isOn ? nil : kind } label: {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: metrics.isSmall ? 18 : 21, weight: .medium)).frame(height: 22)
                Text(title).phoneText(metrics.isSmall ? .facts : .control).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: metrics.isSmall ? 66 : 84)
            .modifier(PhonePickFace(isOn: isOn, shape: RoundedRectangle(cornerRadius: metrics.isSmall ? 18 : 21)))
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Moods

    private func moodTitle(_ metrics: PhonePickMetrics) -> some View {
        title("pick.mood.title", detail: "pick.phone.moods", metrics)
    }

    /// Two lines that scroll sideways to the edge of the screen.
    private func moodRows(_ tiles: [DiscoveryTile], _ space: PhonePageSpace, _ metrics: PhonePickMetrics) -> some View {
        let width: CGFloat = metrics.isSmall ? 134 : 156
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed((width * 9 / 16).rounded()), spacing: 10), count: 2), spacing: 10) {
                ForEach(tiles) { mood($0, metrics, width: width) }
            }
            .padding(.vertical, 3)
        }
        .contentMargins(.leading, metrics.leading, for: .scrollContent)
        .contentMargins(.trailing, space.metrics.margin, for: .scrollContent)
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
            }
        }
        .padding(.leading, -metrics.leading)
        .padding(.trailing, space.rail - metrics.trailing)
        .padding(.vertical, -3)
    }

    private func mood(_ tile: DiscoveryTile, _ metrics: PhonePickMetrics, width: CGFloat?) -> some View {
        let id = tile.rowId ?? "", isOn = answers.moods.contains(id)
        let shape = RoundedRectangle(cornerRadius: 15)
        return Button { answers.toggle(mood: id) } label: {
            Color.clear
                .aspectRatio(width == nil ? 1.72 : 16.0 / 9, contentMode: .fit)
                .frame(width: width)
                .background {
                    AsyncCachedImage(url: picture(tile)) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: {
                        Rectangle().fill(Color.Theme.surface)
                    }
                }
                .overlay {
                    LinearGradient(colors: [.black.opacity(0.08), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .bottomLeading) {
                    Text(verbatim: tile.title)
                        .phoneText(.control)
                        .fontWeight(.semibold)
                        .lineLimit(2).minimumScaleFactor(0.6)
                        .multilineTextAlignment(.leading)
                        .shadow(color: .black.opacity(0.6), radius: 4, y: 1)
                        .padding(.horizontal, 11)
                        .padding(.bottom, 9)
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(isOn ? 1 : 0.2), lineWidth: isOn ? 2.5 : 0.5) }
                .overlay(alignment: .topTrailing) {
                    if isOn {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(PhoneMainButtonStyle.ink)
                            .frame(width: 22, height: 22)
                            .background(.white, in: Circle())
                            .padding(9)
                    }
                }
                // Two is the most: the rest step back once both are picked.
                .opacity(isOn || answers.moods.count < PickAnswers.mostMoods ? 1 : 0.42)
                .contentShape(shape)
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityLabel(Text(verbatim: tile.title))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Length and time

    private func times(_ metrics: PhonePickMetrics) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title("pick.phone.length", metrics)
            chips(PickAnswers.Length.allCases, picked: answers.length, metrics, name: \.title) { answers.length = $0 }
            title("pick.phone.era", metrics)
            chips(PickAnswers.Era.allCases, picked: answers.era, metrics, name: \.title) { answers.era = $0 }
        }
    }

    /// Picking the marked one again takes it back.
    private func chips<Value: Hashable>(
        _ values: [Value], picked: Value?, _ metrics: PhonePickMetrics, name: @escaping (Value) -> LocalizedStringKey,
        onPick: @escaping (Value?) -> Void
    ) -> some View {
        let height: CGFloat = metrics.isSmall ? 35 : 40
        return FlowLayout(alignment: .leading, spacing: metrics.isSmall ? 6 : 8) {
            ForEach(values, id: \.self) { value in
                let isOn = picked == value
                Button { onPick(isOn ? nil : value) } label: {
                    Text(name(value))
                        .phoneText(metrics.isTight ? .facts : .control)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, metrics.isSmall ? 11 : metrics.isTight ? 13 : 16)
                        .frame(minHeight: height)
                        .modifier(PhonePickFace(isOn: isOn, shape: Capsule()))
                        .padding(.vertical, max(0, (PhoneMetrics.touch - height) / 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PhonePressStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.vertical, -max(0, (PhoneMetrics.touch - height) / 2))
    }

    private func show(_ metrics: PhonePickMetrics) -> some View {
        Button { asked = Asked(answers: answers) } label: { Text("pick.show") }
            .buttonStyle(PhoneMainButtonStyle(height: metrics.isSmall ? 40 : 48, grows: metrics.isTight, minimum: 168))
            .padding(.top, metrics.isSmall ? 17 : 28)
    }
}

/// White once it is picked, glass before.
private struct PhonePickFace<S: InsettableShape>: ViewModifier {
    let isOn: Bool
    let shape: S

    func body(content: Content) -> some View {
        if isOn {
            content.foregroundStyle(PhoneMainButtonStyle.ink).background(.white.opacity(0.93), in: shape)
        } else {
            content.foregroundStyle(.white).appGlass(in: shape, shade: 0.12, isDrawn: true)
        }
    }
}

// MARK: - The page

struct PhonePickMetrics: Equatable {
    let top: CGFloat
    let leading: CGFloat
    let trailing: CGFloat
    /// Over each question.
    let above: CGFloat
    let isSmall: Bool
    /// Where the choices of a question only just fit side by side.
    let isTight: Bool

    init(_ space: PhonePageSpace) {
        let metrics = PhoneBrowseMetrics(space), shape = space.metrics.shape
        isSmall = shape == .short
        isTight = isSmall || shape == .tall
        above = isSmall ? 17 : 24
        top = shape == .openTall ? 58 : metrics.pushed
        // Held upright and open, the page begins beside the Back button.
        // On an iPad it is a column in the middle.
        let column: CGFloat? = switch shape { case .padTall: 720; case .padWide: 840; default: nil }
        let side = column.map { max(space.metrics.margin, ((space.size.width - $0) / 2).rounded()) }
        leading = side ?? (shape == .openTall ? 84 : space.metrics.margin)
        trailing = side ?? (shape == .openTall ? 84 : space.metrics.margin + space.rail)
    }
}

struct PhonePickHeading: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey?
    let metrics: PhonePickMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).phoneText(metrics.isSmall ? .hero(27) : .pageTitle).accessibilityAddTraits(.isHeader)
            if let detail { Text(detail).phoneText(.body).opacity(0.74) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct PhonePickFrame<Content: View>: View {
    let poster: URL?
    @ViewBuilder let content: (PhonePageSpace, PhonePickMetrics) -> Content
    @State private var light = PhoneTitleLight()
    @State private var isScrolled = false

    var body: some View {
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry), metrics = PhonePickMetrics(space)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) { content(space, metrics) }
                    .padding(.top, metrics.top)
                    .padding(.leading, metrics.leading)
                    .padding(.trailing, metrics.trailing)
                    .padding(.bottom, space.metrics.bottom + space.insets.bottom)
                    .frame(width: space.size.width, alignment: .leading)
            }
            .scrollEdgeEffectHidden(true, for: .top)
            .ignoresSafeArea()
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 20 } action: { isScrolled = $1 }
            .overlay(alignment: .top) { PhoneTopShade(isShown: isScrolled, metrics: space.metrics) }
        }
        .background { PhoneTitleGround(state: light, poster: poster) }
        .foregroundStyle(.white)
        .hidesToolbarBackground()
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
#endif
