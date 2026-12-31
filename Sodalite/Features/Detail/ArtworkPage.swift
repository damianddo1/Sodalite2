#if !os(macOS)
import SwiftUI

/// Where Change Artwork is offered, and the way to it.
@MainActor
enum ArtworkDesk {
    /// Movies and shows of the library, for whom the server lets change them: administrators.
    static func isOffered(for item: JellyfinItem, _ dependencies: DependencyContainer) -> Bool {
        #if os(iOS)
        guard PhoneLayout.isOn else { return false }
        #endif
        guard item.type == .movie || item.type == .series, !item.id.isEmpty,
              let session = dependencies.sessionRegistry.resolve(serverID: item.serverID) else { return false }
        let user = session.isActive ? dependencies.appState?.activeUser : session.user
        return user?.policy?.isAdministrator == true
    }

    static func menuItem(for item: JellyfinItem, _ dependencies: DependencyContainer) -> GlassMenu.Item? {
        guard isOffered(for: item, dependencies) else { return nil }
        return .init("artwork.change", "photo") { open(item, dependencies) }
    }

    static func open(_ item: JellyfinItem, _ dependencies: DependencyContainer, closed: @escaping () -> Void = {}) {
        guard let appState = dependencies.appState else { return }
        let session = dependencies.sessionRegistry.session(for: item)
        let model = ArtworkModel(
            itemID: item.id, service: ArtworkService(session: session, userID: session.userID, itemID: item.id))
        #if os(tvOS)
        let theme = dependencies.appearancePreferences.resolvedTheme
        weak var shown: UIViewController?
        let host = UIHostingController(rootView: ArtworkPage(item: item, model: model) {
            shown?.dismiss(animated: true, completion: closed)
        }
            .environment(\.appState, appState)
            .environment(\.dependencies, dependencies)
            .environment(\.appearanceTheme, theme)
            .preferredColorScheme(.dark)
            .tint(theme.palette.control.color))
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        shown = host
        RequestDesk.present(host)
        #else
        // A page of its own, so closing it lands exactly where it was opened, also from a hold menu.
        weak var shown: UIViewController?
        let host = UIHostingController(rootView: PhoneArtworkPage(item: item, model: model) {
            shown?.dismiss(animated: true, completion: closed)
        }
            .environment(\.appState, appState)
            .environment(\.dependencies, dependencies)
            .preferredColorScheme(.dark))
        host.view.backgroundColor = UIColor(Color.Theme.phoneGround)
        host.modalPresentationStyle = .fullScreen
        shown = host
        RequestDesk.present(host)
        #endif
    }
}

#if os(tvOS)

/// The pictures of a title, one kind at a time: what is there now, then what the server's sources offer.
struct ArtworkPage: View {
    let item: JellyfinItem
    @State var model: ArtworkModel
    let close: () -> Void

    private enum Spot: Hashable {
        case tab(ArtworkKind), tile(Int)
    }

    @Environment(\.dependencies) private var dependencies
    @State private var kind = ArtworkKind.poster
    @FocusState private var focus: Spot?

    private static let ground = Color(red: 8 / 255, green: 8 / 255, blue: 11 / 255)
    /// Far more than anyone looks through. The best rated come first.
    private static let most = 60

