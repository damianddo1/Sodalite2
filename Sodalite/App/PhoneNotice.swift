#if os(iOS)
import SwiftUI

/// The iPhone's pages with nothing but a few words on them: signing in, trouble, and what is still empty.
enum PhoneNoticeMetrics {
    static let width: CGFloat = 320
    static let button: CGFloat = 48
}

/// Dark, with a warm light in the middle.
struct PhoneGlowGround: View {
    var body: some View {
        Color.Theme.phoneGround
            .overlay {
                GeometryReader { geometry in
                    RadialGradient(
                        colors: [Color.Theme.nexusOrange.opacity(0.14), .clear],
                        center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0,
                        endRadius: max(geometry.size.width, geometry.size.height) * 0.5)
                }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// A sign, what is the matter, what to do about it, and the buttons for that.
struct PhoneNotice<Actions: View>: View {
    let symbol: String
    let title: Text
    var detail: Text?
    @ViewBuilder let actions: Actions

    /// Half of a page that a fold runs down, so no word lies across it.
    @State private var half: CGFloat?

    var body: some View {
        column
            .frame(maxWidth: half ?? .infinity)
            .frame(maxWidth: .infinity, alignment: half == nil ? .center : .leading)
            .background {
                Color.clear
                    .containerRelativeFrame([.horizontal, .vertical])
                    .onGeometryChange(for: CGFloat?.self) {
                        PhoneMetrics.shape(of: $0.size) == .openWide ? $0.size.width / 2 : nil
                    } action: { half = $0 }
            }
            .environment(\.colorScheme, .dark)
    }

    private var column: some View {
        VStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: 32, weight: .regular))
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityHidden(true)
            title.phoneText(.rowTitle).foregroundStyle(.white).padding(.top, 18).accessibilityAddTraits(.isHeader)
            if let detail {
                detail.phoneText(.body).foregroundStyle(.white.opacity(0.7)).padding(.top, 8)
            }
            VStack(spacing: 10) { actions }.padding(.top, 22)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: PhoneNoticeMetrics.width)
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }
}

/// An empty page: how it fills, and one button that goes there.
struct PhoneEmpty: View {
    let symbol: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let button: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        PhoneNotice(symbol: symbol, title: Text(title), detail: Text(detail)) {
            Button(action: action) { Text(button) }
                .buttonStyle(PhoneMainButtonStyle(height: PhoneNoticeMetrics.button, grows: true))
        }
    }
}

/// A button of words alone.
struct PhoneWordsButton: View {
    let title: LocalizedStringKey
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading { NexusLoader(.button()) }
                Text(title).phoneText(.control)
            }
            .foregroundStyle(.white.opacity(0.8))
            .frame(maxWidth: .infinity, minHeight: PhoneMetrics.touch)
            .contentShape(Rectangle())
        }
        .buttonStyle(PhonePressStyle())
        .disabled(isLoading)
    }
}

/// Instead of a page's content while the server cannot be asked. The app keeps trying by itself with growing
/// pauses (`ReachabilityRecheck`), and the page loads once an answer comes.
struct PhoneServerTrouble: View {
    var state: ServerReachability?
    var addAddress: (() -> Void)?
    let retry: () async -> Void

    @Environment(\.appState) private var appState
    @Environment(\.dependencies) private var dependencies
    @State private var isRetrying = false
    @State private var showsServers = false
    @State private var addsServer = false

    private var shown: ServerReachability {
        state ?? appState.serverReachability.blockingState(hasContent: false, loadFailedEntirely: true) ?? .unreachable
    }

    private var name: String { appState.activeServer?.name ?? "" }

    private var symbol: String {
        switch shown {
        case .noNetwork: "wifi.slash"
        case .foreignNetwork: "wifi.exclamationmark"
        default: "server.rack"
        }
    }

