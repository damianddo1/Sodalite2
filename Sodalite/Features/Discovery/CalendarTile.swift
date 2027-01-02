#if os(tvOS)
import SwiftUI

/// The way into the release calendar: what it is, what comes next, and the next few days as they look in it.
struct CalendarTile: View {
    let look: CalendarTileLook
    let action: () -> Void

    static let height: CGFloat = 272

    var body: some View {
        FocusableCard(action: action, exposesButtonSemantics: true, pressesAsButton: true) { isFocused in
            HStack(spacing: 34) {
                VStack(alignment: .leading, spacing: 0) {
                    Image(systemName: "calendar")
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(Color.Theme.nexusAmber)
                    Spacer(minLength: 0)
                    Text("calendar.title")
                        .font(AppType.font(size: 42, weight: AppType.Weight.display))
                        .tracking(-0.8)
                    Text("calendar.about")
                        .font(AppType.font(size: 24, weight: AppType.Weight.body))
                        .foregroundStyle(.white.opacity(0.74))
                        .lineLimit(2)
                        .padding(.top, 6)
                    if let line = look.line {
                        Text(verbatim: line)
                            .font(AppType.font(size: 25, weight: 620))
                            .foregroundStyle(Color.Theme.nexusAmber)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .padding(.top, 14)
                    }
                }
                .frame(width: 400, alignment: .leading)
                HStack(spacing: 14) {
                    ForEach(look.days) { CalendarTileDay(shown: $0, width: 138, height: 208, number: 30, name: 22) }
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 32)
            .padding(.vertical, 32)
            .frame(height: Self.height)
            .background {
                // Its own dark ground: the light of the pictures stands around the card, not in its words.
                RoundedRectangle(cornerRadius: 28).fill(Color(red: 0.07, green: 0.07, blue: 0.09).opacity(isFocused ? 0.9 : 0.4))
            }
            .appGlass(in: RoundedRectangle(cornerRadius: 28), shade: 0.12, isDrawn: true)
            .overlay(MediaFocusRing(cornerRadius: 28, isFocused: isFocused))
            .artworkLight(ArtworkSource(look.days.first?.url), isFocused: isFocused)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: look.words))
        }
    }
}
#endif

#if os(iOS)
import SwiftUI

/// The calendar's card on the iPhone and the iPad: wider and taller than the tiles beside it, with the next days on it.
struct PhoneCalendarTile: View {
    let look: CalendarTileLook
    let isSmall: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: isSmall ? 20 : 24)
        Button(action: action) {
            VStack(alignment: .leading, spacing: isSmall ? 12 : 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("calendar.title").phoneText(.hero(isSmall ? 20 : 23))
                        if let line = look.line {
                            Text(verbatim: line).phoneText(.control).foregroundStyle(Color.Theme.nexusAmber)
                        } else {
                            Text("calendar.about").phoneText(.body).foregroundStyle(.white.opacity(0.76))
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    Spacer(minLength: 0)
                    Image(systemName: "calendar")
                        .font(.system(size: isSmall ? 20 : 23, weight: .medium))
                        .foregroundStyle(Color.Theme.nexusAmber)
                }
                HStack(spacing: isSmall ? 7 : 8) {
                    ForEach(look.days) { CalendarTileDay(shown: $0, width: nil, height: isSmall ? 92 : 104, number: 19, name: 12) }
                }
            }
            .foregroundStyle(.white)
            .padding(isSmall ? 14 : 16)
            .frame(maxWidth: 480)
            .appGlass(in: shape, shade: 0.2, isDrawn: true)
            .contentShape(shape)
        }
        .buttonStyle(PhonePressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: look.words))
        .accessibilityAddTraits(.isButton)
    }
}
#endif

import SwiftUI

/// One of the next days on the card: its picture with the day written over it.
struct CalendarTileDay: View {
    let shown: CalendarTileLook.Day
    let width: CGFloat?
    let height: CGFloat
    let number: CGFloat
    let name: CGFloat

    var body: some View {
        Color.white.opacity(0.06)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .overlay {
                AsyncCachedImage(url: shown.url) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Color.clear }
            }
            .overlay {
                LinearGradient(
                    stops: [.init(color: .black.opacity(0), location: 0.4), .init(color: .black.opacity(0.88), location: 0.95)],
                    startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: shown.isToday ? String(localized: "calendar.isToday") : shown.day.weekdayShort())
                        .font(AppType.font(size: name, weight: 600))
                        .foregroundStyle(shown.isToday ? Color.Theme.nexusAmber : .white.opacity(0.86))
                    Text(verbatim: "\(shown.day.day)").font(AppType.font(size: number, weight: 700)).foregroundStyle(.white)
                }
                .lineLimit(1)
                .padding(.leading, height * 0.06)
                .padding(.bottom, height * 0.045)
            }
            .overlay(alignment: .topTrailing) {
                if shown.count > 1 {
                    Text(verbatim: "+\(shown.count - 1)")
                        .font(AppType.font(size: name, weight: 640))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.9), radius: 3)
                        .padding(height * 0.05)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: height * 0.068))
    }
}

extension CalendarTileLook {
    var words: String {
        [String(localized: "calendar.title"), String(localized: "calendar.about"), line].compactMap { $0 }.joined(separator: ". ")
    }
}
