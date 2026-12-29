import Foundation
import Testing
@testable import Sodalite

/// System Blue was the default before Nexus Orange, so a stored one is turned once. After that it is
/// a choice like any other.
@Suite("Nexus Orange takes over from System Blue once")
@MainActor
struct NexusAccentMigrationTests {

    private let key = "appearance.accentChoice"

    private func scratch() -> UserDefaults {
        let suite = "NexusAccentMigrationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func aFreshInstallStartsOrange() {
        #expect(AppearancePreferences(store: scratch()).accentChoice == .nexusOrange)
        #expect(AccentCategory.basic.presets.first == .nexusOrange)
    }

    @Test func aStoredSystemBlueTurnsOrange() {
        let defaults = scratch()
        defaults.set("system", forKey: key)
        let preferences = AppearancePreferences(store: defaults)
        #expect(preferences.accentChoice == .nexusOrange)
        #expect(preferences.storedAccentRawValue == "nexus")
    }

    @Test func pickingBlueAgainKeepsIt() {
        let defaults = scratch()
        defaults.set("system", forKey: key)
        AppearancePreferences(store: defaults).accentChoice = .systemBlue
        #expect(AppearancePreferences(store: defaults).accentChoice == .systemBlue)
        #expect(AppearancePreferences(store: defaults).accentChoice == .systemBlue)
    }

    @Test func aFreshInstallThatPicksBlueKeepsIt() {
        let defaults = scratch()
        AppearancePreferences(store: defaults).accentChoice = .systemBlue
        #expect(AppearancePreferences(store: defaults).accentChoice == .systemBlue)
    }

    @Test(arguments: AccentPreset.allCases.filter { $0 != .systemBlue })
    func everyOtherAccentStays(_ accent: AccentPreset) {
        let defaults = scratch()
        defaults.set(accent.rawValue, forKey: key)
        #expect(AppearancePreferences(store: defaults).accentChoice == accent)
    }

    @Test func anAccentOfANewerBuildStaysStored() {
        let defaults = scratch()
        defaults.set("fromTheFuture", forKey: key)
        #expect(AppearancePreferences(store: defaults).storedAccentRawValue == "fromTheFuture")
    }

    @Test func eachProfileIsTurnedOnItsOwn() {
        let defaults = scratch()
        for scope in ["srv:a", "srv:b"] { defaults.set("system", forKey: "\(scope)/\(key)") }
        AppearancePreferences(store: defaults, scope: "srv:a").accentChoice = .systemBlue
        #expect(AppearancePreferences(store: defaults, scope: "srv:a").accentChoice == .systemBlue)
        #expect(AppearancePreferences(store: defaults, scope: "srv:b").accentChoice == .nexusOrange)
    }

    @Test func theChangeIsNotReportedAsAnEdit() {
        let defaults = scratch()
        defaults.set("system", forKey: key)
        let space = PreferenceKeyspace(defaults: defaults, scope: nil)
        var writes = 0
        space.onWrite = { _ in writes += 1 }
        _ = AppearancePreferences(keyspace: space, device: DevicePreferences(store: defaults))
        #expect(writes == 0)
    }

    // MARK: Sync

    @Test func blueFromAnOlderBuildArrivesOrange() throws {
        let target = AppearancePreferences(store: scratch())
        var payload = ProfileAppearancePayload(collecting: target, stamp: .now)
        payload.accentChoice = "system"
        payload.knowsNexusOrange = nil
        let received = try JSONDecoder().decode(ProfileAppearancePayload.self, from: JSONEncoder().encode(payload))
        received.apply(to: target)
        #expect(target.accentChoice == .nexusOrange)
    }

    @Test func blueChosenOnThisBuildArrivesBlue() throws {
        let source = AppearancePreferences(store: scratch())
        source.accentChoice = .systemBlue
        let payload = ProfileAppearancePayload(collecting: source, stamp: .now)
        let received = try JSONDecoder().decode(ProfileAppearancePayload.self, from: JSONEncoder().encode(payload))
        let target = AppearancePreferences(store: scratch())
        received.apply(to: target)
        #expect(target.accentChoice == .systemBlue)
    }
}