    private var tiles: [ArtworkModel.Choice] {
        // The first tile stays while there is something to show and to put back.
        let hasOriginal = model.current[kind] == .original || model.originals[kind] != nil
        guard case .found(let offers) = model.offers[kind] else { return hasOriginal ? [.original] : [] }
        return (hasOriginal ? [.original] : []) + offers.prefix(Self.most).map { .offer($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ScrollView {
                let tiles = tiles
                LazyVGrid(columns: columns, alignment: .leading, spacing: 46) {
                    ForEach(Array(tiles.enumerated()), id: \.offset) { index, choice in
                        tile(choice, at: index)
                    }
                }
                .padding(.horizontal, 80)
                .padding(.top, 48)
                .padding(.bottom, 160)
                message
            }
            .id(kind)
            .scrollIndicators(.hidden)
            .focusSection()
            .overlay(alignment: .top) {
                LinearGradient(colors: [Self.ground, Self.ground.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { Self.ground.opacity(0.95).ignoresSafeArea() }
        .overlay(alignment: .bottom) { note.padding(.bottom, 80) }
        .ignoresSafeArea()
        .loopsFocus(ArtworkKind.allCases.map(Spot.tab), $focus, axis: .horizontal)
        .onChange(of: focus) { old, new in
            guard case .tab(let tab) = new, tab != kind else { return }
            // From the pictures it is the tab in use that takes the focus, whichever is nearest.
            if case .tab = old { kind = tab } else { focus = .tab(kind) }
        }
        .task {
            await model.open()
            if focus == nil || focus == .tab(.poster) { focus = tiles.isEmpty ? .tab(.poster) : .tile(0) }
        }
        .task(id: kind) { await model.load(kind) }
        .onExitCommand(perform: leave)
        .onPlayPauseCommand { Task { await model.undo() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            Task { await model.settle() }
        }
        .alert("artwork.noWayBack.title", isPresented: Binding(get: { model.question != nil }, set: { _ in })) {
            Button("artwork.noWayBack.replace", role: .destructive) { answer(true) }
            Button("common.cancel", role: .cancel) { answer(false) }
        } message: { Text("artwork.noWayBack.message") }
    }

    private func answer(_ yes: Bool) {
        let question = model.question
        model.question = nil
        if yes { question?() }
    }

    private func leave() {
        Task { await model.settle() }
        close()
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("artwork.change")
                    .font(AppType.font(size: 52, weight: 700))
                    .foregroundStyle(.white)
                Text("artwork.everyone \(item.name)")
                    .font(AppType.font(size: 25, weight: AppType.Weight.body))
                    .foregroundStyle(.white.opacity(0.59))
                    .lineLimit(1)
            }
            Spacer(minLength: 40)
            HStack(spacing: 4) { ForEach(ArtworkKind.allCases) { tab($0) } }
                .padding(6)
                .appGlass(in: Capsule(), shade: 0.12)
        }
        .padding(.horizontal, 80)
        .padding(.top, 74)
        .frame(height: 192, alignment: .top)
        .focusSection()
    }

    private func tab(_ tab: ArtworkKind) -> some View {
        Button { focus = tiles.isEmpty ? focus : .tile(0) } label: { Text(tab.title) }
            .buttonStyle(ArtworkTabStyle(isSelected: tab == kind))
            .focused($focus, equals: .tab(tab))
            .accessibilityAddTraits(tab == kind ? .isSelected : [])
    }

    // MARK: - Pictures

    private var size: CGSize {
        switch kind {
        case .poster: CGSize(width: 230, height: 345)
        case .thumbnail, .backdrop: CGSize(width: 560, height: 315)
        case .logo: CGSize(width: 560, height: 200)
        }
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.fixed(size.width), spacing: kind == .poster ? 76 : 40, alignment: .topLeading),
              count: kind == .poster ? 6 : 3)
    }

    private func tile(_ choice: ArtworkModel.Choice, at index: Int) -> some View {
        Button { Task { await model.choose(choice, kind) } } label: {
            ArtworkChoiceTile(
                picture: picture(choice), size: size, isLogo: kind == .logo, isCurrent: model.current[kind] == choice,
                isSaving: model.saving == choice, isFocused: focus == .tile(index))
        }
        .buttonStyle(BareButtonStyle())
        .focused($focus, equals: .tile(index))
        .accessibilityLabel(Text("artwork.picture \(index + 1)"))
        .accessibilityAddTraits(model.current[kind] == choice ? .isSelected : [])
    }

    private func picture(_ choice: ArtworkModel.Choice) -> ArtworkChoiceTile.Picture {
        switch choice {
        case .offer(let offer): return .address(offer.preview(kind))
        case .original:
            if let stored = model.originals[kind] { return .stored(stored) }
            return .address(dependencies.jellyfinImageService.imageURL(
                itemID: item.id, serverID: item.serverID, imageType: kind.type, tag: model.originalTags[kind],
                maxWidth: kind == .poster ? ImageWidth.card : ImageWidth.wideCard))
        }
    }

    @ViewBuilder
    private var message: some View {
        switch model.offers[kind] {
        case .loading, nil: NexusLoader(.section).frame(maxWidth: .infinity).padding(.top, 40)
        case .empty: line("artwork.none")
        case .noAnswer: line("artwork.noAnswer")
        case .found: EmptyView()
        }
    }

    private func line(_ key: LocalizedStringKey) -> some View {
        Text(key)
            .font(AppType.font(size: 27, weight: AppType.Weight.body))
            .foregroundStyle(.white.opacity(0.7))
            .padding(.horizontal, 80)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - What happened

    private var note: some View {
        HStack(spacing: 22) {
            if let text = model.noteText {
                Text(text)
                if model.canUndo {
                    Label("artwork.undo", systemImage: "playpause.fill").foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .font(AppType.font(size: 26, weight: 540))
        .foregroundStyle(.white)
        .padding(.horizontal, 34)
        .padding(.vertical, 18)
        .background { Capsule().fill(Color(red: 0.13, green: 0.13, blue: 0.16).opacity(0.97)) }
        .overlay { Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1) }
        .opacity(model.noteText == nil ? 0 : 1)
        .animation(.easeOut(duration: 0.25), value: model.note)
        .onChange(of: model.note) { _, _ in
            if let text = model.noteText { UIAccessibility.post(notification: .announcement, argument: String(localized: text)) }
        }
    }
}
#endif

extension ArtworkModel {
    /// What happened last, in words.
    var noteText: LocalizedStringResource? {
        switch note {
        case .changed(let kind): "artwork.changed \(String(localized: kind.title))"
        case .undone(let kind): "artwork.undone \(String(localized: kind.title))"
        case .notAllowed: "artwork.notAllowed"
        case .failed: "artwork.failed"
        case nil: nil
        }
    }
}

extension ArtworkKind {
    var title: LocalizedStringResource {
        switch self {
        case .poster: "artwork.poster"
        case .thumbnail: "artwork.thumbnail"
        case .backdrop: "artwork.backdrop"
        case .logo: "artwork.logo"
        }
    }
}

#if os(tvOS)
private struct ArtworkTabStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppType.font(size: 25, weight: 540))
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isFocused ? Color(red: 0.043, green: 0.043, blue: 0.059) : .white.opacity(isSelected ? 1 : 0.77))
            .padding(.horizontal, 26)
            .frame(height: 56)
            .background { Capsule().fill(.white.opacity(isFocused ? 0.95 : isSelected ? 0.16 : 0)) }
            .contentShape(Capsule())
    }
}

private struct ArtworkChoiceTile: View {
    enum Picture: Equatable {
        case address(URL?)
        case stored(StoredPicture)
    }

