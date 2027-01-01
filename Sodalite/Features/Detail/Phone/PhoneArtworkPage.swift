#if os(iOS)
import SwiftUI

/// Change Artwork on the iPhone: one kind of picture at a time, what is there now, then what the
/// server's sources offer. A tap changes it, and Undo takes it back.
struct PhoneArtworkPage: View {
    let item: JellyfinItem
    @State var model: ArtworkModel
    let close: () -> Void

    @Environment(\.dependencies) private var dependencies
    @State private var kind = ArtworkKind.poster

    private static let most = 60

    private var tiles: [ArtworkModel.Choice] {
        // The first tile stays while there is something to show and to put back.
        let hasOriginal = model.current[kind] == .original || model.originals[kind] != nil
        guard case .found(let offers) = model.offers[kind] else { return hasOriginal ? [.original] : [] }
        return (hasOriginal ? [.original] : []) + offers.prefix(Self.most).map { .offer($0) }
    }

    var body: some View {
        GeometryReader { geometry in
            let space = PhonePageSpace(geometry), size = size(space)
            VStack(alignment: .leading, spacing: 0) {
                header
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: size.width, maximum: size.width), spacing: 12, alignment: .top)],
                        alignment: .leading, spacing: 14
                    ) {
                        ForEach(Array(tiles.enumerated()), id: \.offset) { tile($1, at: $0, size) }
                    }
                    .padding(.top, 14)
                    message.padding(.top, 24)
                    Color.clear.frame(height: 96)
                }
                .id(kind)
            }
            .padding(.horizontal, space.metrics.margin)
        }
        .overlay(alignment: .bottom) { note.padding(.bottom, 14) }
        .background { Color.Theme.phoneGround.ignoresSafeArea() }
        .foregroundStyle(.white)
        .tint(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .task { await model.open() }
        .task(id: kind) { await model.load(kind) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            Task { await model.settle() }
        }
        .alert("artwork.noWayBack.title", isPresented: Binding(get: { model.question != nil }, set: { _ in })) {
            Button("artwork.noWayBack.replace", role: .destructive) { answer(true) }
            Button("common.cancel", role: .cancel) { answer(false) }
        } message: { Text("artwork.noWayBack.message") }
        .accessibilityAction(.escape, leave)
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("artwork.change").phoneText(.hero(27)).lineLimit(2).accessibilityAddTraits(.isHeader)
                    Text("artwork.everyone \(item.name)").phoneText(.facts).opacity(0.7).lineLimit(2)
                }
                Spacer(minLength: 0)
                Button(action: leave) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: PhoneMetrics.touch, height: PhoneMetrics.touch)
                        .appGlass(in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(PhonePressStyle())
                .accessibilityLabel(Text("common.done"))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ArtworkKind.allCases) { choice in
                        PhoneChip(title: Text(choice.title), isOn: choice == kind) { kind = choice }
                    }
                }
            }
        }
        .padding(.top, 12)
    }

    // MARK: - Pictures

    private func size(_ space: PhonePageSpace) -> CGSize {
        let room = space.size.width - space.insets.leading - space.insets.trailing - space.metrics.margin * 2
        /// As many of about this width as fit, filling the line.
        func width(_ least: CGFloat) -> CGFloat {
            let count = max(1, ((room + 12) / (least + 12)).rounded(.down))
            return ((room - (count - 1) * 12) / count).rounded(.down)
        }
        switch kind {
        case .poster:
            let width = width(108)
            return CGSize(width: width, height: width * 1.5)
        case .thumbnail, .backdrop:
            let width = width(250)
            return CGSize(width: width, height: (width * 9 / 16).rounded())
        case .logo:
            let width = width(160)
            return CGSize(width: width, height: (width * 0.5).rounded())
        }
    }

    private func tile(_ choice: ArtworkModel.Choice, at index: Int, _ size: CGSize) -> some View {
        Button { Task { await model.choose(choice, kind) } } label: {
            PhoneArtworkTile(
                url: url(choice), stored: choice == .original ? model.originals[kind] : nil, size: size, isLogo: kind == .logo,
                isCurrent: model.current[kind] == choice, isSaving: model.saving == choice)
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityLabel(Text("artwork.picture \(index + 1)"))
        .accessibilityAddTraits(model.current[kind] == choice ? .isSelected : [])
    }

    private func url(_ choice: ArtworkModel.Choice) -> URL? {
        switch choice {
        case .offer(let offer): offer.preview(kind)
        case .original:
            dependencies.jellyfinImageService.imageURL(
                itemID: item.id, serverID: item.serverID, imageType: kind.type, tag: model.originalTags[kind],
                maxWidth: kind == .poster ? ImageWidth.card : ImageWidth.wideCard)
        }
    }

    @ViewBuilder
    private var message: some View {
        switch model.offers[kind] {
        case .loading, nil: ProgressView().frame(maxWidth: .infinity)
        case .empty: Text("artwork.none").phoneText(.body).opacity(0.7)
        case .noAnswer: Text("artwork.noAnswer").phoneText(.body).opacity(0.7)
        case .found: EmptyView()
        }
    }

    // MARK: - What happened

    private var note: some View {
        HStack(spacing: 4) {
            if let text = model.noteText {
                Text(text).multilineTextAlignment(.center).padding(.vertical, 12)
                if model.canUndo {
                    Button { Task { await model.undo() } } label: {
                        Text("artwork.undo")
                            .foregroundStyle(Color.Theme.nexusAmber)
                            .padding(.horizontal, 12)
                            .frame(minHeight: PhoneMetrics.touch)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .phoneText(.control)
        .padding(.horizontal, 20)
        .background { Capsule().fill(Color(red: 0.13, green: 0.13, blue: 0.16).opacity(0.97)) }
        .overlay { Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
        .opacity(model.noteText == nil ? 0 : 1)
        .animation(.easeOut(duration: 0.25), value: model.note)
        .onChange(of: model.note) { _, _ in
            if let text = model.noteText { UIAccessibility.post(notification: .announcement, argument: String(localized: text)) }
        }
    }
}

private struct PhoneArtworkTile: View {
    let url: URL?
    /// The file itself, once the server no longer has it.
    let stored: StoredPicture?
    let size: CGSize
    let isLogo: Bool
    let isCurrent: Bool
    let isSaving: Bool

    @State private var small: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            Color.white.opacity(0.063)
            if let stored {
                if let small { fitted(Image(uiImage: small)) } else { Color.clear.task { await shrink(stored) } }
            } else {
                AsyncCachedImage(url: url) { fitted($0) } placeholder: { Color.clear }
            }
            if isSaving {
                Color.black.opacity(0.5)
                ProgressView()
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay { shape.strokeBorder(isCurrent ? Color.Theme.nexusOrange : .white.opacity(0.2), lineWidth: isCurrent ? 2 : 0.5) }
        .overlay(alignment: .topLeading) {
            if isCurrent {
                Text("artwork.current")
                    .phoneText(.mark)
                    .foregroundStyle(Color.Theme.nexusInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.Theme.nexusOrange, in: Capsule())
                    .padding(8)
            }
        }
    }

    @ViewBuilder
    private func fitted(_ image: Image) -> some View {
        if isLogo {
            image.resizable().scaledToFit().padding(14)
        } else {
            image.resizable().scaledToFill().frame(width: size.width, height: size.height)
        }
    }

    private func shrink(_ stored: StoredPicture) async {
        guard let image = UIImage(data: stored.data), image.size.width > 0 else { return }
        let width = min(size.width * 3, image.size.width)
        small = await image.byPreparingThumbnail(
            ofSize: CGSize(width: width, height: width * image.size.height / image.size.width)) ?? image
    }
}
#endif
