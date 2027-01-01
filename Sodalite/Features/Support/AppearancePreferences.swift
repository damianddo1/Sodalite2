import Foundation
import Observation
import SwiftUI

/// What a profile chose for how the app looks. Every accent and background is open to everyone.
@Observable
@MainActor
final class AppearancePreferences {

    typealias AccentChoice = AccentPreset

    // MARK: - Continue Watching image

    enum ContinueWatchingImage: String, CaseIterable, Identifiable, Sendable {
        case still     // the episode's own frame
        case backdrop  // the show's landscape backdrop
        case thumb     // the show's landscape Thumb promo art

        var id: String { rawValue }

        /// Literal keys/defaults so `String(localized:defaultValue:)` compile-time-literal requirement holds.
        var title: String {
            switch self {
            case .still:
                String(localized: "settings.appearance.cwImage.still", defaultValue: "Episode image")
            case .backdrop:
                String(localized: "settings.appearance.cwImage.backdrop", defaultValue: "Backdrop")
            case .thumb:
                String(localized: "settings.appearance.cwImage.thumb", defaultValue: "Thumb")
            }
        }
    }

    // MARK: - Continue Watching size

    /// How wide the Continue Watching and Next Up cards are on Apple TV. A size of its own, so the
    /// larger-cards switch leaves these two rows alone.
    enum ContinueWatchingSize: String, CaseIterable, Identifiable, Sendable {
        case small
        case medium
        case large

        var id: String { rawValue }

        var cardSize: CGSize {
            switch self {
            case .small: LayoutMetrics.tv.landscapeSize
            case .medium: CGSize(width: 460, height: 259)
            case .large: CGSize(width: 540, height: 304)
            }
        }

        /// Pixels to ask the server for: two per point, and the lift of the selected card on top.
        var imageWidth: Int {
            switch self {
            case .small: ImageWidth.wideCard
            case .medium: ImageWidth.wideCardMedium
            case .large: ImageWidth.wideCardLarge
            }
        }

        /// Literal keys/defaults so `String(localized:defaultValue:)` compile-time-literal requirement holds.
        var title: String {
            switch self {
            case .small:
                String(localized: "settings.playback.subtitle.size.small", defaultValue: "Small")
            case .medium:
                String(localized: "settings.playback.subtitle.size.medium", defaultValue: "Medium")
            case .large:
                String(localized: "settings.playback.subtitle.size.large", defaultValue: "Large")
            }
        }
    }

    // MARK: - Upright artwork

    /// What the 4:5 hero on an upright iPhone shows (Home's banner, the detail pages). The backdrop
    /// by default: most posters carry the title printed at the foot, under the logo and the facts.
    enum UprightArtwork: String, CaseIterable, Identifiable, Sendable {
        case backdrop
        case poster

        var id: String { rawValue }

        /// Literal keys/defaults so `String(localized:defaultValue:)` compile-time-literal requirement holds.
        var title: String {
            switch self {
            case .backdrop:
                String(localized: "settings.appearance.uprightArtwork.backdrop", defaultValue: "Backdrop")
            case .poster:
                String(localized: "settings.appearance.uprightArtwork.poster", defaultValue: "Poster")
            }
        }
    }

    // MARK: - Navigation style

    /// Sodalite#140. tvOS only: the shell navigates either from the bar across the top or from the
    /// collapsing sidebar tvOS 26 uses in Apple TV, Music and Podcasts. iOS and iPadOS are on the
    /// sidebar unconditionally and ignore this. It still rides the appearance payload, so a second
    /// Apple TV inherits the choice; iPhone and iPad only carry the value rather than forming an
    /// opinion of their own, which is why the payload field is optional (see CloudSyncPayloads).
    enum NavigationStyle: String, CaseIterable, Identifiable, Sendable {
        case topBar
        case sidebar

        var id: String { rawValue }

