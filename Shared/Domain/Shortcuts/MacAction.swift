import Foundation

/// Execution details stay on the Mac, where the owner defines what may run.
struct MacAction: Codable, Equatable, Sendable {
    /// Distinguish execution paths without exposing their local details to the iPad.
    enum Kind: Codable, Equatable, Sendable {
        /// The Mac launches the exact shortcut selected by its owner.
        case shortcut(name: String)
        /// The Mac switches the VPN service selected by its owner.
        case vpn(serviceID: String)
    }

    let id: UUID
    let title: String
    let symbol: String
    /// Execution uses the saved kind after the identifier passes session policy.
    let kind: Kind

    /// Keep one action identity across persistence, offers and execution.
    init(id: UUID, title: String, symbol: String, kind: Kind) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.kind = kind
    }

    /// Existing shortcut callers can read the name without treating VPNs as shortcuts.
    var shortcutName: String? {
        guard case let .shortcut(name) = kind else { return nil }
        return name
    }

    /// Recognize the legacy name only for migration to the current kind format.
    private enum CodingKeys: String, CodingKey {
        case id, title, symbol, kind, shortcutName
    }

    /// Read build 3's saved shortcut list while giving a present kind precedence.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind: Kind
        if container.contains(.kind) {
            kind = try container.decode(Kind.self, forKey: .kind)
        } else {
            kind = .shortcut(name: try container.decode(String.self, forKey: .shortcutName))
        }
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            title: try container.decode(String.self, forKey: .title),
            symbol: try container.decode(String.self, forKey: .symbol),
            kind: kind
        )
    }

    /// Save only the current format so legacy shortcut names are not duplicated.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(kind, forKey: .kind)
    }
}

/// The iPad receives display metadata and an identifier, never a shortcut name.
struct ActionButton: Codable, Equatable, Sendable {
    static let maximumSymbolBytes = 64

    let id: UUID
    let title: String
    let symbol: String

    init(id: UUID, title: String, symbol: String) {
        self.id = id
        self.title = title
        self.symbol = symbol
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, symbol
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(UUID.self, forKey: .id)
        let title = try container.decode(String.self, forKey: .title)
        let symbol = try container.decode(String.self, forKey: .symbol)

        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= MacActionCatalog.maximumTitleLength else {
            throw DecodingError.dataCorruptedError(
                forKey: .title,
                in: container,
                debugDescription: "Action button title is outside supported bounds."
            )
        }
        guard !symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              symbol.utf8.count <= Self.maximumSymbolBytes else {
            throw DecodingError.dataCorruptedError(
                forKey: .symbol,
                in: container,
                debugDescription: "Action button symbol is outside supported bounds."
            )
        }

        self.init(id: id, title: title, symbol: symbol)
    }
}
