import SwiftUI

/// The name at the top of a settings page.
struct SettingsPageTitle: View {
    private let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        #if os(tvOS)
        Text(title)
            .font(AppType.pageTitle)
            .tracking(AppType.pageTitleTracking)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
        #else
        Text(title)
            .font(.largeTitle)
            .fontWeight(.bold)
            .frame(maxWidth: .infinity)
        #endif
    }
}
