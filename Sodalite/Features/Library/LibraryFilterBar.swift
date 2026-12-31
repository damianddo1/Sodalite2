#if os(tvOS)
import SwiftUI

/// The one slim glass bar above a grid (DESIGN.md, "Library"): type, genre, year, length, sort and how
/// many titles there are. Every control opens a small menu under it, which marks the current choice
/// and hands the focus back to the bar.
struct LibraryFilterBar: View {
    /// What the grid holds with nothing picked.
    let baseType: BrowseTab?
    @Binding var selection: LibraryFilterSelection
    let watch: Binding<WatchStatusFilter>?
    /// What the Studio menu offers beside All Studios. A library has far too many to list them all here;
    /// they are under More Filters.
    var studios: [String] = []
    /// Opened on the favorites, so their menu stays when they are switched off.
    var offersFavorites = false
    /// Nil where the grid has no order of its own to pick.
    let sort: LibrarySort?
    let facets: LibraryFacets?
    let count: (count: Int, isFinal: Bool)?
    let heading: String?
    let onSort: (LibrarySort) -> Void
    let onShuffle: () -> Void
    let onMore: () -> Void
    let onClear: () -> Void

    private var type: BrowseTab { selection.type ?? baseType ?? .library }
    private var isShowsOnly: Bool { type == .shows }
    private var hasSomethingSet: Bool { !selection.isEmpty || (watch?.wrappedValue ?? .all) != .all }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if heading != nil {
                Text(verbatim: type.title)
                    .font(AppType.pageTitle)
                    .tracking(AppType.pageTitleTracking)
                    .foregroundStyle(.white)
            }
            HStack(spacing: 4) {
                if baseType != nil { typeMenu }
                genreMenu
                yearMenu
                if !isShowsOnly { lengthMenu }
                if !studios.isEmpty || !selection.studios.isEmpty { studioMenu }
                if offersFavorites || selection.states.contains(.favorites) { favoritesMenu }
                if let watch { watchMenu(watch) }
                if let sort { sortMenu(sort) }
                moreMenu
                if hasSomethingSet {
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

    // MARK: - Menus

    /// `name` heads the open menu.
    private func menu(_ title: Text, _ name: String.LocalizationValue, isSet: Bool, items: @escaping () -> [GlassMenu.Item]) -> some View {
        BarMenu(isSet: isSet) { GlassMenu(title: String(localized: name), groups: [items()]) } label: {
            HStack(spacing: 10) {
                title
                Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).opacity(0.6)
            }
        }
    }

    /// One choice out of `values`. Nil values are written as `all`.
    private func choices<Value: Equatable>(
        _ values: [(String, Value)], current: Value?, choose: @escaping (Value) -> Void
    ) -> [GlassMenu.Item] {
        values.map { title, value in
            GlassMenu.Item(title, icon: .none, isChecked: value == current) { choose(value) }
        }
    }

    private var typeMenu: some View {
        menu(
            type == .library ? Text("library.bar.type") : Text(verbatim: type.title), "library.bar.type", isSet: type != .library
        ) {
            choices([
                (String(localized: "library.bar.allTypes"), BrowseTab.library), (BrowseTab.movies.title, .movies),
                (BrowseTab.shows.title, .shows),
            ], current: type) { selection.choose($0 == baseType ? nil : $0) }
        }
    }

    private var genreMenu: some View {
        let picked = selection.genres.sorted()
        let title: Text = switch picked.count {
        case 0: Text("library.bar.genre")
        case 1: Text(verbatim: picked[0])
        default: Text(verbatim: "\(picked[0]) +\(picked.count - 1)")
        }
        // What is picked is always listed, also before the lists have arrived.
        let genres = facets?.genres ?? picked
        return menu(title, "library.bar.genre", isSet: !picked.isEmpty) {
            choices(
                [(String(localized: "library.bar.allGenres"), String?.none)] + genres.map { ($0, .some($0)) },
                current: picked.isEmpty ? .some(nil) : picked.count > 1 ? nil
                    : genres.first { $0.caseInsensitiveCompare(picked[0]) == .orderedSame }.map { .some($0) }
            ) { selection.genres = $0.map { [$0] } ?? [] }
        }
    }

    private var yearMenu: some View {
        let title: Text = if let decade = selection.decade {
            Text(verbatim: Self.decadeTitle(decade))
        } else if let year = selection.years.min() {
            Text(verbatim: selection.years.count == 1 ? String(year) : "\(year) +\(selection.years.count - 1)")
        } else {
            Text("library.bar.year")
        }
        let decades = LibraryFilterSelection.decades(in: (facets?.years ?? []) + Array(selection.years))
        return menu(title, "library.bar.year", isSet: !selection.years.isEmpty) {
            choices(
                [(String(localized: "library.bar.anyYear"), Int?.none)] + decades.map { (Self.decadeTitle($0), .some($0)) },
                current: selection.years.isEmpty ? .some(nil) : selection.decade.map { .some($0) }
            ) { selection.years = $0.map(LibraryFilterSelection.years(ofDecade:)) ?? [] }
        }
    }

    static func decadeTitle(_ start: Int) -> String {
        String(format: String(localized: "library.bar.decade"), String(start))
    }

    private var lengthMenu: some View {
        menu(
            selection.length.map { Text(verbatim: $0.title) } ?? Text("library.bar.length"), "library.bar.length",
            isSet: selection.length != nil
        ) {
            choices(
                [(String(localized: "library.bar.anyLength"), LibraryLength?.none)]
                    + LibraryLength.allCases.map { ($0.title, .some($0)) },
                current: .some(selection.length)
            ) { selection.length = $0 }
        }
    }

    private var studioMenu: some View {
        let picked = selection.studios.sorted()
        let title: Text = switch picked.count {
        case 0: Text("library.bar.studio")
        case 1: Text(verbatim: Self.shortened(picked[0]))
        default: Text(verbatim: "\(Self.shortened(picked[0])) +\(picked.count - 1)")
        }
        let names = studios + picked.filter { !studios.contains($0) }
        return menu(title, "library.bar.studio", isSet: !picked.isEmpty) {
            choices(
                [(String(localized: "library.bar.allStudios"), String?.none)] + names.map { ($0, .some($0)) },
                current: picked.isEmpty ? .some(nil) : picked.count > 1 ? nil : .some(picked[0])
            ) { selection.studios = $0.map { [$0] } ?? [] }
        }
    }

    /// The bar's words keep their full width, and some studios have very long names.
    static func shortened(_ name: String) -> String {
        name.count <= 22 ? name : name.prefix(21).trimmingCharacters(in: .whitespaces) + "…"
    }

    private var favoritesMenu: some View {
        let isSet = selection.states.contains(.favorites)
        return menu(Text("library.filter.favorites"), "library.filter.favorites", isSet: isSet) {
            choices([
                (String(localized: "library.bar.allTitles"), false), (String(localized: "library.bar.favoritesOnly"), true),
            ], current: isSet) {
                if $0 { selection.states.insert(.favorites) } else { selection.states.remove(.favorites) }
            }
        }
    }

    private func watchMenu(_ watch: Binding<WatchStatusFilter>) -> some View {
        let isSet = watch.wrappedValue != .all
        return menu(
            isSet ? Text(watch.wrappedValue.localizedTitle) : Text("library.bar.watched"), "library.bar.watched", isSet: isSet
        ) {
            choices(WatchStatusFilter.allCases.map { (String(localized: $0.localizedTitle), $0) }, current: watch.wrappedValue) {
                watch.wrappedValue = $0
            }
        }
    }

    /// Picking the current order again turns it round, as it did in the sheet this replaces.
    private func sortMenu(_ sort: LibrarySort) -> some View {
        menu(Text("library.bar.sort \(Self.sortTitle(sort.key))"), "library.sort.title", isSet: false) {
            [LibrarySortKey.title, .dateAdded, .releaseDate, .rating, .runtime].map { key in
                let title = Self.sortTitle(key), isCurrent = key == sort.key
                return GlassMenu.Item(
                    isCurrent ? "\(title) · \(key.localizedDirection(descending: sort.descending))" : title, icon: .none,
                    isChecked: isCurrent
                ) { onSort(sort.toggled(to: key)) }
            }
        }
    }

    static func sortTitle(_ key: LibrarySortKey) -> String {
        switch key {
        case .title: String(localized: "library.sort.key.title")
        case .dateAdded: String(localized: "browse.row.recentlyAdded")
        case .releaseDate: String(localized: "library.bar.sort.releaseDate")
        case .rating: String(localized: "library.sort.key.rating")
        case .runtime: String(localized: "library.sort.key.runtime")
        }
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
private struct BarMenu<Label: View>: View {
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