        /// Literal keys/defaults so `String(localized:defaultValue:)` compile-time-literal requirement holds.
        var title: String {
            switch self {
            case .topBar:
                String(localized: "settings.tabs.navigation.topBar", defaultValue: "Top bar")
            case .sidebar:
                String(localized: "settings.tabs.navigation.sidebar", defaultValue: "Sidebar")
            }
        }
    }

    // MARK: - Keys

    private enum Keys {
        static let accentChoice = "appearance.accentChoice"
        /// Set once System Blue has been read as the old default and turned into Nexus Orange here.
        static let nexusOrangeAdopted = "appearance.nexusOrangeAdopted"
        static let backgroundStyle = "appearance.backgroundStyle"
        static let showContentLogos = "appearance.showContentLogos"
        static let continueWatchingImage = "appearance.continueWatchingImage"
        static let continueWatchingSize = "appearance.continueWatchingSize"
        static let uprightArtwork = "appearance.uprightArtwork"
        static let largeCards = "appearance.largeCards"
        static let nowPlayingUsesSeriesPoster = "appearance.nowPlayingUsesSeriesPoster"
        static let spoilerProtectionEnabled = "appearance.spoilerProtection"
        static let spoilerHideEpisodes = "appearance.spoilerHideEpisodes"
        static let spoilerHideMovies = "appearance.spoilerHideMovies"
        static let spoilerHideEpisodeTitles = "appearance.spoilerHideEpisodeTitles"
        static let hiddenTabs = "appearance.hiddenTabs"
        static let hiddenTabsFromNewerBuilds = "appearance.hiddenTabs.newerBuilds"
        static let navigationStyle = "appearance.navigationStyle"
        static let pinnedLibraryTabs = "appearance.pinnedLibraryTabs"
        static let tabOrder = "appearance.tabOrder"
        static let showPosterBadges = "appearance.showPosterBadges"
        static let showDetailBadges = "appearance.showDetailBadges"
        static let showLibraryNames = "appearance.showLibraryNames"
        static let showPosterProgress = "appearance.showPosterProgress"
        static let showPosterRating = "appearance.showPosterRating"
        static let showCommunityRating = "appearance.showCommunityRating"
        static let showCriticRating = "appearance.showCriticRating"
        static let showTagline = "appearance.showTagline"
    }

    /// 1.3: noticeably bigger Apple TV-style card without dropping so many cards per row that rows feel empty.
    static let largeCardScale: CGFloat = 1.3

    // MARK: - Defaults

    /// What a profile has until someone chooses; see the same in `PlaybackPreferences`.
    enum Standard {
        static let continueWatchingSize = ContinueWatchingSize.large
        static let largeCards = true
    }

    func takeStandardValues() {
        continueWatchingSize = Standard.continueWatchingSize
        largeCards = Standard.largeCards
    }

    static func adoptStandard(in store: PreferenceKeyspace, neverEdited: Bool) {
        guard neverEdited else { return }
        if store.string(forKey: Keys.continueWatchingSize) == ContinueWatchingSize.medium.rawValue {
            store.defaults.set(Standard.continueWatchingSize.rawValue, forKey: store.fullKey(Keys.continueWatchingSize))
        }
        if store.object(forKey: Keys.largeCards) as? Bool == false {
            store.defaults.set(Standard.largeCards, forKey: store.fullKey(Keys.largeCards))
        }
    }

    // MARK: - State

    var accentChoice: AccentChoice {
        didSet { store.set(accentChoice.rawValue, forKey: Keys.accentChoice) }
    }

    var backgroundStyle: BackgroundStyle {
        didSet { store.set(backgroundStyle.rawValue, forKey: Keys.backgroundStyle) }
    }

    /// Logo image instead of text title on detail screens; free for everyone, falls back to text when no logo or off. Default on.
    var showContentLogos: Bool {
        didSet { store.set(showContentLogos, forKey: Keys.showContentLogos) }
    }

    var continueWatchingImage: ContinueWatchingImage {
        didSet { store.set(continueWatchingImage.rawValue, forKey: Keys.continueWatchingImage) }
    }

