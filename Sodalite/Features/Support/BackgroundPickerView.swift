import SwiftUI

enum BackgroundPickerLayout {
    static let tvOSColumnCount = 3
    static let columnSpacing: CGFloat = 24
    static let previewAspectRatio: CGFloat = 16.0 / 9.0
    static let tvOSMetadataHeight: CGFloat = 144
    static let iOSMetadataHeight: CGFloat = 68

    #if os(tvOS)
    static let metadataHeight = tvOSMetadataHeight
    #else
    static let metadataHeight = iOSMetadataHeight
    #endif
}

struct BackgroundPickerView: View {
    @Environment(\.appearanceTheme) private var theme
    @Environment(\.dependencies) private var dependencies
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var preferences: AppearancePreferences {
        dependencies.appearancePreferences
    }

    private var columns: [GridItem] {
        #if os(tvOS)
        Array(
            repeating: GridItem(
                .flexible(),
                spacing: BackgroundPickerLayout.columnSpacing,
                alignment: .top
            ),
            count: BackgroundPickerLayout.tvOSColumnCount
        )
        #else
        [GridItem(.adaptive(
            minimum: horizontalSizeClass == .compact ? 155 : 280,
            maximum: 360
        ), spacing: 20, alignment: .top)]
        #endif
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                Text(String(
                    localized: "appearance.backgroundPicker.title",
                    defaultValue: "Background"
                ))
                .font(.largeTitle.bold())

                LazyVGrid(
                    columns: columns,
                    spacing: BackgroundPickerLayout.columnSpacing
                ) {
                    ForEach(BackgroundStyle.allCases) { style in
                        FocusableCard(
                            action: { preferences.backgroundStyle = style },
                            highlightsOnPress: true,
                            exposesButtonSemantics: true,
                            castsLiveShadow: true
                        ) { focused in
                            BackgroundStyleTile(
                                style: style,
                                accent: theme.accent,
                                controlColor: theme.palette.control.color,
                                selected: preferences.backgroundStyle == style,
                                focused: focused
                            )
                        }
                    }
                }
            }
            .screenContentInset()
        }
        .hidesNavigationBarChrome()
    }
}

private struct BackgroundStyleTile: View {
    let style: BackgroundStyle
    let accent: AccentPreset
    let controlColor: Color
    let selected: Bool
    let focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AppBackgroundView(
                theme: ResolvedAppearanceTheme(accent: accent, background: style),
                mode: focused && style.isAnimated ? .preview : .static
            )
            .aspectRatio(
                BackgroundPickerLayout.previewAspectRatio,
                contentMode: .fit
            )
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 8) {
                Text(style.title)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                Spacer(minLength: 0)

                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(
                height: BackgroundPickerLayout.metadataHeight,
                alignment: .top
            )
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 18)
                .fill(.white.opacity(focused ? 0.12 : 0.05))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(selected ? controlColor : .clear, lineWidth: 3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(Text(accessibilityValue))
    }

    private var accessibilityValue: String {
        selected ? String(localized: "appearance.selected", defaultValue: "Selected") : ""
    }
}
