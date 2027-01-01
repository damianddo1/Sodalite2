#if !os(macOS)
import SwiftUI

/// What the bar above a grid offers: type, genre, year, length, sort and so on, each with its menu. The
/// Apple TV and the iPhone draw the bar each in their own way.
@MainActor
struct LibraryFilterChoices {
    struct Control: Identifiable {
        let id: String
        let title: String
        let isSet: Bool
        let menu: () -> GlassMenu
    }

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
    /// Off for a grid of something other than films and shows, which only has an order.
    var narrows = true
    let onSort: (LibrarySort) -> Void

    var type: BrowseTab { selection.type ?? baseType ?? .library }
    private var isShowsOnly: Bool { type == .shows }
    var hasSomethingSet: Bool { !selection.isEmpty || (watch?.wrappedValue ?? .all) != .all }

    var controls: [Control] {
        var controls: [Control] = []
        if narrows {
            if baseType != nil { controls.append(typeControl) }
            controls += [genreControl, yearControl]
            if !isShowsOnly { controls.append(lengthControl) }
            if !studios.isEmpty || !selection.studios.isEmpty { controls.append(studioControl) }
            if offersFavorites || selection.states.contains(.favorites) { controls.append(favoritesControl) }
        }
        if let watch { controls.append(watchControl(watch)) }
        if let sort { controls.append(sortControl(sort)) }
        return controls
    }

    /// `name` heads the open menu.
    private func control(
        _ title: String, _ name: String, isSet: Bool, items: @escaping () -> [GlassMenu.Item]
    ) -> Control {
        Control(id: name, title: title, isSet: isSet) {
            GlassMenu(title: String(localized: String.LocalizationValue(name)), groups: [items()])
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

    private var typeControl: Control {
        control(
            type == .library ? String(localized: "library.bar.type") : type.title, "library.bar.type", isSet: type != .library
        ) {
            choices([
                (String(localized: "library.bar.allTypes"), BrowseTab.library), (BrowseTab.movies.title, .movies),
                (BrowseTab.shows.title, .shows),
            ], current: type) { selection.choose($0 == baseType ? nil : $0) }
        }
    }

    private var genreControl: Control {
        let picked = selection.genres.sorted()
        let title: String = switch picked.count {
        case 0: String(localized: "library.bar.genre")
        case 1: picked[0]
        default: "\(picked[0]) +\(picked.count - 1)"
        }
        // What is picked is always listed, also before the lists have arrived.
        let genres = facets?.genres ?? picked
        return control(title, "library.bar.genre", isSet: !picked.isEmpty) {
            choices(
                [(String(localized: "library.bar.allGenres"), String?.none)] + genres.map { ($0, .some($0)) },
                current: picked.isEmpty ? .some(nil) : picked.count > 1 ? nil
                    : genres.first { $0.caseInsensitiveCompare(picked[0]) == .orderedSame }.map { .some($0) }
            ) { selection.genres = $0.map { [$0] } ?? [] }
        }
    }

    private var yearControl: Control {
        let title: String = if let decade = selection.decade {
            LibraryFilterSelection.title(ofDecade: decade)
        } else if let year = selection.years.min() {
            selection.years.count == 1 ? String(year) : "\(year) +\(selection.years.count - 1)"
        } else {
            String(localized: "library.bar.year")
        }
        let decades = LibraryFilterSelection.decades(in: (facets?.years ?? []) + Array(selection.years))
        return control(title, "library.bar.year", isSet: !selection.years.isEmpty) {
            choices(
                [(String(localized: "library.bar.anyYear"), Int?.none)] + decades.map { (LibraryFilterSelection.title(ofDecade: $0), .some($0)) },
                current: selection.years.isEmpty ? .some(nil) : selection.decade.map { .some($0) }
            ) { selection.years = $0.map(LibraryFilterSelection.years(ofDecade:)) ?? [] }
        }
    }

    private var lengthControl: Control {
        control(
            selection.length?.title ?? String(localized: "library.bar.length"), "library.bar.length",
            isSet: selection.length != nil
        ) {
            choices(
                [(String(localized: "library.bar.anyLength"), LibraryLength?.none)]
                    + LibraryLength.allCases.map { ($0.title, .some($0)) },
                current: .some(selection.length)
            ) { selection.length = $0 }
        }
    }

    private var studioControl: Control {
        let picked = selection.studios.sorted()
        let title: String = switch picked.count {
        case 0: String(localized: "library.bar.studio")
        case 1: Self.shortened(picked[0])
        default: "\(Self.shortened(picked[0])) +\(picked.count - 1)"
        }
        let names = studios + picked.filter { !studios.contains($0) }
        return control(title, "library.bar.studio", isSet: !picked.isEmpty) {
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

    private var favoritesControl: Control {
        let isSet = selection.states.contains(.favorites)
        return control(String(localized: "library.filter.favorites"), "library.filter.favorites", isSet: isSet) {
            choices([
                (String(localized: "library.bar.allTitles"), false), (String(localized: "library.bar.favoritesOnly"), true),
            ], current: isSet) {
                if $0 { selection.states.insert(.favorites) } else { selection.states.remove(.favorites) }
            }
        }
    }

    private func watchControl(_ watch: Binding<WatchStatusFilter>) -> Control {
        let isSet = watch.wrappedValue != .all
        return control(
            isSet ? String(localized: watch.wrappedValue.localizedTitle) : String(localized: "library.bar.watched"), "library.bar.watched", isSet: isSet
        ) {
            choices(WatchStatusFilter.allCases.map { (String(localized: $0.localizedTitle), $0) }, current: watch.wrappedValue) {
                watch.wrappedValue = $0
            }
        }
    }

    /// Picking the current order again turns it round, as it did in the sheet this replaces.
    private func sortControl(_ sort: LibrarySort) -> Control {
        control(String(localized: "library.bar.sort \(Self.sortTitle(sort.key))"), "library.sort.title", isSet: false) {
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
}
#endif
