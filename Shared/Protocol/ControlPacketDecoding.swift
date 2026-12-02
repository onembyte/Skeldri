import Foundation

/// Classifies a received control payload.
///
/// Telling "a message type this build has never heard of" apart from "broken
/// data" lets a newer peer add messages without older builds dropping the
/// connection, while anything that is not a well-formed message still ends it.
enum ControlPacketDecoding: Equatable, Sendable {
    case packet(ControlPacket)
    /// A well-formed message from a newer peer. Ignore it.
    case unknown(kind: String)
    /// Not a message, or a known message with a payload this build cannot read.
    case malformed

    /// The longest message name accepted as unknown, which bounds what a peer
    /// can put into the log.
    static let maximumKindLength = 64

    static func decode(_ data: Data) -> ControlPacketDecoding {
        do {
            return .packet(try JSONDecoder().decode(ControlPacket.self, from: data))
        } catch let error as DecodingError {
            // Every message is an object with exactly one key, the message name,
            // whose value is an object of fields.
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object.count == 1, let (kind, payload) = object.first, payload is [String: Any],
                  !kind.isEmpty, kind.count <= maximumKindLength else { return .malformed }
            // The synthesized decoder fails at the top level only when the name
            // matches no known message; a known message with bad fields fails
            // inside it, with that message in the path.
            return error.context.codingPath.isEmpty ? .unknown(kind: kind) : .malformed
        } catch {
            return .malformed
        }
    }
}

private extension DecodingError {
    var context: Context {
        switch self {
        case let .typeMismatch(_, context), let .valueNotFound(_, context),
             let .keyNotFound(_, context), let .dataCorrupted(context):
            return context
        @unknown default:
            return Context(codingPath: [CodingKeyPlaceholder()], debugDescription: "")
        }
    }
}

/// Makes an unrecognized `DecodingError` count as malformed, never as unknown.
private struct CodingKeyPlaceholder: CodingKey {
    var stringValue: String { "" }
    var intValue: Int? { nil }
    init() {}
    init?(stringValue: String) { nil }
    init?(intValue: Int) { nil }
}
