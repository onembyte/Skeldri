import Foundation

/// Remembers the Mac owner's Shortcuts switch and action list in the app's own
/// defaults. (UserDefaults is declared in the privacy manifest under CA92.1.)
@MainActor
final class ShortcutsPreferences {
    static let enabledKey = "shortcuts.enabled"
    static let catalogKey = "shortcuts.catalog"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Off unless the owner turned it on.
    var enabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? ShortcutsSection.enabledByDefault }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    /// A list that no longer decodes, from damage or an older format, reads as
    /// empty rather than keeping the app from starting.
    var catalog: MacActionCatalog {
        get {
            guard let data = defaults.data(forKey: Self.catalogKey),
                  let catalog = try? JSONDecoder().decode(MacActionCatalog.self, from: data) else {
                return MacActionCatalog()
            }
            return catalog
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.catalogKey) }
    }
}
