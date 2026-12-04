import Foundation

/// Keeps VPN state and key behavior independent of SystemConfiguration adapters.
enum VPNStatus: Equatable, Sendable {
    /// A removed or invalid service cannot accept a command.
    case unavailable
    /// An idle service can be connected by its key.
    case disconnected
    /// A pending connection can still be cancelled by its key.
    case connecting
    /// A running service lights its key and can be disconnected.
    case connected
    /// A pending disconnection must finish before another command.
    case disconnecting

    /// Translate SCNetworkConnectionStatus raw values without importing its framework.
    init(systemConfigurationStatus: Int32) {
        switch systemConfigurationStatus {
        case 0: self = .disconnected
        case 1: self = .connecting
        case 2: self = .connected
        case 3: self = .disconnecting
        default: self = .unavailable
        }
    }

    /// The iPad lights keys using a shared switch vocabulary rather than service details.
    var phase: ToggleState.Phase {
        switch self {
        case .unavailable, .disconnected: .off
        case .connecting: .turningOn
        case .connected: .on
        case .disconnecting: .turningOff
        }
    }

    /// One key toggles the VPN, including cancelling a connection still in progress.
    var command: VPNCommand? {
        switch self {
        case .disconnected: .connect
        case .connected, .connecting: .disconnect
        case .disconnecting, .unavailable: nil
        }
    }
}

/// Gives VPN adapters deterministic completion rules for their asynchronous status changes.
enum VPNCommand: Equatable, Sendable {
    /// Connecting succeeds only after the service reports a live connection.
    case connect
    /// Disconnecting succeeds only after the service reports it has stopped.
    case disconnect

    /// Explain a tunnel that accepted a start but then stopped itself, as in spike N2.
    static let stoppedMessage = "The VPN stopped right after starting. Open its app on the Mac and sign in."
    /// A saved key can outlive the service the Mac's owner selected.
    static let unavailableMessage = "This VPN is no longer set up on the Mac."
    /// Avoid issuing another command while the service is finishing a disconnection.
    static let busyMessage = "The VPN is still disconnecting. Try again in a moment."

    /// What a status the VPN reached means for this command; nil while it is still on its way.
    func outcome(reaching status: VPNStatus) -> ActionOutcome? {
        switch (self, status) {
        case (_, .unavailable): .failure(Self.unavailableMessage)
        case (.connect, .connected), (.disconnect, .disconnected): .succeeded
        case (.connect, .disconnected): .failure(Self.stoppedMessage)
        default: nil
        }
    }
}

/// A VPN key in the owner's list and the Mac service it switches.
struct VPNKey: Equatable, Sendable {
    /// The session authorizes a key by its offered identifier.
    let actionID: UUID
    /// The service identifier stays on the Mac instead of crossing the wire.
    let serviceID: String

    /// Pair the offered key with the local service its adapter should query.
    init(actionID: UUID, serviceID: String) {
        self.actionID = actionID
        self.serviceID = serviceID
    }
}

/// Whether a key's switch on the Mac is on; the iPad lights VPN keys with it.
struct ToggleState: Codable, Equatable, Sendable {
    /// Transition phases let the iPad show progress without knowing the VPN service.
    enum Phase: String, Codable, Sendable {
        /// An inactive key remains unlit.
        case off
        /// A connecting key shows that its switch is still changing.
        case turningOn
        /// An active key stays lit between requests.
        case on
        /// A disconnecting key shows that its switch is still changing.
        case turningOff
    }

    /// Match state to an offered key without revealing the Mac's service identifier.
    let actionID: UUID
    /// The Mac's current phase controls the key's appearance.
    let phase: Phase

    /// Associate a Mac switch reading with its iPad key.
    init(actionID: UUID, phase: Phase) {
        self.actionID = actionID
        self.phase = phase
    }

    /// Preserve the two-field wire state while tolerating future phase strings.
    private enum CodingKeys: String, CodingKey {
        case actionID, phase
    }

    /// Unknown future phases read as off so an older iPad keeps its connection.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            actionID: try container.decode(UUID.self, forKey: .actionID),
            phase: Phase(rawValue: try container.decode(String.self, forKey: .phase)) ?? .off
        )
    }
}
