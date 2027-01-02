#if os(tvOS)
import SwiftUI

/// The seasons and episodes of a show that is not in the library, moving the way a library's do. Nothing
/// here can be played: Select opens what an episode is about.
struct OutsideSeasonsRow: View {
    let seasons: [JellyfinItem]
    let model: OutsideSeasons
    /// Not from the buttons, whose way down leads to the episodes.
    let isReachable: Bool
    let leaveUp: () -> Void

    @Environment(\.dependencies) private var dependencies
    @Environment(\.appState) private var appState
    @State private var picker = SeasonPicker()
    @State private var barHasFocus = false
    /// The episode the focus is on its way to.
    @State private var pending: String?
    /// Where the focus was in the row.
    @State private var last: String?
    @State private var story: JellyfinItem?
    @FocusState private var isOnBridge: Bool
    @FocusState private var focused: String?

    private var inset: CGFloat { LayoutMetrics.tv.rowInset }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SeasonBar(
                seasons: seasons, open: model.open, picker: picker, isReachable: isReachable, inset: inset,
                hasFocus: $barHasFocus, pick: { picker.pick($0, open: model.open, load: load) }, enter: { enter($0) },
                leaveUp: leaveUp, menu: { _ in nil })
                .onChange(of: isReachable) { _, isReachable in if !isReachable { picker.stay() } }
            // The way down from any season and any button, see `SeriesDetailView.televisionSeasons`.
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 24)
                .focusableSurface(focused == nil && !model.episodes.isEmpty)
                .focused($isOnBridge)
                .onChange(of: isOnBridge) { _, isOn in
                    guard isOn else { return }
                    enter()
                    deferOnMain(by: 0.08) { if picker.isEntering, isOnBridge { picker.takeFocus() } }
                }
            ZStack(alignment: .topLeading) {
                if model.episodes.isEmpty {
                    // A season without episodes keeps the room, so that the page below stays where it is.
                    blanks.opacity(model.isLoading || model.open == nil ? 1 : 0)
                } else {
                    episodes.id(model.open).transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: model.open)
        }
        .focusSectionCompat()
        .titlePageSection(.episodes)
        .fullScreenCoverCompat(isPresented: isShowingStory) {
            TextOverlay(text: story?.overview ?? "", isPresented: isShowingStory)
        }
    }

    private var isShowingStory: Binding<Bool> { Binding(get: { story != nil }, set: { if !$0 { story = nil } }) }

    private var blanks: some View {
        HStack(alignment: .top, spacing: 24) { ForEach(0..<5, id: \.self) { _ in EpisodeSkeletonCard() } }
            .padding(.horizontal, inset)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
    }

    private var episodes: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 24) {
                    ForEach(model.episodes) { episode in
                        VStack(alignment: .leading, spacing: 10) {
                            Button { select(episode) } label: {
                                EpisodeLandscapeCard(
                                    episode: episode, imageURL: model.picture(of: episode), isFocused: focused == episode.id)
                            }
                            .buttonStyle(EpisodeCardButtonStyle())
                            .focused($focused, equals: episode.id)
                            .onMoveCommand { if $0 == .up { leaveEpisodes() } }
                            EpisodeSynopsisBox(
                                episode: episode, text: episode.overview?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
                        }
                        .id(episode.id)
                    }
                }
                .padding(.horizontal, inset)
                .padding(.vertical, 16)
            }
            .onChange(of: focused) { old, _ in if let old { last = old } }
            .onChange(of: pending, initial: true) { _, target in
                guard let target else { return }
                // A card further along is not built yet, and cannot be focused before it is.
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(target, anchor: .center) }
                focus(target)
            }
        }
    }

    private func load(_ id: String) async -> Bool {
        guard let season = seasons.first(where: { $0.id == id }) else { return false }
        return await model.choose(season)
    }

    private func enter(_ season: String? = nil) {
        picker.enter(season, open: model.open, load: load) {
            let target = model.episodes.first { $0.id == last } ?? model.episodes.first
            if let target { pending = target.id } else { picker.takeFocus() }
        }
    }

    /// Asked again until the card is there to take the focus, so that the press is never lost.
    private func focus(_ target: String, attempt: Int = 0) {
        deferOnMain {
            guard pending == target else { return }
            guard focused != target, attempt < 8 else { return pending = nil }
            focused = target
            focus(target, attempt: attempt + 1)
        }
    }

    private func leaveEpisodes() {
        switch EpisodeUpMove.target(seasons: seasons.count) {
        case .play: leaveUp()
        // A tick later: a write while the engine is still moving the focus is dropped.
        case .seasonBar: deferOnMain(by: 0.03) { if !barHasFocus { picker.takeFocus() } }
        }
    }

    /// The first press on a hidden episode uncovers it, as in the box under it.
    private func select(_ episode: JellyfinItem) {
        if SpoilerReveal.isHidden(episode, dependencies: dependencies, appState: appState) {
            SpoilerReveal.reveal(episode, dependencies: dependencies, appState: appState)
        } else if episode.overview?.isEmpty == false {
            story = episode
        }
    }
}

