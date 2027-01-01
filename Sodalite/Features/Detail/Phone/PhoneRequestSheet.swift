#if os(iOS)
import SwiftUI

/// Whether the sheet is up. The desk that put it on screen lowers it again.
@MainActor @Observable
final class PhoneSheetPlace {
    var isUp = false
}

/// Asking for a title on the iPhone: the quality, the seasons of a show, and one button that sends it.
struct PhoneRequestSheet: View {
    let request: TitleRequest
    /// The folder and the tags are for people who manage requests.
    let managesRequests: Bool
    @Bindable var place: PhoneSheetPlace
    let onSend: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var drag: CGFloat = 0
    @State private var showsMore = false

    private var draft: SeerrRequestDraft { request.draft }
    private var options: SeerrRequestOptions { draft.options }
    private static let shape = RoundedRectangle(cornerRadius: 38, style: .continuous)

    var body: some View {
        GeometryReader { geometry in
            let metrics = PhoneSheetMetrics(size: geometry.size)
            ZStack(alignment: .bottom) {
                Color.black.opacity(place.isUp ? 0.45 : 0)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onClose)
                    .accessibilityHidden(true)
                sheet(metrics)
                    .padding(metrics.edges)
                    .offset(y: place.isUp || reduceMotion ? drag : geometry.size.height)
                    .opacity(place.isUp || !reduceMotion ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.42, bounce: 0.12), value: place.isUp)
        .task {
            place.isUp = true
            await ready()
        }
    }

