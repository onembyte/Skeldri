import Foundation

/// Shortcut names stay on the Mac, where the owner defines what may run.
struct MacAction: Codable, Equatable, Sendable {
    let id: UUID
    let title: String
    let symbol: String
    let shortcutName: String
}

/// The iPad receives display metadata and an identifier, never a shortcut name.
struct ActionButton: Codable, Equatable, Sendable {
    let id: UUID
    let title: String
    let symbol: String
}
