#if os(iOS)
import SwiftUI

extension EnvironmentValues {
    /// A folding phone that is closed: everything a little lower.
    @Entry var phoneSettingsIsShort = false
    /// Inside a card, where a row's button draws no tile of its own.
    @Entry var isInPhoneSettingsCard = false
}

/// Settings rows lying together on glass, with a hairline between them and a new card after every heading.
struct PhoneSettingsCards<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        // Told here: a row keeps the environment of where it was written, not of the card it is put in.
        Group(subviews: content.environment(\.isInPhoneSettingsCard, true)) { rows in
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Self.parts(rows.map(\.containerValues.isOutsideSettingsCard)), id: \.lowerBound) { part in
                    if rows[part.lowerBound].containerValues.isOutsideSettingsCard {
                        rows[part.lowerBound]
                    } else {
                        PhoneSettingsCard {
                            ForEach(rows[part]) { row in
                                row.overlay(alignment: .top) {
                                    if row.id != rows[part.lowerBound].id { PhoneSettingsLine() }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Runs of rows between the headings, and each heading by itself.
    static func parts(_ outside: [Bool]) -> [Range<Int>] {
        var parts: [Range<Int>] = []
        for (index, isOutside) in outside.enumerated() {
            if !isOutside, let last = parts.last, !outside[last.lowerBound] {
                parts[parts.count - 1] = last.lowerBound..<(index + 1)
            } else {
                parts.append(index..<(index + 1))
            }
        }
        return parts
    }
}

struct PhoneSettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.isInPhoneSettingsCard, true)
            .background { PhoneSettingsGlass(radius: 24) }
            .clipShape(RoundedRectangle(cornerRadius: 24))
    }
}

/// A row that stands by itself gets a card of its own.
struct PhoneSettingsAlone: ViewModifier {
    @Environment(\.isInPhoneSettingsCard) private var isInCard

    func body(content: Content) -> some View {
        if isInCard { content } else { PhoneSettingsCard { content } }
    }
}

/// Painted, not live: nothing passes behind a card that lies on the page's own ground.
struct PhoneSettingsGlass: View {
    let radius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(.white.opacity(0.085))
            .strokeBorder(
                LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0.07)], startPoint: .top, endPoint: .center),
                lineWidth: 0.5)
    }
}

private struct PhoneSettingsLine: View {
    var body: some View {
        Rectangle().fill(.white.opacity(0.13)).frame(height: 0.5).padding(.horizontal, 15)
    }
}

/// One line of a card.
struct PhoneSettingsRow<Trailing: View>: View {
    var icon: String?
    let title: Text
    var detail: Text?
    @ViewBuilder let trailing: Trailing
    @Environment(\.phoneSettingsIsShort) private var isShort

    var body: some View {
        HStack(spacing: 13) {
            if let icon {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(width: 24).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                title.phoneText(.control)
                detail?.phoneText(.cardDetail).opacity(0.66)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .foregroundStyle(.white)
        .padding(.horizontal, isShort ? 13 : 15)
        .padding(.vertical, isShort ? 7 : 9)
        .frame(minHeight: isShort ? 49 : 54)
        .contentShape(Rectangle())
    }
}

struct PhoneSettingsValue: View {
    let text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 7) {
            Text(verbatim: text).phoneText(.body).multilineTextAlignment(.trailing).lineLimit(2)
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)) }
        }
        .opacity(0.72)
    }
}

/// A switch, or a value with a menu of all it can be.
struct PhoneSettingsPicker<Value: Hashable>: View {
    let title: Text
    let detail: Text
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String
    @Environment(\.settingsValueScope) private var scope

    var body: some View {
        if options.count == 2, let on = true as? Value, options.contains(on), let off = false as? Value {
            Toggle(isOn: Binding(get: { selection == on }, set: { selection = $0 ? on : off })) { EmptyView() }
                .labelsHidden()
                .toggleStyle(PhoneSettingsSwitch(title: title, detail: fullDetail))
        } else {
            Menu {
                Picker(selection: $selection) {
                    ForEach(options, id: \.self) { Text(verbatim: label($0)).tag($0) }
                } label: { title }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                PhoneSettingsRow(title: title, detail: fullDetail) {
                    PhoneSettingsValue(text: label(selection), symbol: "chevron.up.chevron.down")
                        .frame(maxWidth: 170, alignment: .trailing)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .buttonStyle(PhoneSettingsPress())
        }
    }

    /// The whole phone's, and not just this profile's.
    private var fullDetail: Text {
        guard scope == .device else { return detail }
        let note = String(localized: "settings.scope.allProfiles", defaultValue: "For all profiles.")
        return Text("\(detail) \(Text(verbatim: note))")
    }
}

/// The system's own switch beside the row's words, in Nexus orange.
private struct PhoneSettingsSwitch: ToggleStyle {
    let title: Text
    let detail: Text

    func makeBody(configuration: Configuration) -> some View {
        PhoneSettingsRow(title: title, detail: detail) {
            Toggle(isOn: configuration.$isOn) { title }
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(Color.Theme.nexusOrange)
        }
    }
}

struct PhoneSettingsPress: ButtonStyle {
    var isSelected = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(configuration.isPressed || isSelected ? 0.15 : 0))
            .opacity(isEnabled ? 1 : 0.4)
    }
}
#endif
