#if os(tvOS)
import SwiftUI

/// Asking for a title: the seasons, the quality, and one button that sends it. In the look of the
/// player's menus, over whatever page it was opened from.
struct RequestPanel: View {
    let request: TitleRequest
    /// More Options is for people who manage requests.
    let managesRequests: Bool
    let onSend: () -> Void
    let onClose: () -> Void

    enum Page { case main, quality, options, folder, tags }

    private enum Field: Hashable {
        case allSeasons, season(Int), again, quality, options, folder, tags, choice(String), cancel, send
    }

    @State private var page = Page.main
    @FocusState private var focus: Field?

    private static let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)
    private static let mostRows = 7

    private var draft: SeerrRequestDraft { request.draft }
    private var options: SeerrRequestOptions { draft.options }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            Group {
                switch page {
                case .main: main
                case .quality: quality
                case .options: moreOptions
                case .folder: folders
                case .tags: tags
                }
            }
            .id(page)
        }
        .padding(20)
        .frame(width: 780)
        .fixedSize(horizontal: false, vertical: true)
        .background { Self.shape.fill(Color(red: 0.07, green: 0.07, blue: 0.09).opacity(0.97)) }
        .overlay {
            Self.shape.strokeBorder(
                LinearGradient(stops: PlayerBarMetrics.rim, startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.Theme.scrim.ignoresSafeArea() }
        .defaultFocus($focus, .send)
        .onExitCommand {
            switch page {
            case .main: onClose()
            case .quality: turn(to: .main, .quality)
            case .options: turn(to: .main, .options)
            case .folder: turn(to: .options, .folder)
            case .tags: turn(to: .options, .tags)
            }
        }
        .task { await ready() }
    }

    /// Asked for where the page behind has not done so already, as in a hold menu.
    private func ready() async {
        request.prepare()
        await request.load()
        request.prepare()
    }

    private func turn(to page: Page, _ field: Field?) {
        self.page = page
        guard let field else { return }
        deferOnMain(by: 0.05) { focus = field }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: page == .main ? request.name : pageTitle)
                .font(AppType.font(size: 34, weight: 660))
                .tracking(-0.5)
                .lineLimit(2)
            if page == .main, let year = request.year {
                Text(verbatim: year)
                    .font(AppType.font(size: 26, weight: AppType.Weight.body))
                    .foregroundStyle(.white.opacity(0.63))
            }
        }
        .padding(EdgeInsets(top: 10, leading: 22, bottom: 14, trailing: 22))
    }

    private var pageTitle: String {
        switch page {
        case .main: ""
        case .quality: String(localized: "player.menu.quality", defaultValue: "Quality")
        case .options: String(localized: "request.moreOptions")
        case .folder: String(localized: "request.folder")
        case .tags: String(localized: "catalog.request.tags")
        }
    }

    // MARK: - Seasons, quality, send

    @ViewBuilder
    private var main: some View {
        if request.title.key.type == .tv {
            seasons
            line
        }
        if let details = options.details, !details.profiles.isEmpty {
            RequestRow(title: String(localized: "player.menu.quality", defaultValue: "Quality"),
                       value: qualityName(options.profileID), isLink: true) {
                turn(to: .quality, .choice("\(options.profileID ?? 0)"))
            }
            .focused($focus, equals: .quality)
            if managesRequests {
                RequestRow(title: String(localized: "request.moreOptions"), isLink: true) { turn(to: .options, .folder) }
                    .focused($focus, equals: .options)
            }
        }
        if let error = draft.error {
            Text(verbatim: error)
                .font(AppType.font(size: 26, weight: AppType.Weight.control))
                .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.48))
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: 14, leading: 22, bottom: 0, trailing: 22))
        }
        HStack(spacing: 24) {
            Button(action: onClose) { Text("common.cancel") }
                .buttonStyle(HomeHeroButtonStyle())
                .focused($focus, equals: .cancel)
            Button(action: send) { Label(sendTitle, systemImage: RequestState.request.symbol) }
                .buttonStyle(HomeHeroButtonStyle(isPrimary: true))
                .focused($focus, equals: .send)
                // Never disabled, which would take the first focus away from it while the seasons load.
                .opacity(draft.canSubmit && !draft.isSubmitting ? 1 : 0.5)
        }
        .padding(EdgeInsets(top: 26, leading: 22, bottom: 16, trailing: 22))
        .focusSection()
    }

    private func send() {
        guard draft.canSubmit, !draft.isSubmitting else { return }
        onSend()
    }

    private var sendTitle: LocalizedStringKey {
        if draft.isSubmitting { return "request.sending" }
        guard request.title.key.type == .tv else { return "catalog.button.request" }
        return switch draft.selectedSeasons.count {
        case 0: "catalog.button.requestSeasons"
        case 1: "catalog.request.submit.oneSeason"
        case let count: "catalog.request.submit.seasons \(count)"
        }
    }

    @ViewBuilder
    private var seasons: some View {
        if !draft.seasons.isEmpty {
            list(count: draft.seasons.count + 1) {
                RequestRow(title: String(localized: "request.allSeasons"), isPicked: draft.allSeasonsSelected) {
                    if draft.allSeasonsSelected { draft.clearSelection() } else { draft.selectAll() }
                }
                .focused($focus, equals: .allSeasons)
                ForEach(draft.seasons) { season in
                    RequestRow(
                        title: SeerrSeasonRow.seasonTitle(season.seasonNumber),
                        value: Self.word(for: request.seasonStatus(season.seasonNumber)),
                        isPicked: draft.isSelected(season.seasonNumber)
                    ) { draft.toggle(season.seasonNumber) }
                    .focused($focus, equals: .season(season.seasonNumber))
                }
            }
        } else if let error = request.loadError {
            Text(verbatim: error)
                .font(AppType.font(size: 26, weight: AppType.Weight.body))
                .foregroundStyle(.white.opacity(0.7))
                .padding(.horizontal, 22)
                .padding(.vertical, 8)
            RequestRow(title: String(localized: "home.retry")) { Task { await ready() } }
                .focused($focus, equals: .again)
        } else {
            NexusLoader(.inline)
                .frame(maxWidth: .infinity, minHeight: PlayerMenuPanel.rowHeight * 2)
        }
    }

    private static func word(for status: SeerrMediaStatus?) -> String? {
        switch status {
        case nil, .unknown, .deleted: nil
        case .available: String(localized: "request.season.inLibrary")
        case .partiallyAvailable: String(localized: "request.season.partly")
        case .pending: RequestState.waiting.title
        case .processing: RequestState.requested.title
        case .failed: RequestState.failed.title
        }
    }

    // MARK: - Choices

    /// Seerr's own choice is named for what it is, and marked.
    private func qualityName(_ id: Int?) -> String {
        guard let profile = options.details?.profiles.first(where: { $0.id == id }) else { return "" }
        return marked(profile.name, isStandard: id == options.implicit?.profileID)
    }

    private func marked(_ name: String, isStandard: Bool) -> String {
        isStandard ? String(localized: "request.default \(name)") : name
    }

    private var quality: some View {
        let profiles = options.details?.profiles ?? []
        return list(count: profiles.count) {
            ForEach(profiles) { profile in
                RequestRow(title: qualityName(profile.id), isPicked: profile.id == options.profileID) {
                    options.profileID = profile.id
                    turn(to: .main, .quality)
                }
                .focused($focus, equals: .choice("\(profile.id)"))
            }
        }
    }

    @ViewBuilder
    private var moreOptions: some View {
        RequestRow(title: String(localized: "request.folder"), value: options.rootFolder, isLink: true) {
            turn(to: .folder, options.rootFolder.map { .choice($0) })
        }
        .focused($focus, equals: .folder)
        if !options.availableTags.isEmpty {
            RequestRow(title: String(localized: "catalog.request.tags"), value: tagNames, isLink: true) {
                turn(to: .tags, options.availableTags.first.map { .choice("\($0.id)") })
            }
            .focused($focus, equals: .tags)
        }
    }

    private var tagNames: String {
        let names = options.availableTags.filter { options.tagIDs.contains($0.id) }.map(\.label)
        return names.isEmpty ? String(localized: "catalog.request.tags.none") : names.joined(separator: ", ")
    }

    private var folders: some View {
        let folders = options.details?.rootFolders ?? []
        return list(count: folders.count) {
            ForEach(folders, id: \.path) { folder in
                RequestRow(
                    title: marked(folder.path, isStandard: folder.path == options.implicit?.rootFolder),
                    isPicked: folder.path == options.rootFolder
                ) {
                    options.rootFolder = folder.path
                    turn(to: .options, .folder)
                }
                .focused($focus, equals: .choice(folder.path))
            }
        }
    }

    private var tags: some View {
        list(count: options.availableTags.count) {
            ForEach(options.availableTags) { tag in
                RequestRow(title: tag.label, isPicked: options.tagIDs.contains(tag.id)) {
                    options.tagIDs.formSymmetricDifference([tag.id])
                }
                .focused($focus, equals: .choice("\(tag.id)"))
            }
        }
    }

    // MARK: - Pieces

    private func list(count: Int, @ViewBuilder _ rows: () -> some View) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0, content: rows)
        }
        .frame(height: CGFloat(min(count, Self.mostRows)) * PlayerMenuPanel.rowHeight)
        .focusSection()
    }

    private var line: some View {
        Rectangle().fill(.white.opacity(0.15)).frame(height: 1.5).padding(.horizontal, 22).padding(.vertical, 13)
    }
}

/// A row of the player's menus that the remote's own focus moves over.
private struct RequestRow: View {
    let title: String
    var value: String?
    var isPicked: Bool?
    var isLink = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { Face(title: title, value: value, isPicked: isPicked, isLink: isLink) }
            .buttonStyle(Bare())
    }

    private struct Face: View {
        let title: String
        let value: String?
        let isPicked: Bool?
        let isLink: Bool
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            PlayerMenuTextRow(title: title, value: value, isPicked: isPicked, isFocused: isFocused, isLink: isLink)
        }
    }

    private struct Bare: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
        }
    }
}
#endif