/// Where a title can be watched with a subscription. Only to be read, so it stands right under the people,
/// where it is in view while they have the focus.
struct WatchProvidersLine: View {
    let providers: [SeerrWatchProvider]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("catalog.watchProviders").rowTitleStyle()
            HStack(spacing: 32) {
                ForEach(providers.prefix(6)) { provider in
                    HStack(spacing: 14) {
                        WatchProviderLogo(provider: provider, side: 60)
                        Text(verbatim: provider.name)
                            .font(AppType.meta)
                            .foregroundStyle(.white.opacity(0.80))
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, LayoutMetrics.tv.rowInset)
    }
}

/// The collection a film belongs to.
struct CollectionRow: View {
    let collection: SeerrCollectionRef
    let open: () -> Void
    @Environment(\.dependencies) private var dependencies

    private func face(_ size: CGSize, isFocused: Bool) -> some View {
        let picture = SeerrImageURL.backdrop(path: collection.backdropPath, size: .covering(ImageWidth.wideCard))
        let shape = RoundedRectangle(cornerRadius: ArtworkCorner.radius)
        return AsyncCachedImage(url: picture) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(Color.Theme.surface)
        }
        .frame(width: size.width, height: size.height)
        .overlay {
            LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
        }
        .overlay { ArtworkTileLabel(title: collection.name) }
        .clipShape(shape)
        .overlay(MediaFocusRing(cornerRadius: ArtworkCorner.radius, isFocused: isFocused))
        .artworkLight(ArtworkSource(picture), isFocused: isFocused)
    }

    var body: some View {
        let metrics = LayoutMetrics.tv
        let size = metrics.tileSize(cardScale: dependencies.appearancePreferences.cardScale)
        VStack(alignment: .leading, spacing: 12) {
            Text("catalog.collection.partOf").rowTitleStyle()
            FocusableCard(action: open, exposesButtonSemantics: true, pressesAsButton: true) { isFocused in
                face(size, isFocused: isFocused)
            }
            .padding(.vertical, metrics.rowVerticalPadding)
        }
        .padding(.horizontal, metrics.rowInset)
        // As wide as the page, so that it is found from any card above and below.
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSectionCompat()
        .titlePageSection(.titles("collection"))
    }
}
#endif

#if os(iOS)
import SwiftUI

/// Where a title can be watched with a subscription. Only to be read.
struct PhoneProvidersRow: View {
    let providers: [SeerrWatchProvider]
    let space: PhonePageSpace

    var body: some View {
        PhoneStrip(title: Text("catalog.watchProviders"), space: space) {
            ForEach(providers) { provider in
                VStack(spacing: 7) {
                    WatchProviderLogo(provider: provider, side: 56)
                    Text(verbatim: provider.name)
                        .phoneText(.cardDetail)
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                }
                .frame(width: 84)
                .accessibilityElement(children: .combine)
            }
        }
        .phoneSection("providers")
    }
}
#endif

#if !os(macOS)
struct WatchProviderLogo: View {
    let provider: SeerrWatchProvider
    let side: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.22)
        AsyncCachedImage(url: SeerrImageURL.logo(path: provider.logoPath)) { image in
            image.resizable().aspectRatio(contentMode: .fit)
        } placeholder: {
            Rectangle().fill(Color.Theme.surface)
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
        .accessibilityHidden(true)
    }
}
#endif