    var continueWatchingSize: ContinueWatchingSize {
        didSet { store.set(continueWatchingSize.rawValue, forKey: Keys.continueWatchingSize) }
    }

    var uprightArtwork: UprightArtwork {
        didSet { store.set(uprightArtwork.rawValue, forKey: Keys.uprightArtwork) }
    }

    var largeCards: Bool {
        didSet { store.set(largeCards, forKey: Keys.largeCards) }
    }

    /// Now-Playing artwork uses series poster (Primary), fills square Control Center slot better. Default off. Movies unaffected (no series).
    var nowPlayingUsesSeriesPoster: Bool {
        didSet { store.set(nowPlayingUsesSeriesPoster, forKey: Keys.nowPlayingUsesSeriesPoster) }
    }

    /// Sodalite#50. Opt-in, so the two switches below have no effect while this is off.
    var spoilerProtectionEnabled: Bool {
        didSet { store.set(spoilerProtectionEnabled, forKey: Keys.spoilerProtectionEnabled) }
    }

    var spoilerHideEpisodes: Bool {
        didSet { store.set(spoilerHideEpisodes, forKey: Keys.spoilerHideEpisodes) }
    }

    var spoilerHideMovies: Bool {
        didSet { store.set(spoilerHideMovies, forKey: Keys.spoilerHideMovies) }
    }

    /// Unlike the two above, this one also acts while protection is off: it rides a per-series
    /// "always hide" rule, which is how a single game show gets its names covered.
    var spoilerHideEpisodeTitles: Bool {
        didSet { store.set(spoilerHideEpisodeTitles, forKey: Keys.spoilerHideEpisodeTitles) }
    }

    /// Device value, see DevicePreferences.
    var showTopShelfRow: Bool {
        get { device.showTopShelfRow }
        set { device.showTopShelfRow = newValue }
    }

    /// Device value, see DevicePreferences.
    var topShelfImage: ContinueWatchingImage {
        get { device.topShelfImage }
        set { device.topShelfImage = newValue }
    }

    /// Sodalite#79. Off by default: the pills themselves are free, but filling them in costs a
    /// MediaStreams round trip per row, so only a viewer who wants them pays for them.
    var showPosterBadges: Bool {
        didSet { store.set(showPosterBadges, forKey: Keys.showPosterBadges) }
    }

    /// Sodalite#145. The same facts as the poster pills, plus the audio codec, on the metadata line
    /// of a detail page. On by default, unlike the poster corners: a detail page already holds the
    /// streams it needs, so the pills cost no request, and a page about one title is where a viewer
    /// goes to find out what the copy is.
    var showDetailBadges: Bool {
        didSet { store.set(showDetailBadges, forKey: Keys.showDetailBadges) }
    }

    /// Sodalite#84. Draws the library's name over its artwork on the My Media row. Off by default:
    /// a library image usually has that name burnt into it already, and ours on top reads as two
    /// captions on one tile. On for viewers whose library images carry no text. The fallback tile
    /// is named either way, there being nothing else there to name it.
    var showLibraryNames: Bool {
        didSet { store.set(showLibraryNames, forKey: Keys.showLibraryNames) }
    }

    /// Sodalite#136. Draws the resume capsule on poster and album cards too, not only on the episode
    /// card. Off by default: a poster is a title rather than the thing being watched, and on a row
    /// where most series are partly watched a capsule under every one of them is noise with nothing
    /// to resume. A container still draws nothing even when this is on, because its percentage
    /// counts children watched and there is no resume point behind it (Sodalite#135).
    var showPosterProgress: Bool {
        didSet { store.set(showPosterProgress, forKey: Keys.showPosterProgress) }
    }

    /// The viewer's own rating (Sodalite#48) as a star pill at the top of the poster corner. Off by
    /// default: most cards carry none, and the corner belongs to the copy's facts first. Costs no
    /// request, the rating rides in the UserData every card query already fetches.
    var showPosterRating: Bool {
        didSet { store.set(showPosterRating, forKey: Keys.showPosterRating) }
    }

