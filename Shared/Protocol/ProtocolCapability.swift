import Foundation

/// An optional feature a peer announces in its hello, so a newer device can
/// hide what an older one lacks instead of failing when it is used.
///
/// A struct over an open string, not an enum: a capability this build has never
/// heard of must still decode.
struct ProtocolCapability: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    static let draw = ProtocolCapability(rawValue: "draw")
    static let trackpad = ProtocolCapability(rawValue: "trackpad")
    static let read = ProtocolCapability(rawValue: "read")
    static let shortcuts = ProtocolCapability(rawValue: "shortcuts")
    /// Show the output controls only when the Mac supports volume requests.
    static let volume = ProtocolCapability(rawValue: "volume")

    /// Everything this build supports.
    static let supported: Set<ProtocolCapability> = [.draw, .trackpad, .read, .shortcuts, .volume]
}
