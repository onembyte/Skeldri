import Foundation

/// Keeps the owner's actions ordered and bounded for the iPad's button list.
struct MacActionCatalog: Codable, Equatable, Sendable {
    enum ValidationError: Error, Equatable, Sendable {
        case emptyTitle
        case emptyShortcutName
        case titleTooLong
        case shortcutNameTooLong
        case full
    }

    static let maximumCount = 24
    static let maximumTitleLength = 40
    static let maximumShortcutNameLength = 200
    static let defaultSymbol = "bolt.fill"

    private(set) var actions: [MacAction] = []

    init() {}

    @discardableResult
    mutating func add(title: String, symbol: String, shortcutName: String) throws -> MacAction {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let shortcutName = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !title.isEmpty else { throw ValidationError.emptyTitle }
        guard !shortcutName.isEmpty else { throw ValidationError.emptyShortcutName }
        guard title.count <= Self.maximumTitleLength else { throw ValidationError.titleTooLong }
        guard shortcutName.count <= Self.maximumShortcutNameLength else {
            throw ValidationError.shortcutNameTooLong
        }
        guard actions.count < Self.maximumCount else { throw ValidationError.full }

        let action = MacAction(
            id: UUID(),
            title: title,
            symbol: symbol.isEmpty ? Self.defaultSymbol : symbol,
            shortcutName: shortcutName
        )
        actions.append(action)
        return action
    }

    mutating func remove(id: UUID) {
        actions.removeAll { $0.id == id }
    }

    /// Clamp to a final position so stale drag destinations cannot exceed the list.
    mutating func move(id: UUID, to index: Int) {
        guard let sourceIndex = actions.firstIndex(where: { $0.id == id }) else { return }
        let action = actions.remove(at: sourceIndex)
        actions.insert(action, at: min(max(index, 0), actions.count))
    }

    func action(id: UUID) -> MacAction? {
        actions.first { $0.id == id }
    }

    var buttons: [ActionButton] {
        actions.map { ActionButton(id: $0.id, title: $0.title, symbol: $0.symbol) }
    }
}