    let picture: Picture
    let size: CGSize
    let isLogo: Bool
    let isCurrent: Bool
    let isSaving: Bool
    let isFocused: Bool

    @State private var small: UIImage?

    var body: some View {
        ZStack {
            Color.white.opacity(0.063)
            switch picture {
            case .address(let url): AsyncCachedImage(url: url) { fitted($0) } placeholder: { Color.clear }
            case .stored(let stored):
                if let small { fitted(Image(uiImage: small)) } else { Color.clear.task { await shrink(stored) } }
            }
            if isSaving {
                Color.black.opacity(0.5)
                NexusLoader(.inline)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .topLeading) {
            if isCurrent {
                Text("artwork.current")
                    .font(AppType.font(size: 20, weight: 640))
                    .foregroundStyle(Color(red: 0.106, green: 0.047, blue: 0.012))
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background { Capsule().fill(Color(red: 1, green: 0.416, blue: 0.075)) }
                    .padding(12)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white, lineWidth: 4).padding(-4)
                .opacity(isFocused ? 1 : 0)
        }
        .scaleEffect(isFocused ? 1.07 : 1)
        .animation(FocusResponse.card.animation, value: isFocused)
        .zIndex(isFocused ? 1 : 0)
    }

    @ViewBuilder
    private func fitted(_ image: Image) -> some View {
        if isLogo {
            image.resizable().scaledToFit().padding(36)
        } else {
            image.resizable().scaledToFill().frame(width: size.width, height: size.height)
        }
    }

    private func shrink(_ stored: StoredPicture) async {
        guard let image = UIImage(data: stored.data), image.size.width > 0 else { return }
        let width = min(size.width * 1.5, image.size.width)
        small = await image.byPreparingThumbnail(
            ofSize: CGSize(width: width, height: width * image.size.height / image.size.width)) ?? image
    }
}
#endif
#endif
