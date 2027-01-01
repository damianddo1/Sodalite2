import Foundation
import Testing
@testable import Sodalite

@Suite("Per-profile settings registry", .serialized)
@MainActor
struct ProfileSettingsRegistryTests {
    private func scratch(_ name: String) -> UserDefaults {
        let suite = "profileRegistry.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// Fresh server ids per test: home values live in UserDefaults.standard.
    private func profiles() -> (ProfileKey, ProfileKey, ProfileKey) {
        let server = "reg-\(UUID().uuidString)"
        return (ProfileKey(serverID: server, userID: "alice"),
                ProfileKey(serverID: server, userID: "bob"),
                ProfileKey(serverID: server, userID: "carol"))
    }

    @Test func migrationSeedsEveryProfileFromTheDeviceValues() {
        let defaults = scratch("migration")
        let (alice, bob, _) = profiles()
        PlaybackPreferences(store: defaults).subtitleFontSize = .xlarge
        AppearancePreferences(store: defaults).largeCards = true

        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice, bob])

        #expect(registry.settings(for: alice).playback.subtitleFontSize == .xlarge)
        #expect(registry.settings(for: bob).appearance.largeCards)
        #expect(ProfileRecordKind.allCases.allSatisfy { registry.isProvisional(alice, $0) })
        #expect(defaults.string(forKey: "\(alice.storageScope)/playback.subtitleFontSize") == "xlarge")
    }

    @Test func migrationRunsOnceAndLaterProfilesCopyTheLastActiveOne() {
        let defaults = scratch("once")
        let (alice, _, carol) = profiles()
        let first = ProfileSettingsRegistry(defaults: defaults)
        first.migrateIfNeeded(profiles: [alice])
        first.activeKey = { alice }
        first.current.playback.subtitleColor = .yellow

        PlaybackPreferences(store: defaults).subtitleColor = .gray
        let relaunch = ProfileSettingsRegistry(defaults: defaults)
        relaunch.migrateIfNeeded(profiles: [alice, carol])

        #expect(!relaunch.hasValues(carol))
        #expect(relaunch.settings(for: carol).playback.subtitleColor == .yellow)
        #expect(relaunch.settings(for: alice).playback.subtitleColor == .yellow)
    }

    /// The copy has to survive the path the app actually takes. Every screen reads `current`, which
    /// writes `lastActiveKey` on its way to resolving, and the seeding rule reads that same value to
    /// find the profile to copy from. Asking through `settings(for:)` never exercises that order.
    @Test func aNewProfileReachedThroughCurrentCopiesTheLastActiveOne() {
        let defaults = scratch("currentSeeds")
        let (alice, bob, _) = profiles()
        PlaybackPreferences(store: defaults).subtitleColor = .gray
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        registry.activeKey = { alice }
        registry.current.playback.subtitleColor = .yellow

        registry.activeKey = { bob }
        #expect(registry.current.playback.subtitleColor == .yellow)
        #expect(registry.lastActiveKey == bob)
    }

    @Test func withoutALastActiveProfileANewOneCopiesTheDeviceValues() {
        let defaults = scratch("noLastActive")
        let (alice, _, _) = profiles()
        PlaybackPreferences(store: defaults).autoSkipIntro = true
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [])

        #expect(registry.settings(for: alice).playback.autoSkipIntro)
    }

    @Test func profilesAreIsolatedAndTheDeviceValuesAreShared() {
        let defaults = scratch("isolation")
        let (alice, bob, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice, bob])

        registry.settings(for: alice).appearance.accentChoice = .gold
        registry.settings(for: alice).playback.networkBufferDepth = .maximum

        #expect(registry.settings(for: bob).appearance.accentChoice != .gold)
        #expect(registry.legacy.appearance.accentChoice != .gold)
        #expect(registry.settings(for: bob).playback.networkBufferDepth == .maximum)
    }

    @Test func anEditEndsProvisionalForItsKindOnlyAndIsReported() {
        let defaults = scratch("edit")
        let (alice, _, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        var edits: [String] = []
        registry.onLocalEdit = { key, kind in edits.append("\(key.userID).\(kind.rawValue)") }

        registry.settings(for: alice).appearance.largeCards.toggle()

        #expect(!registry.isProvisional(alice, .appearance))
        #expect(registry.isProvisional(alice, .playback))
        #expect(edits == ["alice.appearance"])
    }

    @Test func seedingAndCloudAppliesAreNotEdits() {
        let defaults = scratch("notEdits")
        let (alice, bob, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        var edits = 0
        registry.onLocalEdit = { _, _ in edits += 1 }
        registry.migrateIfNeeded(profiles: [alice])
        _ = registry.settings(for: bob)

        var applying = true
        registry.isApplyingCloudChanges = { applying }
        registry.settings(for: alice).playback.autoSkipOutro.toggle()
        applying = false

        #expect(edits == 0)
        #expect(registry.isProvisional(alice, .playback))
        registry.noteCloudApplied(alice, .playback)
        #expect(!registry.isProvisional(alice, .playback))
    }

    @Test func deviceEditsReportTheirLegacyRecordAndAreNoProfileEdit() {
        let defaults = scratch("deviceEdit")
        let (alice, _, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        var deviceEdits: [CloudSyncStoreKey] = []
        var profileEdits = 0
        registry.onDeviceEdit = { deviceEdits.append($0) }
        registry.onLocalEdit = { _, _ in profileEdits += 1 }

        registry.settings(for: alice).playback.preferLosslessAudioBridge.toggle()
        registry.settings(for: alice).appearance.showTopShelfRow.toggle()

        #expect(deviceEdits == [.playback, .appearance])
        #expect(profileEdits == 0)
        #expect(registry.isProvisional(alice, .playback))
    }

    @Test func theLastActiveProfileSurvivesARelaunchAndFillsInBeforeLogin() {
        let defaults = scratch("lastActive")
        let (alice, _, _) = profiles()
        let first = ProfileSettingsRegistry(defaults: defaults)
        first.migrateIfNeeded(profiles: [alice])
        first.activeKey = { alice }
        first.current.appearance.accentChoice = .gold

        let relaunch = ProfileSettingsRegistry(defaults: defaults)

        #expect(relaunch.lastActiveKey == alice)
        #expect(relaunch.current.appearance.accentChoice == .gold)
    }

    @Test func aHomeChangeOnTheActiveProfileIsAnEdit() {
        let defaults = scratch("homeEdit")
        let (alice, _, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        registry.activeKey = { alice }
        var edits: [ProfileRecordKind] = []
        registry.onLocalEdit = { key, kind in if key == alice { edits.append(kind) } }

        NotificationCenter.default.post(name: .homeConfigDidChange, object: nil)

        #expect(edits == [.home])
        #expect(!registry.isProvisional(alice, .home))
    }

    @Test func resetDropsEveryCachedProfile() {
        let suite = "profileRegistry.reset"
        let defaults = scratch("reset")
        let (alice, _, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        registry.settings(for: alice).playback.autoSkipIntro = true

        defaults.removePersistentDomain(forName: suite)
        registry.resetAll()

        #expect(!registry.hasValues(alice))
        #expect(registry.lastActiveKey == nil)
        #expect(defaults.dictionaryRepresentation().keys.allSatisfy { !$0.hasPrefix(alice.storageScope) })
    }

    @Test func onlyMigrationSeedsWaitToBeClaimed() {
        let defaults = scratch("migrationSeeds")
        let (alice, _, carol) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        registry.lastActiveKey = alice
        _ = registry.settings(for: carol)

        let seeds = registry.unclaimedMigrationSeeds()
        #expect(seeds.count == ProfileRecordKind.allCases.count)
        #expect(seeds.allSatisfy { $0.key == alice })
    }

    @Test func anEditAClaimOrACloudRecordEndsAMigrationSeed() {
        let defaults = scratch("seedEnds")
        let (alice, _, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])

        registry.settings(for: alice).playback.autoSkipIntro.toggle()
        registry.claim(alice, .appearance)
        registry.noteCloudApplied(alice, .home)

        #expect(registry.unclaimedMigrationSeeds().isEmpty)
        #expect(ProfileRecordKind.allCases.allSatisfy { !registry.isProvisional(alice, $0) })
    }

    /// Installs that migrated before seeds were told apart still hold their copies, and those have
    /// to go up too, or the device that nobody touched since keeps publishing nothing.
    @Test func anEarlierMigrationIsMarkedOnce() {
        let defaults = scratch("earlierMigration")
        let (alice, _, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        for kind in ProfileRecordKind.allCases {
            defaults.removeObject(forKey: "\(alice.storageScope)/profileSettings.migrationSeed.\(kind.rawValue)")
        }
        defaults.removeObject(forKey: "profileSettings.migrationSeedsMarked")
        registry.settings(for: alice).playback.autoSkipIntro.toggle()

        registry.markEarlierMigrationSeedsIfNeeded()
        #expect(Set(registry.unclaimedMigrationSeeds().map(\.kind)) == [.appearance, .home])

        registry.claim(alice, .appearance)
        registry.markEarlierMigrationSeedsIfNeeded()
        #expect(registry.unclaimedMigrationSeeds().map(\.kind) == [.home])
    }

    @Test func aFreshInstallHasNoEarlierMigrationToMark() {
        let defaults = scratch("freshInstall")
        let (alice, _, _) = profiles()
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [])
        registry.markEarlierMigrationSeedsIfNeeded()
        _ = registry.settings(for: alice)

        #expect(registry.unclaimedMigrationSeeds().isEmpty)
    }

    @Test func aRemovedServersProfilesLeaveTheRegistry() {
        let defaults = scratch("forgetServer")
        let (alice, _, _) = profiles()
        let other = ProfileKey(serverID: "other-\(UUID().uuidString)", userID: "dave")
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice, other])

        registry.forgetProfiles(onServer: alice.serverID)

        #expect(registry.knownProfiles == [other])
        #expect(!registry.hasValues(alice))
    }
}

/// What a profile has until someone chooses, and that nobody's own choice is taken for that.
@Suite("Standard values", .serialized)
@MainActor
struct StandardValuesTests {
    private func scratch(_ name: String) -> UserDefaults {
        let suite = "standardValues.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private func key(_ user: String) -> ProfileKey { ProfileKey(serverID: "std-\(UUID().uuidString)", userID: user) }

    private func expectStandard(_ p: PlaybackPreferences, _ a: AppearancePreferences) {
        #expect(p.preferredAudioLanguage == "eng")
        #expect(p.preferredSubtitleLanguage == "eng")
        #expect(p.originalAudioForForeignTitles)
        #expect(p.skipForwardSeconds == 10)
        #expect(p.skipBackwardSeconds == 10)
        #expect(p.nextEpisodeCountdownLength == 10)
        #expect(p.nextEpisodeCountdownAnchor == .outro)
        #expect(p.subtitleFont == .highLegibility)
        #expect(p.subtitleBackground == .shadow)
        #expect(p.subtitleVerticalPosition.fractionFromBottom == 0.06)
        #expect(p.subtitleFontSize == .large, "the tests run on Apple TV")
        #expect(!p.askForRatingAfterMovie)
        #expect(a.continueWatchingSize == .large)
        #expect(a.largeCards)
    }

    /// A profile as the versions before filled it: every value written down, chosen or not.
    private func old(_ key: ProfileKey, in defaults: UserDefaults, edited: Bool) {
        let scope = key.storageScope
        let values: [String: Any] = [
            "playback.nextEpisodeCountdownSeconds": 15, "playback.askForRatingAfterMovie": true,
            "playback.originalAudioForForeignTitles": false, "playback.skipForwardSeconds": 10,
            "playback.skipBackwardSeconds": 10, "playback.subtitleFont": "system",
            "playback.subtitleBackgroundV2": "box", "playback.subtitleVerticalPosition": "default",
            "playback.subtitleFontSize": "medium", "appearance.continueWatchingSize": "medium",
            "appearance.largeCards": false,
        ]
        for (name, value) in values { defaults.set(value, forKey: "\(scope)/\(name)") }
        for kind in ProfileRecordKind.allCases {
            defaults.set(!edited, forKey: "\(scope)/profileSettings.provisional.\(kind.rawValue)")
        }
        defaults.set((defaults.stringArray(forKey: "profileSettings.knownProfiles") ?? []) + [scope],
                     forKey: "profileSettings.knownProfiles")
        defaults.set(true, forKey: "profileSettings.migrated")
    }

    private func launched(_ defaults: UserDefaults) -> ProfileSettingsRegistry {
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.adoptStandardValuesIfNeeded()
        return registry
    }

    @Test func aFirstLaunchHasThem() {
        let defaults = scratch("first")
        expectStandard(PlaybackPreferences(store: defaults), AppearancePreferences(store: defaults))
    }

    @Test func aProfileNobodyEditedGetsThem() {
        let defaults = scratch("unedited"), alice = key("alice")
        old(alice, in: defaults, edited: false)
        let settings = launched(defaults).settings(for: alice)
        expectStandard(settings.playback, settings.appearance)
    }

    @Test func anUneditedProfileKeepsWhatWasNotTheOldDefault() {
        let defaults = scratch("copied"), alice = key("alice")
        old(alice, in: defaults, edited: false)
        defaults.set("yellow", forKey: "\(alice.storageScope)/playback.subtitleColor")
        defaults.set("outline", forKey: "\(alice.storageScope)/playback.subtitleBackgroundV2")
        defaults.set("small", forKey: "\(alice.storageScope)/appearance.continueWatchingSize")
        let settings = launched(defaults).settings(for: alice)
        #expect(settings.playback.subtitleColor == .yellow)
        #expect(settings.playback.subtitleBackground == .outline)
        #expect(settings.appearance.continueWatchingSize == .small)
    }

    /// A stored value may be a choice that equals the old default, so nothing here may move.
    @Test func anEditedProfileKeepsEverything() {
        let defaults = scratch("edited"), alice = key("alice")
        old(alice, in: defaults, edited: true)
        for _ in 1...2 {
            let settings = launched(defaults).settings(for: alice)
            #expect(settings.playback.preferredAudioLanguage == nil)
            #expect(settings.playback.preferredSubtitleLanguage == nil)
            #expect(!settings.playback.originalAudioForForeignTitles)
            #expect(settings.playback.nextEpisodeCountdownSeconds == 15)
            #expect(settings.playback.askForRatingAfterMovie)
            #expect(settings.playback.subtitleFont == .system)
            #expect(settings.playback.subtitleBackground == .box)
            #expect(settings.playback.subtitleVerticalPosition == .default)
            #expect(settings.playback.subtitleFontSize == .medium)
            #expect(settings.appearance.continueWatchingSize == .medium)
            #expect(!settings.appearance.largeCards)
        }
    }

    /// Device values are written by a choice only, so one that equals the old default stays.
    @Test func aChoiceMadeBeforeProfilesHadTheirOwnStays() {
        let defaults = scratch("deviceChoice"), alice = key("alice")
        PlaybackPreferences(store: defaults).subtitleBackground = .box
        let registry = ProfileSettingsRegistry(defaults: defaults)
        registry.migrateIfNeeded(profiles: [alice])
        registry.adoptStandardValuesIfNeeded()
        #expect(registry.settings(for: alice).playback.subtitleBackground == .box)
        #expect(registry.settings(for: alice).playback.subtitleFont == .highLegibility)
    }

    @Test func itHappensOnce() {
        let defaults = scratch("once"), alice = key("alice")
        old(alice, in: defaults, edited: false)
        _ = launched(defaults).settings(for: alice)
        launched(defaults).settings(for: alice).playback.subtitleBackground = .box
        #expect(launched(defaults).settings(for: alice).playback.subtitleBackground == .box)
    }

    @Test func choosingNoLanguageSurvivesARestart() {
        let defaults = scratch("noLanguage"), alice = key("alice")
        let first = launched(defaults).settings(for: alice).playback
        #expect(first.preferredSubtitleLanguage == "eng")
        first.preferredSubtitleLanguage = nil
        first.preferredAudioLanguage = nil

        let second = launched(defaults).settings(for: alice).playback
        #expect(second.preferredSubtitleLanguage == nil)
        #expect(second.preferredAudioLanguage == nil)
        second.preferredSubtitleLanguage = "fre"

        let third = launched(defaults).settings(for: alice).playback
        #expect(third.preferredSubtitleLanguage == "fre")
        #expect(third.preferredAudioLanguage == nil)
    }

    /// The profile last used may have made its own choices; a new one starts from the standard.
    @Test func aNewProfileGetsThemBesideAnEditedOne() {
        let defaults = scratch("new"), alice = key("alice")
        let bob = ProfileKey(serverID: alice.serverID, userID: "bob")
        old(alice, in: defaults, edited: true)
        let registry = launched(defaults)
        registry.activeKey = { alice }
        registry.current.playback.preferredSubtitleLanguage = nil
        registry.current.appearance.accentChoice = .gold
        let settings = registry.settings(for: bob)
        expectStandard(settings.playback, settings.appearance)
        #expect(settings.appearance.accentChoice == .gold, "the look is still copied")
    }

    @Test func aResetGivesThemAndStaysOutOfLaterChoices() {
        let defaults = scratch("reset"), alice = key("alice")
        old(alice, in: defaults, edited: true)
        let registry = launched(defaults)
        defaults.removePersistentDomain(forName: "standardValues.reset")
        registry.resetAll()
        expectStandard(registry.legacy.playback, registry.legacy.appearance)
        let settings = registry.settings(for: alice)
        expectStandard(settings.playback, settings.appearance)
        settings.playback.subtitleFontSize = .medium
        #expect(launched(defaults).settings(for: alice).playback.subtitleFontSize == .medium)
    }

    /// A record from another device that left the language open says so here too.
    @Test func anOpenLanguageTravels() {
        let source = PlaybackPreferences(store: scratch("travelsFrom"))
        source.preferredSubtitleLanguage = nil
        let target = scratch("travelsTo")
        ProfilePlaybackPayload(collecting: source, stamp: .now).apply(to: PlaybackPreferences(store: target))
        #expect(PlaybackPreferences(store: target).preferredSubtitleLanguage == nil)
        #expect(PlaybackPreferences(store: target).preferredAudioLanguage == "eng")
    }
}
