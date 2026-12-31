#if os(tvOS)
import SwiftUI

/// Three quick questions, then three titles from the library that fit. Any question can be skipped,
/// and Back goes one question back.
struct HelpMePickView: View {
    private enum Step: Int {
        case kind, moods, time, picks
    }

    /// What the picks on screen were asked for with. `attempt` asks the same again after a failure.
    private struct Request: Equatable {
        var answers: PickAnswers
        var page = 0
        var attempt = 0
    }

    private struct Watching: Identifiable {
        let entry: DiscoveryEntry
        let plays: Bool
        var id: String { "\(entry.id)-\(plays)" }
    }

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss

    @State private var step = Step.kind
    @State private var answers = PickAnswers()
    @State private var request: Request?
    @State private var suggestions: DiscoverySuggestions?
    @State private var picks: [DiscoveryEntry] = []
    @State private var isLoading = false
    @State private var watching: Watching?
    @State private var stage = ArtworkStage()

    /// Inside the screen's safe area, which puts the page on the same line as every row's first card.
    private static let inset: CGFloat = 54

    private var total: Int { suggestions?.total ?? 0 }
    private var store: DiscoveryStore { dependencies.discoveryStore }

    /// Discover's mood tiles. Without them that question is not asked.
    private var moods: DiscoveryRow? {
        store.screenPage(.discover, for: appState.cacheIdentity)?.rows
            .compactMap(\.row).first { $0.tiles.contains { $0.rowId != nil } }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch step {
            case .kind: kindStep.artworkGlowLayer().environment(\.artworkStage, stage)
            case .moods: moodStep
            case .time: timeStep
            case .picks: picksPage
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        .background {
            HomeBackdrop(
                stage: stage, heroURL: nil, isDeep: true,
                backdropURL: { dependencies.jellyfinImageService.backdropURL(for: $0, maxWidth: 960) },
                onLight: { _ in }
            )
        }
        .animation(.easeInOut(duration: 0.25), value: step)
        .onExitCommand(perform: goBack)
        .onAppear {
            if moods == nil { store.pageAppears(.discover, for: appState.cacheIdentity) }
        }
        .task(id: request) { await load() }
        .detailCover(item: $watching) { DetailRouterView(item: $0.entry.card, autoPlay: $0.plays) }
    }

    private func goBack() {
        switch step {
        case .kind: dismiss()
        case .moods: step = .kind
        case .time: step = moods == nil ? .kind : .moods
        case .picks: step = .time
        }
    }

    private func load() async {
        guard let request else { return }
        isLoading = true
        let found = await store.suggestions(request.answers, page: request.page, for: appState.cacheIdentity)
        guard !Task.isCancelled else { return }
        suggestions = found
        let serverID = appState.cacheIdentity?.serverID ?? ""
        picks = (found?.items ?? []).filter(\.isInLibrary).prefix(3).map { DiscoveryEntry($0, serverID: serverID) }
        isLoading = false
    }

    // MARK: - Questions

    private func question<Choices: View>(
        _ title: LocalizedStringKey, detail: LocalizedStringKey? = nil, @ViewBuilder choices: () -> Choices
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("pick.step \(step.rawValue + 1)")
                .font(AppType.meta)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.bottom, 10)
            Text(title)
                .font(AppType.pageTitle)
                .tracking(AppType.pageTitleTracking)
            if let detail {
                Text(detail).font(AppType.meta).foregroundStyle(.white.opacity(0.7)).padding(.top, 12)
            }
            choices().padding(.top, 48)
        }
        .padding(.horizontal, Self.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var kindStep: some View {
        question("pick.kind.title") {
            HStack(spacing: 36) {
                kindTile(.movie, "pick.kind.movie", "film")
                kindTile(.series, "pick.kind.show", "tv")
                kindTile(.any, "pick.kind.either", "square.stack")
            }
            .focusSection()
            bar { Button("pick.skip") { choose(nil) }.buttonStyle(GlassBarButtonStyle()) }
        }
    }

    private func kindTile(_ kind: PickAnswers.Kind, _ title: LocalizedStringKey, _ icon: String) -> some View {
        FocusableCard(action: { choose(kind) }, exposesButtonSemantics: true) { isFocused in
            VStack(spacing: 22) {
                Image(systemName: icon).font(.system(size: 64, weight: .regular))
                Text(title).font(AppType.button)
            }
            .frame(width: 380, height: 240)
            .background { RoundedRectangle(cornerRadius: 28).fill(.white.opacity(isFocused ? 0.16 : 0)) }
            .appGlass(in: RoundedRectangle(cornerRadius: 28), shade: 0.12)
            .overlay(MediaFocusRing(cornerRadius: 28, isFocused: isFocused))
            .neutralLight(isFocused: isFocused)
            .accessibilityElement(children: .combine)
        }
    }

    private func choose(_ kind: PickAnswers.Kind?) {
        answers.kind = kind
        step = moods == nil ? .time : .moods
    }

    private var moodStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            question("pick.mood.title", detail: "pick.mood.detail") { EmptyView() }
            let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
            RowScrollView(leading: Self.inset, trailing: Self.inset, vertical: 34) {
                LazyHStack(spacing: 30) {
                    ForEach(moods?.tiles ?? []) { tile in
                        if let id = tile.rowId {
                            let isPicked = answers.moods.contains(id)
                            ArtworkTile(
                                title: tile.title,
                                artworkURL: artwork.tile(tile, serverID: appState.cacheIdentity?.serverID ?? ""),
                                size: CGSize(width: 432, height: 243)
                            ) {
                                answers.toggle(mood: id)
                            } fallback: {
                                ArtworkTileSurface()
                            }
                            .overlay(alignment: .topTrailing) {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 40))
                                    .foregroundStyle(.black, .white)
                                    .padding(16)
                                    .opacity(isPicked ? 1 : 0)
                            }
                            // Two is the most: the rest step back once both are picked.
                            .opacity(isPicked || answers.moods.count < PickAnswers.mostMoods ? 1 : 0.45)
                            .accessibilityAddTraits(isPicked ? .isSelected : [])
                        }
                    }
                }
            }
            .frame(height: 243 + 68)
            .focusSection()
            bar {
                Button(answers.moods.isEmpty ? "pick.skip" : "pick.next") { step = .time }
                    .buttonStyle(GlassBarButtonStyle(isSet: !answers.moods.isEmpty))
            }
            .padding(.horizontal, Self.inset)
        }
    }

    private var timeStep: some View {
        question("pick.time.title") {
            VStack(alignment: .leading, spacing: 34) {
                choiceBar("library.bar.length", PickAnswers.Length.allCases, picked: answers.length) {
                    switch $0 {
                    case .short: "pick.length.short"
                    case .medium: "pick.length.medium"
                    case .long: "pick.length.long"
                    }
                } onPick: { answers.length = $0 }
                choiceBar("pick.era", PickAnswers.Era.allCases, picked: answers.era) {
                    switch $0 {
                    case .old: "pick.era.old"
                    case .eightiesNineties: "pick.era.80s90s"
                    case .twoThousands: "pick.era.2000s"
                    case .recent: "pick.era.recent"
                    }
                } onPick: { answers.era = $0 }
                Button { show(page: 0) } label: { Label("pick.show", systemImage: "sparkles") }
                    .buttonStyle(TitleBarButtonStyle(isPrimary: true))
                    .padding(.top, 10)
            }
        }
    }

    /// One glass bar of choices. Picking the marked one again takes it back.
    private func choiceBar<Value: Hashable>(
        _ title: LocalizedStringKey, _ values: [Value], picked: Value?,
        name: @escaping (Value) -> LocalizedStringKey, onPick: @escaping (Value?) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).rowTitleStyle()
            bar {
                ForEach(values, id: \.self) { value in
                    Button(name(value)) { onPick(picked == value ? nil : value) }
                        .buttonStyle(GlassBarButtonStyle(isSet: picked == value))
                        .accessibilityAddTraits(picked == value ? .isSelected : [])
                }
            }
            .padding(.top, -40)
        }
    }

    private func bar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 4) { content() }
            .padding(6)
            .appGlass(in: Capsule(), shade: 0.12)
            .padding(.top, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            .focusSection()
    }

    private func show(page: Int) {
        request = Request(answers: answers, page: page, attempt: (request?.attempt ?? 0) + 1)
        if step != .picks {
            suggestions = nil
            picks = []
            step = .picks
        }
    }

    // MARK: - Picks

    private var picksPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(picks.isEmpty && !isLoading ? (suggestions == nil ? "pick.failed" : "pick.none") : "pick.results.title")
                .font(AppType.pageTitle)
                .tracking(AppType.pageTitleTracking)
            // Always there, so the page does not shift when an answer comes.
            Text("pick.match.any")
                .font(AppType.meta)
                .foregroundStyle(.white.opacity(0.7))
                .opacity(suggestions?.match == .any && !picks.isEmpty ? 1 : 0)
                .padding(.top, 12)

            ZStack(alignment: .topLeading) {
                if picks.isEmpty, isLoading {
                    NexusLoader(.section).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack(alignment: .top, spacing: 40) {
                    ForEach(picks) { pick in pickCard(pick) }
                }
                .opacity(isLoading ? 0.4 : 1)
                .animation(.easeInOut(duration: 0.2), value: isLoading)
            }
            .frame(height: picks.isEmpty && !isLoading ? 0 : 620, alignment: .topLeading)
            .padding(.top, 30)

            bar {
                // The same button while the next ones load, so focus stays on it.
                if !picks.isEmpty, total > 3 {
                    Button("pick.others") {
                        guard !isLoading else { return }
                        let next = (request?.page ?? 0) + 1
                        show(page: next * 3 < total ? next : 0)
                    }
                    .buttonStyle(GlassBarButtonStyle())
                } else if suggestions == nil, !isLoading {
                    Button("home.retry") { show(page: request?.page ?? 0) }.buttonStyle(GlassBarButtonStyle())
                }
                Button("pick.startOver") {
                    answers = PickAnswers()
                    step = .kind
                }
                .buttonStyle(GlassBarButtonStyle())
            }
        }
        .padding(.horizontal, Self.inset)
    }

    private func pickCard(_ pick: DiscoveryEntry) -> some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        return VStack(alignment: .leading, spacing: 0) {
            AsyncCachedImage(url: artwork.backdrop(pick, width: 1280) ?? artwork.poster(pick)) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                ArtworkTileSurface()
            }
            .frame(width: 524, height: 295)
            .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
            .overlay(RoundedRectangle(cornerRadius: ArtworkCorner.radius).strokeBorder(.white.opacity(0.12)))
            .accessibilityHidden(true)

            Text(verbatim: pick.item.title)
                .rowTitleStyle()
                .lineLimit(1)
                .padding(.top, 22)
            Text(verbatim: facts(pick.item))
                .cardSubtitleStyle()
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
                .padding(.top, 6)
            Text(verbatim: pick.item.reason ?? pick.item.overview ?? "")
                .font(AppType.meta)
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(2, reservesSpace: true)
                .padding(.top, 12)

            HStack(spacing: 20) {
                Button { watching = Watching(entry: pick, plays: true) } label: {
                    Label("detail.play", systemImage: "play.fill")
                }
                .buttonStyle(TitleBarButtonStyle(isPrimary: true))
                Button { watching = Watching(entry: pick, plays: false) } label: { Text("pick.details") }
                    .buttonStyle(HomeHeroButtonStyle())
            }
            .padding(.top, 22)
        }
        .frame(width: 524, alignment: .leading)
        .focusSection()
    }

    private func facts(_ item: DiscoveryItem) -> String {
        [item.year.map(String.init), item.runtimeMinutes.map(Self.runtime), item.genres.first]
            .compactMap(\.self).joined(separator: "  ·  ")
    }

    private static func runtime(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

/// The way into it, on Discover, Movies and Shows.
struct HelpMePickTile: View {
    let action: () -> Void

    var body: some View {
        PageEntryTile(title: "pick.title", detail: Text("pick.detail"), systemImage: "sparkles", action: action)
    }
}
#endif
