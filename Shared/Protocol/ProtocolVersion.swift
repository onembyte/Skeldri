import Foundation

/// Single source of truth for wire compatibility.
///
/// Since protocol 8 the two apps negotiate instead of requiring an exact match:
/// each side announces `current` and `minimumCompatible`, and both speak the
/// older of the two versions as long as each is at least the other's minimum.
/// Raise `current` for additive changes; raise `minimumCompatible` only for a
/// change that older peers cannot survive.
enum ProtocolVersion {
    static let current = 10
    static let minimumCompatible = 8
}
