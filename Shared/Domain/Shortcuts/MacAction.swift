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
