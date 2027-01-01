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
        #elseif os(iOS)
        if PhoneLayout.isOn {
            PhoneSettingsTitle(title: title)
        } else {
            centered
        }
        #else
        centered
        #endif
    }

    #if !os(tvOS)
    private var centered: some View {
        Text(title)
            .font(.largeTitle)
            .fontWeight(.bold)
            .frame(maxWidth: .infinity)
    }
    #endif
}

#if os(iOS)
private struct PhoneSettingsTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .phoneText(.pageTitle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .containerValue(\.isOutsideSettingsCard, true)
    }
}
#endif

/// The title of a page that stands centred on every device but the iPhone.
struct SettingsSubpageTitle: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) { self.title = title }

    var body: some View {
        #if os(iOS)
        if PhoneLayout.isOn { PhoneSettingsTitle(title: title) } else { centered }
        #else
        centered
        #endif
    }

    private var centered: some View {
        Text(title)
            .font(.largeTitle)
            .fontWeight(.bold)
            .frame(maxWidth: .infinity)
    }
}
