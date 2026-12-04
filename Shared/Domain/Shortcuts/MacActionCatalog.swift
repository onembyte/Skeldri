import Foundation

/// Keeps the owner's actions ordered and bounded for the iPad's button list.
struct MacActionCatalog: Codable, Equatable, Sendable {
    enum ValidationError: Error, Equatable, Sendable {
        case emptyTitle
        case emptyShortcutName
        /// A VPN key must refer to a service chosen on this Mac.
        case emptyVPN
        /// One key per service keeps its toggle state unambiguous.
        case duplicateVPN
        case titleTooLong
        case shortcutNameTooLong
        case full
    }

    static let maximumCount = 24
    static let maximumTitleLength = 40
    static let maximumShortcutNameLength = 200
    static let defaultSymbol = "bolt.fill"
    /// VPN keys remain recognizable when the owner leaves their symbol blank.
    static let defaultVPNSymbol = "lock.shield"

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
            kind: .shortcut(name: shortcutName)
        )
        actions.append(action)
        return action
    }

    /// Add only a named, unique local VPN service within the shared key limit.
    @discardableResult
    mutating func addVPN(title: String, symbol: String, serviceID: String) throws -> MacAction {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbol = symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        let serviceID = serviceID.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !title.isEmpty else { throw ValidationError.emptyTitle }
        guard !serviceID.isEmpty else { throw ValidationError.emptyVPN }
        guard title.count <= Self.maximumTitleLength else { throw ValidationError.titleTooLong }
        guard !vpnKeys.contains(where: { $0.serviceID == serviceID }) else {
            throw ValidationError.duplicateVPN
        }
        guard actions.count < Self.maximumCount else { throw ValidationError.full }

        let action = MacAction(
            id: UUID(),
            title: title,
            symbol: symbol.isEmpty ? Self.defaultVPNSymbol : symbol,
            kind: .vpn(serviceID: serviceID)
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

    /// Preserve list order when the Mac queries and publishes its VPN key states.
    var vpnKeys: [VPNKey] {
        actions.compactMap { action in
            guard case let .vpn(serviceID) = action.kind else { return nil }
            return VPNKey(actionID: action.id, serviceID: serviceID)
        }
    }
}