    /// Sodalite#127. The star score a community voted on (Jellyfin's CommunityRating, TMDB's vote
    /// average in the catalog). On by default; two switches rather than one because the two scores
    /// come from different places and someone may object to only one of them.
    var showCommunityRating: Bool {
        didSet { store.set(showCommunityRating, forKey: Keys.showCommunityRating) }
    }

    /// Sodalite#127. The Rotten Tomatoes tomatometer, wherever it is drawn.
    var showCriticRating: Bool {
        didSet { store.set(showCriticRating, forKey: Keys.showCriticRating) }
    }

    /// Sodalite#146 round 4. The marketing line a detail page sets against its metadata row. On by
    /// default, and off for a viewer who reads it as a poster slogan on a page about a file they
    /// already own. It joins the switches next to it rather than being argued about: the page
    /// already lets its badges and both scores go.
    var showTagline: Bool {
        didSet { store.set(showTagline, forKey: Keys.showTagline) }
    }

    /// Sodalite#62. Tabs the user switched off; only hideable ones ever land here, so Home and
    /// Settings cannot be stored away even by a synced payload from a future build.
    var hiddenTabs: Set<AppTab> {
        didSet { store.set(hiddenTabs.map(\.rawValue).sorted(), forKey: Keys.hiddenTabs) }
    }

    /// Sodalite#140. Read only by the tvOS shell; switching it rebuilds the TabView, so the
    /// settings screen commits it on the way out rather than under the focused row.
    var navigationStyle: NavigationStyle {
        didSet { store.set(navigationStyle.rawValue, forKey: Keys.navigationStyle) }
    }

    /// Libraries pinned as tabs of their own, in bar order. Read only by the tvOS shell, and
    /// committed by the settings screen on the way out for the same reason as `navigationStyle`.
    var pinnedLibraryTabs: [PinnedLibraryTab] {
        didSet { store.set(try? JSONEncoder().encode(pinnedLibraryTabs), forKey: Keys.pinnedLibraryTabs) }
    }

    /// One assignment, and none for an unchanged list, so a commit rebuilds the bar at most once.
    func setPinnedLibraryTabs(_ tabs: [PinnedLibraryTab]) {
        guard tabs != pinnedLibraryTabs else { return }
        pinnedLibraryTabs = tabs
    }

    /// Sodalite#235. The viewer's tab order as `TabOrder` keys, empty for the default order. Kept
    /// verbatim, keys this build does not know included, so it syncs back unchanged.
    var tabOrder: [String] {
        didSet { store.set(tabOrder.isEmpty ? nil : tabOrder, forKey: Keys.tabOrder) }
    }

    /// Same rule as the pins: one assignment, none for an unchanged order.
    func setTabOrder(_ order: [String]) {
        guard order != tabOrder else { return }
        tabOrder = order
    }

    var cardScale: CGFloat {
        largeCards ? Self.largeCardScale : 1.0
    }

    func isTabHidden(_ tab: AppTab) -> Bool {
        hiddenTabs.contains(tab)
    }

    /// Hidden tabs a synced record named that this build does not have. Kept and written back with
    /// the known ones, or this device's next upload would unhide them on every newer device. Computed
    /// over the keyspace rather than stored, because it is not a setting this build can change.
    var hiddenTabsFromNewerBuilds: [String] {
        get { (store.array(forKey: Keys.hiddenTabsFromNewerBuilds) as? [String]) ?? [] }
        set {
            withMutation(keyPath: \.hiddenBarTabs) {
                store.set(newValue.isEmpty ? nil : newValue.sorted(), forKey: Keys.hiddenTabsFromNewerBuilds)
            }
        }
    }

