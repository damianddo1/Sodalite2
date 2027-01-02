#if os(tvOS)
import SwiftUI

/// A way into something, near the top of a page of rows: an icon, a title and one line about it.
struct PageEntryTile: View {
    let title: LocalizedStringKey
    let detail: Text?
    let systemImage: String
    var height: CGFloat = 108
    let action: () -> Void

    var body: some View {
        FocusableCard(action: action, exposesButtonSemantics: true, pressesAsButton: true) { isFocused in
            HStack(spacing: 20) {
                Image(systemName: systemImage)
                    .font(.system(size: 34, weight: .medium))
                    .frame(width: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(AppType.button)
                    if let detail {
                        detail.cardSubtitleStyle().foregroundStyle(.white.opacity(0.7))
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 26)
            .frame(width: 430, height: height)
            .background {
                RoundedRectangle(cornerRadius: 24).fill(.white.opacity(isFocused ? 0.16 : 0))
            }
            .appGlass(in: RoundedRectangle(cornerRadius: 24), shade: 0.12, isDrawn: true)
            .overlay(MediaFocusRing(cornerRadius: 24, isFocused: isFocused))
            .neutralLight(isFocused: isFocused)
            .accessibilityElement(children: .combine)
        }
    }
}
#endif
