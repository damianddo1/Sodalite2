#if os(iOS)
import AetherEngine
import Combine
import SwiftUI

/// A page of rows that are dragged into order by the handle at their end, with a switch before it. The
/// system's own list, for its handles, its scrolling at the edges and its VoiceOver actions.
struct PhoneArrangePage<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.phoneSettingsMargin) private var margin

    var body: some View {
        // Rows run on under a bar at the side, and only what is in them stays clear of it: cards without
        // their corners. So the list is told of the bar as a margin.
        GeometryReader { geometry in
            List { content }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .contentMargins(.leading, (margin ?? 20) + geometry.safeAreaInsets.leading, for: .scrollContent)
                .contentMargins(.trailing, (margin ?? 20) + geometry.safeAreaInsets.trailing, for: .scrollContent)
                .contentMargins(.top, 4, for: .scrollContent)
                .contentMargins(.bottom, 32, for: .scrollContent)
                .listSectionSpacing(18)
                .environment(\.editMode, .constant(.active))
                .environment(\.defaultMinListRowHeight, PhoneMetrics.touch)
                .environment(\.isInPhoneSettingsCard, true)
                .ignoresSafeArea(.container, edges: .horizontal)
        }
    }
}

extension View {
    /// The glass of a settings card, a row at a time.
    func phoneArrangeRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.white.opacity(0.085))
            .listRowSeparatorTint(.white.opacity(0.13))
            .deleteDisabled(true)
    }

    /// What stands above a card, in a section's header: a row's own corners would cut into it.
    func phoneArrangeNote() -> some View {
        foregroundStyle(.white)
            .textCase(nil)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 14)
            .listRowInsets(EdgeInsets())
    }
}

/// One row: its name, which is a button where it can be renamed, and its switch.
struct PhoneArrangeItem: View {
    let title: Text
    var detail: Text?
    let isOn: Bool
    var rename: (() -> Void)?
    let toggle: () -> Void
    @Environment(\.phoneSettingsIsShort) private var isShort

    var body: some View {
        HStack(spacing: 12) {
            if let rename {
                Button(action: rename) {
                    HStack(spacing: 8) {
                        name
                        Image(systemName: "pencil").font(.system(size: 13, weight: .semibold)).opacity(0.5)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: PhoneMetrics.touch, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.white)
                .accessibilityHint(Text("home.customize.rename"))
            } else {
                name.frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle(isOn: Binding(get: { isOn }, set: { _ in toggle() })) { title }
                .labelsHidden()
                .tint(Color.Theme.nexusOrange)
        }
        .foregroundStyle(.white)
        .padding(.leading, isShort ? 13 : 15)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .frame(minHeight: isShort ? 49 : 54)
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: 2) {
            title.phoneText(.control)
            detail?.phoneText(.cardDetail).opacity(0.66)
        }
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .opacity(isOn ? 1 : 0.6)
    }
}

/// The subtitle choices on a picture, drawn by the player's own subtitle view.
struct PhoneSubtitleSample: View {
    let preferences: PlaybackPreferences

    private static let cue = [SubtitleCue(
        id: 0, startTime: 0, endTime: 10,
        body: .text(String(localized: "settings.playback.subtitle.sample", defaultValue: "This is how your subtitles look.")))]

    var body: some View {
        SubtitleOverlayView(
            cues: Self.cue, currentTime: 5, maxCueDuration: 10, secondaryCues: [], secondaryMaxCueDuration: 0,
            fontSize: preferences.subtitleFontSize, textColor: preferences.subtitleColor,
            background: preferences.subtitleBackground, delaySeconds: 0,
            verticalPosition: preferences.subtitleVerticalPosition, font: preferences.subtitleFont,
            weight: preferences.subtitleWeight, controlsVisible: false, assRenderer: nil,
            assReloadSignal: .init(), activeSubtitleCodec: nil, hasSecondaryTrack: false, role: .textStackAtBottom)
            // The usual place is measured for a whole screen; here it is as far up as it looks on one.
            .offset(y: preferences.subtitleVerticalPosition == .default ? 55 : 0)
        .frame(maxWidth: .infinity)
        .frame(height: 176)
        .background { scene }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
        .accessibilityElement(children: .combine)
        .containerValue(\.isOutsideSettingsCard, true)
    }

    private var scene: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.16, green: 0.2, blue: 0.42), Color(red: 0.78, green: 0.4, blue: 0.3)],
                startPoint: .top, endPoint: .bottom)
            Circle().fill(Color(red: 1, green: 0.86, blue: 0.66)).frame(width: 54).offset(x: 70, y: -24)
            Ellipse().fill(Color(red: 0.1, green: 0.1, blue: 0.2)).frame(width: 620, height: 150).offset(x: -120, y: 104)
            Ellipse().fill(Color(red: 0.06, green: 0.06, blue: 0.13)).frame(width: 560, height: 120).offset(x: 150, y: 112)
        }
    }
}
#endif