    /// The bar's own tabs (Library, Movies, Shows, Discover) that are switched off, by `TabOrder`
    /// key. They are not `AppTab`s, so they live among the names that set does not know: the store
    /// and the synced record already carry those unchanged.
    var hiddenBarTabs: Set<String> {
        access(keyPath: \.hiddenBarTabs)
        return Set(hiddenTabsFromNewerBuilds).intersection(TabOrder.barTabKeys)
    }

    func setHiddenBarTabs(_ keys: Set<String>) {
        guard keys != hiddenBarTabs else { return }
        hiddenTabsFromNewerBuilds = hiddenTabsFromNewerBuilds.filter { !TabOrder.barTabKeys.contains($0) }
            + keys.intersection(TabOrder.barTabKeys)
    }

    func isShellTabHidden(_ tab: ShellTab) -> Bool {
        switch tab {
        case .app(let app): isTabHidden(app)
        case .browse, .discover: TabOrder.key(for: tab).map(hiddenBarTabs.contains) ?? false
        case .library: false
        }
    }

    /// The synced form: every hidden tab this build knows, plus the ones only a newer build knows.
    var syncedHiddenTabs: [String] {
        Set(hiddenTabs.map(\.rawValue) + hiddenTabsFromNewerBuilds).sorted()
    }

    /// The inverse of `syncedHiddenTabs`. A name this build knows but cannot hide is dropped.
    func applySyncedHiddenTabs(_ names: [String]) {
        setHiddenTabs(Set(names.compactMap(AppTab.init(rawValue:))))
        hiddenTabsFromNewerBuilds = names.filter { AppTab(rawValue: $0) == nil }
    }

    /// One assignment for a whole set, so the settings screen's deferred commit rebuilds the tab
    /// bar once instead of once per row.
    func setHiddenTabs(_ tabs: Set<AppTab>) {
        let filtered = tabs.filter(\.isHideable)
        guard filtered != hiddenTabs else { return }
        hiddenTabs = filtered
    }

    var storedAccentRawValue: String {
        let fallback = accentChoice.rawValue
        return store.string(forKey: Keys.accentChoice) ?? fallback
    }

    var storedBackgroundRawValue: String {
        let fallback = backgroundStyle.rawValue
        return store.string(forKey: Keys.backgroundStyle) ?? fallback
    }

    // MARK: - Init

    private let store: PreferenceKeyspace
    let device: DevicePreferences

