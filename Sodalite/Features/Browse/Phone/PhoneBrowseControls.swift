#if os(iOS)
import SwiftUI

/// A few choices side by side in one piece of glass. The mark of the chosen one slides.
struct PhoneSegments<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    let selection: Value
    let metrics: PhoneBrowseMetrics
    let choose: (Value) -> Void

    @Namespace private var mark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let padding: CGFloat = metrics.isSmall ? 3 : 4
        let height = max(metrics.option.height, PhoneText.control.scaled(textSize) * 1.5 + 10)
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button { choose(option.value) } label: {
                    Text(verbatim: option.title)
                        .phoneText(metrics.isSmall ? .facts : .control)
                        .fontWeight(isOn ? .semibold : .medium)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .frame(minWidth: metrics.option.width, minHeight: height)
                        .background {
                            if isOn {
                                Capsule().fill(.white.opacity(0.2))
                                    .overlay { Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
                                    .matchedGeometryEffect(id: "mark", in: mark)
                            }
                        }
                        .opacity(isOn ? 1 : 0.82)
                        .padding(.vertical, max(padding, (PhoneMetrics.touch - height) / 2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.horizontal, padding)
        .foregroundStyle(.white)
        .background {
            // The touch areas reach past the glass where it is low.
            Color.clear.appGlass(in: Capsule(), shade: 0.36)
                .padding(.vertical, max(0, (PhoneMetrics.touch - height) / 2 - padding))
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.18), value: selection)
        .accessibilityElement(children: .contain)
    }
}

/// A way into something, at the top of a page of rows.
struct PhoneWayTile: View {
    let title: LocalizedStringKey
    let symbol: String
    let isSmall: Bool
    /// As high as what stands beside it.
    var fills = false
    var widest: CGFloat?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: isSmall ? 9 : 11) {
                Image(systemName: symbol).font(.system(size: isSmall ? 16 : 19, weight: .medium)).frame(width: isSmall ? 20 : 24)
                Text(title).phoneText(isSmall ? .facts : .control).fontWeight(.semibold).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 15)
            .padding(.vertical, 6)
            .frame(maxWidth: widest ?? (isSmall ? 240 : 300), minHeight: isSmall ? 46 : 58, maxHeight: fills ? .infinity : nil)
            .appGlass(in: RoundedRectangle(cornerRadius: isSmall ? 16 : 19), shade: 0.12, isDrawn: true)
        }
        .buttonStyle(PhonePressStyle())
    }
}

/// One short sentence and a way to ask again, in the place of rows that did not come.
struct PhoneTrouble: View {
    let text: Text
    let retry: () async -> Void

    var body: some View {
        VStack(spacing: 18) {
            text.phoneText(.body).foregroundStyle(.white.opacity(0.76)).multilineTextAlignment(.center)
            Button { Task { await retry() } } label: { Text("home.retry") }
                .buttonStyle(PhoneMainButtonStyle(height: 48, grows: false, isPrimary: false))
        }
        .padding(.horizontal, 30)
    }
}
#endif