    private var words: (title: Text, detail: Text) {
        switch shown {
        case .noNetwork: (Text("phone.trouble.offline.title"), Text(PhoneLayout.isPad ? "phone.trouble.offline.body.ipad" : "phone.trouble.offline.body"))
        case .offNetwork: (Text("phone.trouble.away.title \(name)"), Text("phone.trouble.away.body"))
        case .foreignNetwork: (Text("phone.trouble.foreign.title \(name)"), Text("server.foreignNetwork.body"))
        default: (Text("phone.trouble.server.title \(name)"), Text(PhoneLayout.isPad ? "phone.trouble.server.body.ipad" : "phone.trouble.server.body"))
        }
    }

    var body: some View {
        PhoneNotice(symbol: symbol, title: words.title, detail: words.detail) {
            Button {
                Task {
                    isRetrying = true
                    await retry()
                    isRetrying = false
                }
            } label: {
                ZStack {
                    Text("home.retry").opacity(isRetrying ? 0 : 1)
                    if isRetrying { NexusLoader(.button(.accent)).tint(PhoneMainButtonStyle.ink) }
                }
            }
            .buttonStyle(PhoneMainButtonStyle(height: PhoneNoticeMetrics.button, grows: true))
            .disabled(isRetrying)
            if !dependencies.downloadStore.items.isEmpty {
                Button { appState.requestedTab = .downloads } label: { Text("phone.trouble.downloads") }
                    .buttonStyle(PhoneMainButtonStyle(height: PhoneNoticeMetrics.button, grows: true, isPrimary: false))
            }
            if let addAddress {
                Button(action: addAddress) { Text("phone.trouble.addAddress") }
                    .buttonStyle(PhoneMainButtonStyle(height: PhoneNoticeMetrics.button, grows: true, isPrimary: false))
            }
            PhoneWordsButton(title: "multiServer.switchSheet.title", action: openServers)
        }
        .preference(key: ServerUnreachableScreenKey.self, value: true)
        .sheet(isPresented: $showsServers) {
            ServerSwitchSheet(onAddServer: { addsServer = true }, onSwitched: { _ in })
        }
        .fullScreenCover(isPresented: $addsServer) {
            ServerDiscoveryView(addMode: true) { addsServer = false }
                .themedPresentationBackground()
        }
    }

    private func openServers() {
        guard let server = appState.activeServer else { return }
        Task {
            let isAllowed = await ProfileSwitch(dependencies: dependencies, appState: appState, server: server).isAllowedToManage()
            if isAllowed { showsServers = true }
        }
    }
}

/// Over a page that still has something to show. It covers little and moves nothing.
struct PhoneConnectionPill: View {
    let state: ServerReachability
    let retry: () async -> Void
    @State private var isRetrying = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: state == .noNetwork ? "wifi.slash" : "server.rack")
                .phoneText(.facts)
                .accessibilityHidden(true)
            Text(state == .noNetwork ? "phone.trouble.offline.title" : "phone.trouble.pill.server")
                .phoneText(.facts)
                .lineLimit(1)
            Button {
                Task {
                    isRetrying = true
                    await retry()
                    isRetrying = false
                }
            } label: {
                ZStack {
                    Text("home.retry").phoneText(.facts).opacity(isRetrying ? 0 : 1)
                    if isRetrying { NexusLoader(.button()) }
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(.white.opacity(0.16), in: Capsule())
                .frame(minHeight: PhoneMetrics.touch)
                .contentShape(Rectangle())
            }
            .buttonStyle(PhonePressStyle())
            .disabled(isRetrying)
        }
        .foregroundStyle(.white)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .appGlass(in: Capsule(), shade: 0.35)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
    }
}

/// Places the pill above the bar, or at the left where the bar is at the side.
struct PhoneConnectionPlace: ViewModifier {
    let state: ServerReachability?
    let retry: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isWide = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { PhoneMetrics.shape(of: $0.size) == .openWide } action: { isWide = $0 }
            .overlay(alignment: isWide ? .bottomLeading : .bottom) {
                if let state {
                    PhoneConnectionPill(state: state, retry: retry)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 10)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.25), value: state)
    }
}

extension EnvironmentValues {
    /// Leaves whatever covers the tabs and opens one of them. Only the iPhone has it.
    @Entry var phoneBrowse: ((PhoneBrowseGoal) -> Void)?
}

enum PhoneBrowseGoal: Equatable {
    case movies, library, discover
}
#endif
