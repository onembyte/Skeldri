import Foundation

/// Words and choices for the Mac's Shortcuts editor, kept out of the view so
/// they can be tested and stay in step with the catalog's limits.
enum ShortcutsEditorCopy {
    static func message(for error: MacActionCatalog.ValidationError) -> String {
        switch error {
        case .emptyTitle: "Give the button a name."
        case .emptyShortcutName: "Type the shortcut's name exactly as it appears in Shortcuts."
        case .emptyVPN: "Pick one of this Mac's VPNs."
        case .duplicateVPN: "That VPN already has a key."
        case .titleTooLong: "Keep the button name to \(MacActionCatalog.maximumTitleLength) characters."
        case .shortcutNameTooLong:
            "That shortcut name is longer than \(MacActionCatalog.maximumShortcutNameLength) characters."
        case .full: "You can have up to \(MacActionCatalog.maximumCount) buttons. Remove one first."
        }
    }

    /// SF Symbols offered in the editor, with the words the menu shows; the
    /// first is the catalog's fallback.
    private static let symbols: [(symbol: String, name: String)] = [
        (MacActionCatalog.defaultSymbol, "Lightning"), ("lock.shield", "Lock"), ("network", "Network"),
        ("globe", "Globe"), ("wifi", "Wi-Fi"), ("play.fill", "Play"), ("moon.fill", "Moon"),
        ("lightbulb.fill", "Light bulb"), ("speaker.wave.2.fill", "Speaker"), ("terminal", "Terminal"),
    ]

    static let symbolChoices = symbols.map(\.symbol)

    /// A symbol outside the list, from an older version, is shown as "Custom".
    static func symbolName(_ symbol: String) -> String {
        symbols.first { $0.symbol == symbol }?.name ?? "Custom"
    }
}
