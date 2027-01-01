#if os(iOS)
import SwiftUI

/// Search on the iPhone: one field, and under it recent searches, moods and genres until something is typed.
struct PhoneSearchPage: View {
    let vm: SearchViewModel
    let recent: RecentSearches?
    let isStart: Bool
    /// Whether there are rows to show before anything is typed.
    let hasStart: Bool
    let source: PhoneRowsSource
    @Binding var isEditing: Bool

    @FocusState private var isFocused: Bool
    @State private var size = CGSize.zero
    @State private var insets = EdgeInsets()

    var body: some View {
        let terms = isStart ? recent?.terms ?? [] : []
        PhoneRowsPage(
            source: source, look: AnyHashable([AnyHashable(terms), AnyHashable(mood)]), isInFront: true,
            status: status, restart: AnyHashable(vm.query)
        ) { space, _ in
            VStack(alignment: .leading, spacing: 0) {
                if !terms.isEmpty { recents(terms, space) }
            }
            .padding(.top, Self.field(space).maxY + 2)
        }
        .equatable()
        .scrollDismissesKeyboard(.immediately)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { insets = $0 }
        .overlay(alignment: .topLeading) {
            if size.width > 0 {
                let field = Self.field(PhonePageSpace(inside: size, insets: insets))
                bar(height: field.height)
                    .frame(width: field.width)
                    .padding(.leading, field.minX)
                    .padding(.top, field.minY)
                    .ignoresSafeArea()
            }
        }
        // The keyboard covers the page; it does not make it another shape.
        .ignoresSafeArea(.keyboard)
        .hidesToolbarBackground()
        .keepsPhoneMarks(until: vm.query)
        .onChange(of: vm.query) { _, _ in vm.scheduleSearch() }
        .onChange(of: isEditing) { _, isEditing in if isFocused != isEditing { isFocused = isEditing } }
        .onChange(of: isFocused) { _, isFocused in if isEditing != isFocused { isEditing = isFocused } }
    }

    private static func field(_ space: PhonePageSpace) -> CGRect {
        let window = PhoneLayout.windowInsets.top, margin = PhoneLayout.leading(space)
        let isAside = PhoneMetrics.keepsClockAside(space.insets)
        return switch space.metrics.shape {
        case .tall: CGRect(x: margin, y: max(window - 5, 18), width: space.size.width - margin - 70, height: 46)
        case .short: CGRect(
            x: margin, y: isAside ? 18 : max(window, 14), width: space.size.width - margin - max(space.rail + 8, 74), height: 42)
        // Up to the clock.
        case .openTall: CGRect(x: margin, y: 45, width: space.size.width - margin - 132, height: 46)
        case .padTall, .padWide:
            // Up to the profile, where the tabs are at the bottom.
            CGRect(x: margin, y: PhoneMetrics.padTop(space.insets, window: window) + 8,
                   width: min(620, space.size.width - margin
                       - (PhoneMetrics.padTabsAreBelow(space.insets, window: window) ? space.metrics.margin + 62 : margin)), height: 48)
        // Up to the fold.
        case .openWide: CGRect(x: margin, y: 22, width: space.size.width / 2 - margin, height: 46)
        }
    }

    // MARK: - The field

    private func bar(height: CGFloat) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .opacity(0.8)
                .accessibilityHidden(true)
            TextField(
                "", text: Bindable(vm).query,
                prompt: Text("search.phone.placeholder").foregroundStyle(.white.opacity(0.66)))
                .phoneText(.wideTitle)
                .fontWeight(.medium)
                .focused($isFocused)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit { isFocused = false }
                .frame(maxHeight: .infinity)
                .accessibilityLabel(Text("search.phone.placeholder"))
            if !vm.query.isEmpty {
                Button { vm.query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .symbolRenderingMode(.hierarchical)
                        .frame(width: PhoneMetrics.touch, height: PhoneMetrics.touch)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("library.bar.clear"))
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .padding(.leading, 15)
        .frame(height: height)
        .appGlass(in: Capsule(), shade: 0.36)
        // A tap beside the letters means the field too.
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: - Before typing

    private func recents(_ terms: [String], _ space: PhonePageSpace) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("search.recent").phoneText(.rowTitle).padding(.top, 22).accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 13) {
                    ForEach(terms, id: \.self) { term in
                        chip(Text(verbatim: term), symbol: "clock") {
                            isFocused = false
                            vm.query = term
                        }
                    }
                    chip(Text("library.bar.clear"), symbol: "xmark") { withAnimation { recent?.clear() } }
                }
                .padding(.vertical, 8)
            }
            .contentMargins(.horizontal, space.metrics.margin, for: .scrollContent)
            .mask {
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 22)
                }
            }
            // To the edge of the screen, as the rows under it go.
            .padding(.leading, -space.metrics.margin)
            .padding(.trailing, -space.metrics.margin)
        }
    }

    private func chip(_ text: Text, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).opacity(0.7)
                text.phoneText(.control).fontWeight(.medium).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.leading, 13)
            .padding(.trailing, 17)
            .frame(minHeight: 40)
            .frame(maxWidth: 260)
            .fixedSize(horizontal: true, vertical: false)
            .appGlass(in: Capsule(), shade: 0.12, isDrawn: true)
            .padding(.vertical, 2)
        }
        .buttonStyle(PhonePressStyle())
    }

    // MARK: - No rows

    private enum Mood: Hashable { case rows, hint, searching, failed(String), nothing(String) }

    private var mood: Mood {
        if isStart { return hasStart || recent?.terms.isEmpty == false ? .rows : .hint }
        if !vm.results.isEmpty { return .rows }
        if let error = vm.errorMessage, !vm.isSearching { return .failed(error) }
        let asked = vm.query.trimmingCharacters(in: .whitespaces)
        return vm.answered == asked && !vm.isSearching ? .nothing(asked) : .searching
    }

    private var status: AnyView? {
        switch mood {
        case .rows: nil
        case .hint: AnyView(Text("search.hint.startTyping").phoneText(.body).opacity(0.76))
        case .searching: AnyView(NexusLoader(.page))
        case .failed(let error): AnyView(PhoneTrouble(text: Text(verbatim: error)) { vm.scheduleSearch() })
        case .nothing(let asked): AnyView(
            VStack(spacing: 8) {
                Text("search.phone.nothing \(asked)").phoneText(.wideTitle)
                Text("search.phone.nothing.hint").phoneText(.body).opacity(0.74)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 30)
            .padding(.top, 34)
            .frame(maxHeight: .infinity, alignment: .top))
        }
    }
}
#endif
