#if os(tvOS)
import SwiftUI

/// Where Play stands on other title pages: the one button that says how far the title is and leads on
/// from there. It is always the same button, so it keeps the focus while its words change.
struct RequestButtons: View {
    let request: TitleRequest
    let watchlist: WatchlistTitle?
    let focus: FocusState<DetailAction?>.Binding

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @State private var isSettingUp = false
    @State private var opened: Opened?

    private struct Opened: Identifiable, Hashable {
        let item: JellyfinItem
        let plays: Bool
        var id: String { "\(item.id)\(plays)" }

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    private struct Main {
        var title: String
        var symbol: String
        var isPrimary = false
        let action: () -> Void
    }

    var body: some View {
        let main = main
        HStack(spacing: 22) {
            Button(action: main.action) { Label(main.title, systemImage: main.symbol) }
                .buttonStyle(HomeHeroButtonStyle(isPrimary: main.isPrimary))
                .focused(focus, equals: .request)
                .opacity(request.isRemoving || request.isRetrying ? 0.6 : 1)
            WatchlistButton(title: watchlist, style: .circle, focus: focus)
            if appState.isSeerrConnected, let item = request.libraryItem {
                Button { opened = Opened(item: item, plays: false) } label: {
                    Label("detail.moreDetails", systemImage: "info.circle")
                }
                .buttonStyle(HomeHeroButtonStyle())
                .focused(focus, equals: .moreDetails)
            }
        }
        .navigationDestination(isPresented: $isSettingUp) { SeerrSettingsView() }
        .navigationDestination(item: $opened) { opened in
            DetailRouterView(item: opened.item, autoPlay: opened.plays)
                .detailCoverPush()
        }
        .task(id: appState.isSeerrConnected) { if appState.isSeerrConnected { await request.load() } }
    }

    private var main: Main {
        guard appState.isSeerrConnected else {
            return Main(title: String(localized: "catalog.empty.noServer.setup"), symbol: "gearshape") { isSettingUp = true }
        }
        let state = request.state
        switch state {
        case .request:
            guard appState.activeSeerrUser?.canRequest(request.title.key.type) != false else { return back }
            return Main(title: state.title, symbol: state.symbol, isPrimary: true) { RequestDesk.ask(request, dependencies) }
        case .inLibrary:
            guard let item = request.libraryItem else { return back }
            return Main(title: String(localized: "detail.play"), symbol: "play.fill", isPrimary: true) {
                opened = Opened(item: item, plays: true)
            }
        case .failed where request.canRetry:
            return Main(title: String(localized: "home.retry"), symbol: "arrow.clockwise", isPrimary: true) {
                Task { await request.retry() }
            }
        case .failed where appState.activeSeerrUser?.canRequest(request.title.key.type) == true:
            return Main(title: String(localized: "catalog.button.request"), symbol: RequestState.request.symbol, isPrimary: true) {
                RequestDesk.ask(request, dependencies)
            }
        case .waiting, .requested, .downloading, .partlyAvailable, .failed:
            return Main(title: state.title, symbol: state.symbol) { RequestDesk.offer(request, dependencies) }
        }
    }

    /// The remote's Back needs something on the page to leave from.
    private var back: Main {
        Main(title: String(localized: "common.back"), symbol: "chevron.left") { dismiss() }
    }

    /// The line over the story: what stands in the way, or nil.
    static func notice(_ request: TitleRequest, _ appState: AppState) -> String? {
        guard appState.isSeerrConnected else { return String(localized: "request.needsSeerr") }
        if let error = request.actionError ?? (request.hasLoaded ? nil : request.loadError) { return error }
        switch request.state {
        case .failed: return String(localized: "request.failed")
        case .inLibrary: return RequestState.inLibrary.title
        case .request where appState.activeSeerrUser?.canRequest(request.title.key.type) == false:
            return String(localized: "request.error.notAllowed")
        default: return nil
        }
    }
}
#endif
