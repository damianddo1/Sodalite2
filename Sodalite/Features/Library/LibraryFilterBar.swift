#if os(tvOS)
import SwiftUI

/// The one slim glass bar above a grid (DESIGN.md, "Library"): type, genre, year, length, sort and how
/// many titles there are. Every control opens the system's own small glass menu beside it, which marks
/// the current choice and hands the focus back to the bar.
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

    private func menu(_ title: Text, isSet: Bool, @ViewBuilder content: () -> some View) -> some View {
        Menu(content: content) {
            HStack(spacing: 10) {
                title
                Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold)).opacity(0.6)
            }
        }
        .menuOrder(.fixed)
        .buttonStyle(GlassBarButtonStyle(isSet: isSet))
    }

    private var typeMenu: some View {
        menu(type == .library ? Text("library.bar.type") : Text(verbatim: type.title), isSet: type != .library) {
            Picker(selection: Binding(
                get: { type },
                set: { selection.choose($0 == baseType ? nil : $0) }
            )) {
                Text("library.bar.allTypes").tag(BrowseTab.library)
                Text(verbatim: BrowseTab.movies.title).tag(BrowseTab.movies)
                Text(verbatim: BrowseTab.shows.title).tag(BrowseTab.shows)
            } label: { EmptyView() }
                .pickerStyle(.inline)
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
        return menu(title, isSet: !picked.isEmpty) {
            Picker(selection: Binding(
                get: { picked.count == 1 ? genres.first { $0.caseInsensitiveCompare(picked[0]) == .orderedSame } : nil },
                set: { selection.genres = $0.map { [$0] } ?? [] }
            )) {
                Text("library.bar.allGenres").tag(String?.none)
                ForEach(genres, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            } label: { EmptyView() }
                .pickerStyle(.inline)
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
        return menu(title, isSet: !selection.years.isEmpty) {
            Picker(selection: Binding(
                get: { selection.decade },
                set: { selection.years = $0.map(LibraryFilterSelection.years(ofDecade:)) ?? [] }
            )) {
                Text("library.bar.anyYear").tag(Int?.none)
                ForEach(decades, id: \.self) { Text(verbatim: Self.decadeTitle($0)).tag(Int?.some($0)) }
            } label: { EmptyView() }
                .pickerStyle(.inline)
        }
    }

    static func decadeTitle(_ start: Int) -> String {
        String(format: String(localized: "library.bar.decade"), String(start))
    }

    private var lengthMenu: some View {
        menu(selection.length.map { Text(verbatim: $0.title) } ?? Text("library.bar.length"), isSet: selection.length != nil) {
            Picker(selection: $selection.length) {
                Text("library.bar.anyLength").tag(LibraryLength?.none)
                ForEach(LibraryLength.allCases, id: \.self) { Text(verbatim: $0.title).tag(LibraryLength?.some($0)) }
            } label: { EmptyView() }
                .pickerStyle(.inline)
        }
    }

    private var studioMenu: some View {
        let picked = selection.studios.sorted()
        let title: Text = switch picked.count {
        case 0: Text("library.bar.studio")
        case 1: Text(verbatim: Self.shortened(picked[0]))
        default: Text(verbatim: "\(Self.shortened(picked[0])) +\(picked.count - 1)")
        }
        let choices = studios + picked.filter { !studios.contains($0) }
        return menu(title, isSet: !picked.isEmpty) {
            Picker(selection: Binding(
                get: { picked.count == 1 ? picked[0] : nil },
                set: { selection.studios = $0.map { [$0] } ?? [] }
            )) {
                Text("library.bar.allStudios").tag(String?.none)
                ForEach(choices, id: \.self) { Text(verbatim: $0).tag(String?.some($0)) }
            } label: { EmptyView() }
                .pickerStyle(.inline)
        }
    }

    /// The bar's words keep their full width, and some studios have very long names.
    static func shortened(_ name: String) -> String {
        name.count <= 22 ? name : name.prefix(21).trimmingCharacters(in: .whitespaces) + "…"
    }

    private var favoritesMenu: some View {
        let isSet = selection.states.contains(.favorites)
        return menu(Text("library.filter.favorites"), isSet: isSet) {
            Picker(selection: Binding(
                get: { isSet },
                set: { if $0 { selection.states.insert(.favorites) } else { selection.states.remove(.favorites) } }
            )) {
                Text("library.bar.allTitles").tag(false)
                Text("library.bar.favoritesOnly").tag(true)
            } label: { EmptyView() }
                .pickerStyle(.inline)
        }
    }

    private func watchMenu(_ watch: Binding<WatchStatusFilter>) -> some View {
        let isSet = watch.wrappedValue != .all
        return menu(isSet ? Text(watch.wrappedValue.localizedTitle) : Text("library.bar.watched"), isSet: isSet) {
            Picker(selection: watch) {
                ForEach(WatchStatusFilter.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
            } label: { EmptyView() }
                .pickerStyle(.inline)
        }
    }

    /// Picking the current order again turns it round, as it did in the sheet this replaces.
    private func sortMenu(_ sort: LibrarySort) -> some View {
        menu(Text("library.bar.sort \(Self.sortTitle(sort.key))"), isSet: false) {
            ForEach([LibrarySortKey.title, .dateAdded, .releaseDate, .rating, .runtime], id: \.self) { key in
                Button { onSort(sort.toggled(to: key)) } label: {
                    if key == sort.key {
                        Label {
                            Text(verbatim: Self.sortTitle(key))
                            Text(verbatim: key.localizedDirection(descending: sort.descending))
                        } icon: { Image(systemName: "checkmark") }
                    } else {
                        Text(verbatim: Self.sortTitle(key))
                    }
                }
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
        Menu {
            Button(action: onShuffle) { Label("action.shuffle", systemImage: "shuffle") }
            Button(action: onMore) { Label("library.bar.moreFilters", systemImage: "line.3.horizontal.decrease") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 24, weight: .semibold)).frame(height: 32)
        }
        .menuOrder(.fixed)
        .buttonStyle(GlassBarButtonStyle())
        .accessibilityLabel(Text("library.bar.more"))
    }
}

/// A control lying on a glass bar: plain text at rest, a soft light behind it under focus. It never
/// changes size, so nothing beside it moves.
struct GlassBarButtonStyle: ButtonStyle {
    var isSet = false

    @Environment(\.isFocused) private var isFocused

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
                    TopBarDroplet(light: .neutral, isFocused: true)
                } else if isSet {
                    Capsule().fill(.white.opacity(0.10))
                }
            }
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }
}
#endif
