import Foundation

/// Why a connection the person did not close ended, in the words the iPad
/// shows them.
enum ConnectionEndExplanation: Equatable, Sendable {
    /// The Mac already said why, for example a version mismatch or a declined
    /// request, and the iPad shows that reason; nothing is added.
    case alreadyExplained
    /// The Mac hung up before answering the iPad's hello. Skeldri does that
    /// only to a version it cannot work with; earlier Mac builds also dropped
    /// the message that said so.
    case macTurnedAway
    /// The Mac ended a session it had answered: Skeldri quit or was stopped.
    case macEnded
    /// The network failed underneath both apps.
    case networkLost

    var message: String? {
        switch self {
        case .alreadyExplained:
            nil
        case .macTurnedAway:
            "This Mac turned the connection away, most likely because it has a different version of Skeldri. Update Skeldri on both devices, then try again."
        case .macEnded:
            "Skeldri on the Mac ended the connection. Make sure Skeldri is still open on the Mac, then reconnect."
        case .networkLost:
            "Connection lost. Make sure both devices are on the same local network, then reconnect. Turning a VPN on or off on either device can also interrupt the connection."
        }
    }
}

/// Follows what the Mac said on one connection, so that when the connection
/// ends the iPad can tell a refusal from a Mac that quit or a network that
/// failed. One tracker per connection attempt; `reset()` starts the next.
struct ConnectionEndTracker: Sendable {
    private var macAnswered = false
    private var macExplained = false

    mutating func reset() { self = ConnectionEndTracker() }

    mutating func received(_ packet: ControlPacket) {
        macAnswered = true
        switch packet {
        case .incompatibleVersion:
            macExplained = true
        case let .authorizationResult(approved) where !approved:
            macExplained = true
        default:
            break
        }
    }

    /// A message from a newer Mac that this iPad cannot read still shows the
    /// Mac answered.
    mutating func receivedUnknownMessage() { macAnswered = true }

    func explanation(for stop: PeerStop) -> ConnectionEndExplanation {
        if macExplained { return .alreadyExplained }
        switch stop {
        case .closedByPeer: return macAnswered ? .macEnded : .macTurnedAway
        case .failed, .cancelledLocally: return .networkLost
        }
    }
}