    private func sheet(_ metrics: PhoneSheetMetrics) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            ViewThatFits(in: .vertical) {
                choices
                ScrollView(.vertical, showsIndicators: false) { choices }
            }
            if let error = draft.error {
                Text(verbatim: error)
                    .phoneText(.facts)
                    .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.48))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                    .padding(.horizontal, 4)
            }
            buttons(metrics).padding(.top, 20)
        }
        .padding(20)
        .background {
            if reduceTransparency {
                Self.shape.fill(Color(red: 0.1, green: 0.1, blue: 0.13))
            } else {
                Self.shape.fill(.ultraThinMaterial)
                    .overlay { Self.shape.fill(Color(red: 26 / 255, green: 26 / 255, blue: 33 / 255).opacity(0.8)) }
            }
        }
        .overlay { Self.shape.strokeBorder(.white.opacity(0.2), lineWidth: 0.5).allowsHitTesting(false) }
        .contentShape(Self.shape)
        .gesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { drag = max(0, $0.translation.height) }
                .onEnded {
                    if $0.translation.height > 110 || $0.predictedEndTranslation.height > 280 { return onClose() }
                    withAnimation(.spring(duration: 0.3)) { drag = 0 }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    /// Asked for where the page behind has not done so already, as in a hold menu.
    private func ready() async {
        request.prepare()
        await request.load()
        request.prepare()
    }

    private var heading: some View {
        HStack(spacing: 14) {
            PhonePoster(
                url: SeerrImageURL.poster(path: request.movie?.posterPath ?? request.show?.posterPath ?? request.title.poster),
                symbol: request.title.key.type == .tv ? "tv" : "film", size: CGSize(width: 54, height: 81), corner: 9)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: request.name).phoneText(.tileTitle).lineLimit(3)
                if !facts.isEmpty {
                    Text(verbatim: facts.joined(separator: " · ")).phoneText(.facts).opacity(0.8).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var facts: [String] {
        let length = request.movie?.runtime.flatMap { $0 > 0 ? (Int64($0) * 60 * 10_000_000).ticksToDurationDisplay : nil }
        return [request.year, length].compactMap { $0 }
    }

    // MARK: - Choices

    private var choices: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let details = options.details, !details.profiles.isEmpty {
                label("catalog.request.qualityProfile")
                Menu {
                    Picker("catalog.request.qualityProfile", selection: Bindable(options).profileID) {
                        ForEach(details.profiles) { Text(verbatim: name(of: $0)).tag(Int?.some($0.id)) }
                    }
                } label: {
                    field(details.profiles.first { $0.id == options.profileID }.map(name(of:)) ?? "")
                }
                if managesRequests, details.rootFolders.count > 1 || !options.availableTags.isEmpty {
                    if showsMore { more(details) } else { moreButton }
                }
            }
            if request.title.key.type == .tv { seasons }
        }
        .tint(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var moreButton: some View {
        Button { withAnimation(.easeInOut(duration: 0.25)) { showsMore = true } } label: {
            HStack(spacing: 6) {
                Text("request.moreOptions").phoneText(.wideDetail)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .opacity(0.76)
            .padding(.horizontal, 4)
            .frame(minHeight: PhoneMetrics.touch)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, -14)
    }

    @ViewBuilder
    private func more(_ details: SeerrServiceDetails) -> some View {
        if details.rootFolders.count > 1 {
            label("request.folder")
            Menu {
                Picker("request.folder", selection: Bindable(options).rootFolder) {
                    ForEach(details.rootFolders, id: \.path) { folder in
                        Text(verbatim: marked(folder.path, isStandard: folder.path == options.implicit?.rootFolder))
                            .tag(String?.some(folder.path))
                    }
                }
            } label: { field(options.rootFolder ?? "") }
        }
        if !options.availableTags.isEmpty {
            label("catalog.request.tags")
            Menu {
                ForEach(options.availableTags) { tag in
                    Toggle(isOn: Binding(
                        get: { options.tagIDs.contains(tag.id) },
                        set: { _ in options.tagIDs.formSymmetricDifference([tag.id]) }
                    )) { Text(verbatim: tag.label) }
                }
            } label: { field(tagNames) }
                .menuActionDismissBehavior(.disabled)
        }
    }

    private var tagNames: String {
        let names = options.availableTags.filter { options.tagIDs.contains($0.id) }.map(\.label)
        return names.isEmpty ? String(localized: "catalog.request.tags.none") : names.joined(separator: ", ")
    }

    /// Seerr's own choice is named for what it is, and marked.
    private func name(of profile: SeerrQualityProfile) -> String {
        marked(profile.name, isStandard: profile.id == options.implicit?.profileID)
    }

    private func marked(_ name: String, isStandard: Bool) -> String {
        isStandard ? String(localized: "request.default \(name)") : name
    }

    private func label(_ key: LocalizedStringKey) -> some View {
        Text(key).phoneText(.wideDetail).opacity(0.76).padding(EdgeInsets(top: 18, leading: 4, bottom: 8, trailing: 4))
    }

    private func field(_ value: String) -> some View {
        HStack(spacing: 10) {
            Text(verbatim: value).phoneText(.control).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 13, weight: .semibold)).opacity(0.8)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .frame(minHeight: 46)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 17))
        .contentShape(Rectangle())
    }

    // MARK: - Seasons

    @ViewBuilder
    private var seasons: some View {
        label("detail.tech.seasons")
        VStack(spacing: 0) {
            if !draft.seasons.isEmpty {
                if draft.seasons.count > 1 {
                    season(String(localized: "request.allSeasons"), nil, isOn: draft.allSeasonsSelected) {
                        if draft.allSeasonsSelected { draft.clearSelection() } else { draft.selectAll() }
                    }
                }
                ForEach(draft.seasons) { item in
                    if draft.seasons.count > 1 || item.id != draft.seasons.first?.id {
                        Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5).padding(.leading, 15)
                    }
                    season(
                        SeerrSeasonRow.seasonTitle(item.seasonNumber),
                        RequestState.word(forSeason: request.seasonStatus(item.seasonNumber)),
                        isOn: draft.isSelected(item.seasonNumber)
                    ) { draft.toggle(item.seasonNumber) }
                }
            } else if let error = request.loadError {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: error).phoneText(.facts).opacity(0.8)
                    Button("home.retry") { Task { await ready() } }.phoneText(.control).frame(minHeight: PhoneMetrics.touch)
                }
                .padding(15)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 92)
            }
        }
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 17))
    }

    private func season(_ title: String, _ word: String?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(verbatim: title).phoneText(.control).lineLimit(1)
                Spacer(minLength: 0)
                if let word { Text(verbatim: word).phoneText(.wideDetail).opacity(0.7).lineLimit(1) }
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 21))
                    .foregroundStyle(isOn ? AnyShapeStyle(.black) : AnyShapeStyle(.white.opacity(0.45)), .white)
            }
            .padding(.horizontal, 15)
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Buttons

    private func buttons(_ metrics: PhoneSheetMetrics) -> some View {
        GeometryReader { geometry in
            let room = geometry.size.width - 10
            HStack(spacing: 10) {
                Button(action: onClose) { face(Text("common.cancel"), .white.opacity(0.13), .white) }
                    .frame(width: room * 0.4)
                Button {
                    guard draft.canSubmit, !draft.isSubmitting else { return }
                    onSend()
                } label: {
                    face(Text(draft.isSubmitting ? "request.sending" : "catalog.button.request"), .white.opacity(0.94),
                         PhoneMainButtonStyle.ink)
                }
                .frame(width: room * 0.6)
                .opacity(draft.canSubmit && !draft.isSubmitting ? 1 : 0.5)
                .disabled(!draft.canSubmit || draft.isSubmitting)
            }
        }
        .buttonStyle(PhonePressStyle())
        .frame(height: metrics.button)
    }

    private func face(_ title: Text, _ fill: Color, _ ink: Color) -> some View {
        title
            .phoneText(.control)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill, in: Capsule())
    }
}
#endif