    init(keyspace store: PreferenceKeyspace, device: DevicePreferences) {
        self.store = store
        self.device = device
        Self.adoptNexusOrangeOnce(in: store)
        self.accentChoice = store.string(forKey: Keys.accentChoice).flatMap(AccentPreset.init(rawValue:)) ?? .nexusOrange
        let rawBackground = store.string(forKey: Keys.backgroundStyle)
        self.backgroundStyle = rawBackground.flatMap(BackgroundStyle.init(rawValue:))
            ?? .graphiteGlass
        self.showContentLogos = store.object(forKey: Keys.showContentLogos) as? Bool ?? true
        self.continueWatchingImage = store.string(forKey: Keys.continueWatchingImage)
            .flatMap(ContinueWatchingImage.init(rawValue:)) ?? .still
        self.continueWatchingSize = store.string(forKey: Keys.continueWatchingSize)
            .flatMap(ContinueWatchingSize.init(rawValue:)) ?? Standard.continueWatchingSize
        self.uprightArtwork = store.string(forKey: Keys.uprightArtwork)
            .flatMap(UprightArtwork.init(rawValue:)) ?? .backdrop
        self.largeCards = store.object(forKey: Keys.largeCards) as? Bool ?? Standard.largeCards
        self.nowPlayingUsesSeriesPoster = store.object(forKey: Keys.nowPlayingUsesSeriesPoster) as? Bool ?? false
        self.spoilerProtectionEnabled = store.object(forKey: Keys.spoilerProtectionEnabled) as? Bool ?? false
        self.spoilerHideEpisodes = store.object(forKey: Keys.spoilerHideEpisodes) as? Bool ?? true
        self.spoilerHideMovies = store.object(forKey: Keys.spoilerHideMovies) as? Bool ?? false
        self.spoilerHideEpisodeTitles = store.object(forKey: Keys.spoilerHideEpisodeTitles) as? Bool ?? false
        self.showPosterBadges = store.object(forKey: Keys.showPosterBadges) as? Bool ?? false
        self.showDetailBadges = store.object(forKey: Keys.showDetailBadges) as? Bool ?? true
        self.showLibraryNames = store.object(forKey: Keys.showLibraryNames) as? Bool ?? false
        self.showPosterProgress = store.object(forKey: Keys.showPosterProgress) as? Bool ?? false
        self.showPosterRating = store.object(forKey: Keys.showPosterRating) as? Bool ?? false
        self.showCommunityRating = store.object(forKey: Keys.showCommunityRating) as? Bool ?? true
        self.showCriticRating = store.object(forKey: Keys.showCriticRating) as? Bool ?? true
        self.showTagline = store.object(forKey: Keys.showTagline) as? Bool ?? true
        self.navigationStyle = store.string(forKey: Keys.navigationStyle)
            .flatMap(NavigationStyle.init(rawValue:)) ?? .topBar
        self.pinnedLibraryTabs = (store.object(forKey: Keys.pinnedLibraryTabs) as? Data)
            .flatMap { try? JSONDecoder().decode([PinnedLibraryTab].self, from: $0) } ?? []
        self.tabOrder = store.array(forKey: Keys.tabOrder) as? [String] ?? []
        let storedTabs = store.array(forKey: Keys.hiddenTabs) as? [String] ?? []
        // A tab a newer build hid that this build has since learned: it joins the known ones, or it
        // would show here while still being published as hidden. Written straight to the defaults,
        // past `onWrite`: the synced form is the same before and after, so this is no edit.
        let fromNewer = store.array(forKey: Keys.hiddenTabsFromNewerBuilds) as? [String] ?? []
        self.hiddenTabs = Set((storedTabs + fromNewer).compactMap(AppTab.init(rawValue:)).filter(\.isHideable))
        if fromNewer.contains(where: { AppTab(rawValue: $0) != nil }) {
            let unknown = fromNewer.filter { AppTab(rawValue: $0) == nil }.sorted()
            store.defaults.set(unknown.isEmpty ? nil : unknown, forKey: store.fullKey(Keys.hiddenTabsFromNewerBuilds))
            store.defaults.set(hiddenTabs.map(\.rawValue).sorted(), forKey: store.fullKey(Keys.hiddenTabs))
        }
    }

    /// System Blue was the default before Nexus Orange, so a stored one may never have been a choice.
    /// It is turned once per profile; whoever picks blue again after that keeps it. Written past
    /// `onWrite`: it is not an edit by the viewer.
    private static func adoptNexusOrangeOnce(in store: PreferenceKeyspace) {
        guard store.object(forKey: Keys.nexusOrangeAdopted) == nil else { return }
        store.defaults.set(true, forKey: store.fullKey(Keys.nexusOrangeAdopted))
        guard store.string(forKey: Keys.accentChoice) == AccentPreset.systemBlue.rawValue else { return }
        store.defaults.set(AccentPreset.nexusOrange.rawValue, forKey: store.fullKey(Keys.accentChoice))
    }

    /// `scope` nil is the unprefixed legacy space. Without a `device`, one is built over the same
    /// defaults, which is what a test or the factory-defaults scratch set wants.
    convenience init(store defaults: UserDefaults = .standard, scope: String? = nil, device: DevicePreferences? = nil) {
        self.init(
            keyspace: PreferenceKeyspace(defaults: defaults, scope: scope),
            device: device ?? DevicePreferences(store: defaults)
        )
    }

    var resolvedTheme: ResolvedAppearanceTheme {
        ResolvedAppearanceTheme(accent: accentChoice, background: backgroundStyle)
    }

    var effectiveTint: Color { resolvedTheme.palette.control.color }
}
