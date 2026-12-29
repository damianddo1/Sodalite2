#if os(tvOS)
import SwiftUI

/// Where focus can sit inside the top bar. The content's own focus stays the content's business.
enum TopBarFocus: Hashable {
    case item(ShellTab)
}

/// One tab in the top bar: its title always, its icon where the design gives it one (DESIGN.md, "Top
/// bar"). The droplet behind the selected tab belongs to the bar, which slides one between items.
struct TopBarItem: View {
    let tab: ShellTab
    let isSelected: Bool
    /// The bar holds focus.
    let barIsFocused: Bool
    /// More tabs than fit with their titles: the others show their icon only, the way the bar always
    /// did before it had room for titles.
    var isCompact = false
    @FocusState.Binding var focus: TopBarFocus?
    let onClick: () -> Void

    private var isFocused: Bool { focus == .item(tab) }

    var body: some View {
        TopBarItemLabel(tab: tab, isSelected: isSelected, isCompact: isCompact)
            .contentShape(Capsule())
            // Only the selected tab takes focus while the bar is cold, so an up-press from the content
            // lands on it rather than on whichever tab happens to sit above (the sidebar's rule).
            .focusableSurface(barIsFocused || isSelected)
            .focused($focus, equals: .item(tab))
            .stableTap(isFocused: isFocused) {
                onClick()
            }
            .accessibilityLabel(tab.title)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// What a tab draws, apart from its focus, so the bar can also measure a copy nobody can reach.
struct TopBarItemLabel: View {
    let tab: ShellTab
    let isSelected: Bool
    let isCompact: Bool

    private var showsTitle: Bool {
        tab != .settings && (!isCompact || isSelected)
    }

    private var showsIcon: Bool {
        !showsTitle || tab == .home || tab == .search || tab == .browse(.library)
    }

    var body: some View {
        HStack(spacing: TopBarMetrics.labelSpacing) {
            if showsIcon {
                // .monochrome: "tv" renders hierarchically and would otherwise ignore the colour.
                Image(systemName: tab.systemImage)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 25, weight: isSelected ? .semibold : .medium))
            }
            if showsTitle {
                // Both weights keep their place and only cross-fade, so a tab is as wide selected as
                // not and the bar never shifts under the droplet.
                ZStack {
                    tab.title.font(AppType.tabSelected).opacity(isSelected ? 1 : 0)
                    tab.title.font(AppType.tab).opacity(isSelected ? 0 : 1)
                }
                .lineLimit(1)
                .fixedSize()
            }
        }
        .foregroundStyle(.white.opacity(isSelected ? 1 : 0.77))
        .padding(.horizontal, TopBarMetrics.itemHorizontalPadding)
        .frame(height: TopBarMetrics.itemHeight)
    }
}

/// The soft glass droplet on the selected tab. Drawn, not `glassEffect`: it lies on the bar's glass,
/// and glass on glass is what the design rules out. Brighter while the bar holds focus, so the
/// remote's place is plain from the couch.
struct TopBarDroplet: View {
    let light: ArtworkLight
    let isFocused: Bool

    var body: some View {
        Capsule()
            .fill(LinearGradient(
                stops: [
                    .init(color: .white.opacity(isFocused ? 0.42 : 0.19), location: 0),
                    .init(color: .white.opacity(isFocused ? 0.22 : 0.08), location: 0.52),
                    .init(color: .white.opacity(isFocused ? 0.32 : 0.14), location: 1),
                ],
                startPoint: .top, endPoint: .bottom
            ))
            .overlay {
                // The artwork's colour, pooling along the lower edge.
                Capsule().fill(EllipticalGradient(
                    colors: [light.one.color.opacity(isFocused ? 0.62 : 0.42), light.one.color.opacity(0)],
                    center: UnitPoint(x: 0.5, y: 1.25), startRadiusFraction: 0, endRadiusFraction: 0.75
                ))
            }
            .overlay {
                Capsule().strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(isFocused ? 0.85 : 0.48), location: 0),
                            .init(color: .white.opacity(isFocused ? 0.30 : 0.10), location: 0.38),
                            .init(color: .white.opacity(isFocused ? 0.26 : 0.08), location: 0.62),
                            .init(color: .white.opacity(isFocused ? 0.55 : 0.26), location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: isFocused ? 2 : 1
                )
            }
            .shadow(color: .black.opacity(0.23), radius: 8, y: 3)
            .shadow(color: light.one.color.opacity(isFocused ? 0.45 : 0.16), radius: isFocused ? 16 : 11)
    }
}

/// The time and who is watching, in the screen's corner without a container. The picture takes focus
/// only where there is another profile to switch to.
struct TopBarCorner: View {
    /// The profile switcher's tab is in the bar's set.
    let switchesProfiles: Bool
    let isSelected: Bool
    let barIsFocused: Bool
    @FocusState.Binding var focus: TopBarFocus?
    let onClick: () -> Void

    @Environment(\.appState) private var appState

    private var isFocused: Bool { focus == .item(.profiles) }

    var body: some View {
        HStack(spacing: 18) {
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.hour().minute())
                    .font(AppType.clock)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.78))
            }
            .accessibilityHidden(true)
            if let user = appState.activeUser {
                let avatar = SidebarProfileAvatar(user: user)
                    .frame(width: TopBarMetrics.avatarDiameter, height: TopBarMetrics.avatarDiameter)
                if switchesProfiles {
                    avatar
                        .overlay {
                            Circle().strokeBorder(.white, lineWidth: 3).padding(-6)
                                .opacity(isFocused ? 1 : (isSelected ? 0.5 : 0))
                        }
                        .contentShape(Circle())
                        .focusableSurface(barIsFocused || isSelected)
                        .focused($focus, equals: .item(.profiles))
                        .stableTap(isFocused: isFocused) { onClick() }
                        .scaleEffect(isFocused ? 1.1 : 1)
                        .animation(FocusResponse.card.animation, value: isFocused)
                        .accessibilityLabel(Text(verbatim: user.name))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                } else {
                    avatar.accessibilityHidden(true)
                }
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 6)
        .frame(height: TopBarMetrics.barHeight)
    }
}
#endif
