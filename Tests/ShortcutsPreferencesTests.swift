import Foundation
import Testing

@MainActor
struct ShortcutsPreferencesTests {
    private func freshDefaults() -> UserDefaults {
        let suite = "skeldri.tests.shortcuts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func startsOffWithNoActions() {
        let preferences = ShortcutsPreferences(defaults: freshDefaults())
        #expect(preferences.enabled == ShortcutsSection.enabledByDefault)
        #expect(preferences.catalog == MacActionCatalog())
    }

    @Test func remembersTheSwitchAndTheActions() throws {
        let defaults = freshDefaults()
        var catalog = MacActionCatalog()
        try catalog.add(title: "Twingate", symbol: "lock.shield", shortcutName: "Twingate On")
        let writer = ShortcutsPreferences(defaults: defaults)
        writer.enabled = true
        writer.catalog = catalog
        let reader = ShortcutsPreferences(defaults: defaults)
        #expect(reader.enabled)
        #expect(reader.catalog == catalog)
    }

    /// A damaged saved list must not stop the Mac app from starting.
    @Test func unreadableSavedListFallsBackToEmpty() {
        let defaults = freshDefaults()
        defaults.set(Data("not json".utf8), forKey: ShortcutsPreferences.catalogKey)
        #expect(ShortcutsPreferences(defaults: defaults).catalog == MacActionCatalog())
    }
}
