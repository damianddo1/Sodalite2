import SwiftUI

extension ContainerValues {
    /// A heading or a note among settings rows: it stands on the page and the rows after it start a new card.
    @Entry var isOutsideSettingsCard = false
}

/// The rows of a settings page. On the iPhone they lie together on glass, a card for each heading;
/// everywhere else they are a plain column of tiles.
struct SettingsRows<Content: View>: View {
    var alignment = HorizontalAlignment.leading
    var spacing: CGFloat = 4
    @ViewBuilder let content: Content

    var body: some View {
        #if os(iOS)
        if PhoneLayout.isOn {
            PhoneSettingsCards { content }
        } else {
            VStack(alignment: alignment, spacing: spacing) { content }
        }
        #else
        VStack(alignment: alignment, spacing: spacing) { content }
        #endif
    }
}

/// What a hand-made settings row says: an icon, a title, a line about it, and a value at its end.
struct SettingsRowLabel: View {
    let icon: String
    let title: LocalizedStringKey
    let detail: Text
    var value: String?

    var body: some View {
        #if os(iOS)
        if PhoneLayout.isOn {
            PhoneSettingsRow(title: Text(title), detail: detail) {
                if let value { PhoneSettingsValue(text: value) }
            }
        } else {
            tile
        }
        #else
        tile
        #endif
    }

    private var tile: some View {
        HStack(spacing: 28) {
            Image(systemName: icon)
                .font(.title2)
                .frame(width: 56, alignment: .center)
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).fontWeight(.medium)
                detail.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let value {
                Text(value).font(.body).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(20)
    }
}
