import Testing
@testable import Sodalite

/// What's New opens only for notes that belong to the running version.
@MainActor
struct WhatsNewRuleTests {

    private func shows(last: String, current: String, hasNotes: Bool, existing: Bool = true) -> Bool {
        ChangelogPreferences.shouldShow(
            lastSeen: last, current: current, hasNotes: hasNotes, isExistingUser: existing)
    }

    @Test("a version without notes shows nothing, whichever version ran before")
    func withoutNotes() {
        #expect(!shows(last: "1.1.1", current: "1.0.0", hasNotes: false))
        #expect(!shows(last: "", current: "1.0.0", hasNotes: false))
    }

    @Test("a version with notes shows them once")
    func withNotes() {
        #expect(shows(last: "1.0.0", current: "1.1.0", hasNotes: true))
        #expect(!shows(last: "1.1.0", current: "1.1.0", hasNotes: true))
    }

    @Test("a fresh install is not greeted with release notes")
    func freshInstall() {
        #expect(!shows(last: "", current: "1.1.0", hasNotes: true, existing: false))
        #expect(shows(last: "", current: "1.1.0", hasNotes: true, existing: true))
    }

    /// Nexus counts from 1.0.0 again, so it will reach numbers Sodalite already used.
    @Test("Sodalite's notes never count as Nexus's")
    func sodaliteNotes() {
        #expect(Changelog.notes(for: "1.0.0") == nil)
        #expect(Changelog.notes(for: "1.1.1") == nil)
        #expect(Changelog.entries.first { $0.version == "1.1.1" }?.title == "Sodalite 1.1.1")
    }
}
