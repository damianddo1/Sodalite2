import SwiftUI

#if os(tvOS)
/// The people of a title in one sideways row: who made it, who wrote it, who is in it. The logo and
/// the heading stand over it, so the page is still named once its first screen has gone.
struct CastCrewRow<Logo: View>: View {
    let groups: [CreditGroup]
    /// The page's own light, for the plain tile of somebody without a photo.
    let light: ArtworkLight
    var focusedID: FocusState<String?>.Binding
    let onSelect: (CreditPerson) -> Void
    @ViewBuilder let logo: () -> Logo

    /// Where focus was in the row, so coming back up from the rows below finds it again.
    @State private var lastID: String?
    private var metrics: LayoutMetrics { .tv }

    var body: some View {
        let first = groups.first?.people.first?.id
        VStack(spacing: 0) {
            logo()
                .frame(width: 460)
            Text("detail.cast")
                .rowTitleStyle()
                .padding(.top, 14)
                .padding(.bottom, 6)
            RowScrollView(leading: metrics.rowInset, trailing: metrics.rowInset, vertical: metrics.rowVerticalPadding) {
                LazyHStack(alignment: .top, spacing: metrics.itemSpacing) {
                    ForEach(groups) { group in
                        if group.id != groups.first?.id {
                            CreditGroupMark(name: group.kind.label(count: group.people.count))
                        }
                        ForEach(group.people) { person in
                            CreditCard(person: person, group: group, light: light) { onSelect(person) }
                                .focused(focusedID, equals: person.id)
                        }
                    }
                }
            }
            .focusSectionCompat()
            // The system would pick whoever stands nearest under the button that was left.
            .defaultFocus(focusedID, lastID ?? first, priority: .userInitiated)
            .onChange(of: focusedID.wrappedValue) { _, id in if let id { lastID = id } }
        }
        .titlePageSection(.people)
    }
}

enum CreditCardSize {
    static let photo = CGSize(width: 250, height: 375)
    /// Two lines of a name and two of a role. Fixed, so nobody's long name moves the next row.
    static let caption: CGFloat = 140
}

/// Between two groups: a faint line as tall as the photos, and the next group's name on its side.
private struct CreditGroupMark: View {
    let name: String

    var body: some View {
        HStack(spacing: 30) {
            Rectangle()
                .fill(.white.opacity(0.18))
                .frame(width: 1.5)
            Text(verbatim: name)
                .font(AppType.font(size: 24, weight: AppType.Weight.selected))
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize()
                .rotationEffect(.degrees(-90))
                .frame(width: 30)
        }
        .frame(height: CreditCardSize.photo.height)
        .padding(.leading, 28)
        .padding(.trailing, 4)
        // Every card says which group it belongs to.
        .accessibilityHidden(true)
    }
}

private struct CreditCard: View {
    let person: CreditPerson
    let group: CreditGroup
    let light: ArtworkLight
    let onSelect: () -> Void

    var body: some View {
        let caption = person.caption(in: group.kind)
        FocusableCard(action: onSelect, exposesButtonSemantics: true, pressesAsButton: true) { isFocused in
            VStack(spacing: 14) {
                AsyncCachedImage(url: person.photos.first, fallbackURL: person.photos.dropFirst().first) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    PersonTile(light: light)
                }
                .frame(width: CreditCardSize.photo.width, height: CreditCardSize.photo.height)
                .clipShape(RoundedRectangle(cornerRadius: ArtworkCorner.radius))
                .overlay(MediaFocusRing(cornerRadius: ArtworkCorner.radius, isFocused: isFocused))
                .artworkLight(ArtworkSource(person.photos.first, person.photos.dropFirst().first), isFocused: isFocused)

                VStack(spacing: 4) {
                    Text(verbatim: person.name)
                        .font(AppType.font(size: 28, weight: AppType.Weight.control))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    if let caption {
                        Text(verbatim: caption)
                            .font(AppType.font(size: 24, weight: AppType.Weight.body))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(2)
                            .minimumScaleFactor(0.9)
                    }
                }
                .multilineTextAlignment(.center)
                .frame(width: CreditCardSize.photo.width, height: CreditCardSize.caption, alignment: .top)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [person.name, caption, group.kind.label(count: group.people.count)]
                .compactMap { $0 }.joined(separator: ", ")))
        }
    }
}
#endif

/// Somebody without a photo: the page's colour, very dark, and a plain figure.
struct PersonTile: View {
    let light: ArtworkLight
    var iconSize: CGFloat = 92

    var body: some View {
        let tone = light.one
        ZStack {
            Color(.sRGB, red: 0.05 + tone.red * 0.14, green: 0.05 + tone.green * 0.14, blue: 0.06 + tone.blue * 0.14)
            Image(systemName: "person.fill")
                .font(.system(size: iconSize))
                .foregroundStyle(.white.opacity(0.28))
        }
    }
}
