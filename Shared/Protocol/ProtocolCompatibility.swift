import Foundation

/// Whether two Skeldri builds can work together, decided identically on both
/// ends from the versions each one announces.
enum ProtocolCompatibility: Equatable, Sendable {
    /// Both sides speak `negotiated`, the older of their two versions.
    case compatible(negotiated: Int)
    /// The peer is older than this build still supports; the peer must update.
    case peerTooOld
    /// The peer requires a newer version than this build; this device must update.
    case localTooOld

    static func evaluate(localVersion: Int, localMinimum: Int,
                         peerVersion: Int, peerMinimum: Int?) -> ProtocolCompatibility {
        // Builds before protocol 8 announced no minimum and accepted only their
        // own version.
        let peerMinimum = peerMinimum ?? peerVersion
        if peerVersion < localMinimum { return .peerTooOld }
        if localVersion < peerMinimum { return .localTooOld }
        return .compatible(negotiated: min(localVersion, peerVersion))
    }
}

/// Which device the person has to update after a version mismatch.
enum VersionMismatchAdvice: Equatable, Sendable {
    case updateThisDevice
    case updateOtherDevice

    init?(_ compatibility: ProtocolCompatibility) {
        switch compatibility {
        case .compatible: return nil
        case .peerTooOld: self = .updateOtherDevice
        case .localTooOld: self = .updateThisDevice
        }
    }
}
