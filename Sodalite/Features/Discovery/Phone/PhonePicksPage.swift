#if os(iOS)
import SwiftUI

/// Up to three titles from the library that fit what was answered.
struct PhonePicksPage: View {
    let answers: PickAnswers
    let startOver: () -> Void

    /// `attempt` asks for the same page again after a failure.
    private struct Request: Equatable {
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
    @State private var request = Request()
    /// Coming back from a title asks for nothing again.
    @State private var answered: Request?
    @State private var suggestions: DiscoverySuggestions?
    @State private var picks: [DiscoveryEntry] = []
    @State private var isLoading = true
    @State private var watching: Watching?

    private var total: Int { suggestions?.total ?? 0 }

    var body: some View {
        let artwork = DiscoveryArtwork(images: dependencies.jellyfinImageService)
        PhonePickFrame(poster: picks.first.flatMap(artwork.poster)) { space, metrics in
            PhonePickHeading(title: title, detail: detail, metrics: metrics)
            if picks.isEmpty, isLoading {
                NexusLoader(.page).frame(maxWidth: .infinity, minHeight: max(200, space.size.height * 0.45))
            } else {
                let layout = space.metrics.isWide
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: metrics.isSmall ? 13 : 18))
                layout {
                    ForEach(picks) { card($0, artwork, space, metrics) }
                }
                .padding(.top, picks.isEmpty ? 0 : metrics.isSmall ? 14 : 20)
                .opacity(isLoading ? 0.4 : 1)
                .animation(.easeInOut(duration: 0.2), value: isLoading)
                buttons
            }
        }
        .task(id: request) { await load() }
        .detailCover(item: $watching) { DetailRouterView(item: $0.entry.card, autoPlay: $0.plays) }
    }

    private var title: LocalizedStringKey {
        if picks.isEmpty, !isLoading { return suggestions == nil ? "pick.failed" : "pick.none" }
        return switch picks.count {
        case 1: "pick.phone.one"
        case 2: "pick.phone.two"
        default: "pick.results.title"
        }
    }

    private var detail: LocalizedStringKey? {
        if picks.isEmpty { return suggestions == nil || isLoading ? nil : "pick.phone.fewer" }
        return suggestions?.match == .any ? "pick.match.any" : nil
    }

    private func load() async {
        guard answered != request else { return }
        isLoading = true
        let found = await dependencies.discoveryStore.suggestions(answers, page: request.page, for: appState.cacheIdentity)
        guard !Task.isCancelled else { return }
        answered = request
        suggestions = found
        let serverID = appState.cacheIdentity?.serverID ?? ""
        picks = (found?.items ?? []).filter(\.isInLibrary).prefix(3).map { DiscoveryEntry($0, serverID: serverID) }
        isLoading = false
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: 10) {
            if !picks.isEmpty, total > 3 {
                Button("pick.others") {
                    guard !isLoading else { return }
                    let next = request.page + 1
                    request.page = next * 3 < total ? next : 0
                }
            } else if suggestions == nil {
                Button("home.retry") { request.attempt += 1 }
            }
            Button("pick.startOver", action: startOver)
        }
        .buttonStyle(PhoneMainButtonStyle(height: 44, grows: false, minimum: 0, isPrimary: false))
        .padding(.top, 24)
    }

    private func card(
        _ pick: DiscoveryEntry, _ artwork: DiscoveryArtwork, _ space: PhonePageSpace, _ metrics: PhonePickMetrics
    ) -> some View {
        let isWide = space.metrics.isWide, isOpen = space.metrics.isOpen
        let width: CGFloat = space.metrics.isPad ? (isWide ? 250 : 170) : isWide ? 216 : isOpen ? 138 : 112
        let layout = isWide
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: isOpen ? 22 : 15))
        let shape = RoundedRectangle(cornerRadius: PhoneMetrics.posterCorner)
        return layout {
            Button { watching = Watching(entry: pick, plays: false) } label: {
                AsyncCachedImage(url: artwork.poster(pick)) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: {
                    Rectangle().fill(Color.Theme.surface)
                }
                .frame(width: width, height: width * 1.5)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5) }
            }
            .buttonStyle(PhonePressStyle())
            // Details, beside it, does the same.
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: pick.item.title).phoneText(.hero(18)).lineLimit(3)
                Text(verbatim: pick.item.pickFacts(separator: " · ")).phoneText(.cardDetail).opacity(0.74).padding(.top, 3)
                Text(verbatim: pick.item.overview ?? pick.item.reason ?? "")
                    .phoneText(.facts)
                    .fontWeight(.regular)
                    .opacity(0.9)
                    .lineLimit(2, reservesSpace: isWide)
                    .padding(.top, 6)
                HStack(spacing: 8) {
                    Button { watching = Watching(entry: pick, plays: true) } label: { Label("detail.play", systemImage: "play.fill") }
                        .buttonStyle(PhoneMainButtonStyle(height: 38, grows: false, minimum: 82))
                    Button { watching = Watching(entry: pick, plays: false) } label: { Text("pick.details") }
                        .buttonStyle(PhoneMainButtonStyle(height: 38, grows: false, minimum: 79, isPrimary: false))
                }
                .padding(.top, 7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }
}
#endif
