#if os(tvOS)
import SwiftUI

/// The one slim glass bar above a grid (DESIGN.md, "Library"): type, genre, year, length, sort and how
/// many titles there are. Every control opens a small menu under it, which marks the current choice
/// and hands the focus back to the bar.
struct LibraryFilterBar: View {
    let choices: LibraryFilterChoices
    let count: (count: Int, isFinal: Bool)?
    let heading: String?
    let onShuffle: () -> Void
    let onMore: () -> Void
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if heading != nil {
                Text(verbatim: choices.type.title)
                    .font(AppType.pageTitle)
                    .tracking(AppType.pageTitleTracking)
                    .foregroundStyle(.white)
            }
            HStack(spacing: 4) {
                ForEach(choices.controls) { control in
                    BarMenu(isSet: control.isSet, menu: control.menu) {
                        HStack(spacing: 10) {
                            Text(verbatim: control.title)
                            Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).opacity(0.6)
                        }
                    }
                }
                moreMenu
                if choices.hasSomethingSet {
                    Button(action: onClear) { Text("library.bar.clear") }
                        .buttonStyle(GlassBarButtonStyle())
                }
                Spacer(minLength: 12)
                if let count { countLabel(count) }
            }
            .padding(6)
            .appGlass(in: Capsule(), shade: 0.12)
            .focusSection()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func countLabel(_ count: (count: Int, isFinal: Bool)) -> some View {
        Text("library.bar.count \(count.count)")
            .font(AppType.meta)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.7))
            .lineLimit(1)
            .fixedSize()
            .padding(.trailing, 24)
            .opacity(count.isFinal ? 1 : 0)
    }

    /// What the library could already do and the bar has no word of its own for.
    private var moreMenu: some View {
        BarMenu(isSet: false) {
            GlassMenu(title: String(localized: "library.bar.more"), groups: [[
                .init("action.shuffle", "shuffle", run: onShuffle),
                .init("library.bar.moreFilters", "line.3.horizontal.decrease", run: onMore),
            ]])
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 24, weight: .semibold)).frame(height: 32)
        }
        .accessibilityLabel(Text("library.bar.more"))
    }
}

/// A control of the bar that opens a menu under itself, and stays lit while it is open.
struct BarMenu<Label: View>: View {
    let isSet: Bool
    let menu: () -> GlassMenu
    @ViewBuilder let label: Label

    @State private var isOpen = false

    var body: some View {
        Button {
            guard let place = HoldMenus.shared.focusedFrame else { return }
            isOpen = menu().open(at: .under(place)) { isOpen = false }
        } label: { label }
            .buttonStyle(GlassBarButtonStyle(isSet: isSet))
            .environment(\.holdsMenu, isOpen)
    }
}

/// A control lying on a glass bar: plain text at rest, a soft light behind it under focus. It never
/// changes size, so nothing beside it moves.
struct GlassBarButtonStyle: ButtonStyle {
    var isSet = false

    @Environment(\.isFocused) private var hasFocus
    @Environment(\.holdsMenu) private var holdsMenu
    private var isFocused: Bool { hasFocus || holdsMenu }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(isSet ? AppType.tabSelected : AppType.tab)
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.white.opacity(isFocused || isSet ? 1 : 0.77))
            .padding(.horizontal, 24)
            .frame(height: 56)
            .background {
                if isFocused {
                    StandingDroplet(light: .neutral, isFocused: true)
                } else if isSet {
                    Capsule().fill(.white.opacity(0.10))
                }
            }
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}
#endif
