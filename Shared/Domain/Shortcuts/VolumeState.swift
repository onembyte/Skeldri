import Foundation

/// Describes the current Mac output so the iPad can disable controls it cannot set.
struct VolumeState: Codable, Equatable, Sendable {
    /// Outputs with a hardware-only knob cannot accept slider changes.
    let adjustable: Bool
    /// A normalized level keeps the slider independent of the output's native range.
    let level: Float
    /// The Mac remains authoritative when mute changes outside Skeldri.
    let muted: Bool
    /// Mute availability is separate because some outputs expose only a level.
    let canMute: Bool

    /// Normalize local readings so invalid device values cannot reach the slider.
    init(adjustable: Bool, level: Float, muted: Bool, canMute: Bool) {
        self.adjustable = adjustable
        self.level = VolumeLevel.clamped(level) ?? 0
        self.muted = muted
        self.canMute = canMute
    }

    /// An output without software controls still has a state the iPad can display.
    static let unavailable = VolumeState(adjustable: false, level: 0, muted: false, canMute: false)

    /// Keep the four output fields stable while validating only the incoming level.
    private enum CodingKeys: String, CodingKey {
        case adjustable, level, muted, canMute
    }

    /// Refuse invalid peer levels instead of silently repairing malformed wire data.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let level = try container.decode(Float.self, forKey: .level)
        guard level.isFinite, (0...1).contains(level) else {
            throw DecodingError.dataCorruptedError(
                forKey: .level,
                in: container,
                debugDescription: "Output volume level is outside supported bounds."
            )
        }
        self.init(
            adjustable: try container.decode(Bool.self, forKey: .adjustable),
            level: level,
            muted: try container.decode(Bool.self, forKey: .muted),
            canMute: try container.decode(Bool.self, forKey: .canMute)
        )
    }
}

/// Shares slider validation between local gestures and incoming Mac requests.
enum VolumeLevel {
    /// Nil for NaN or infinity; otherwise clamped to 0...1 for the output's range.
    static func clamped(_ level: Float) -> Float? {
        guard level.isFinite else { return nil }
        return min(max(level, 0), 1)
    }
}

/// Coalesces slider moves so the iPad sends at most one level per interval,
/// and never loses where the finger stopped.
struct VolumeSendThrottle: Sendable {
    private let minimumInterval: TimeInterval
    private var lastSent: TimeInterval?
    private var heldLevel: Float?

    /// Bound gesture traffic while allowing the caller to choose its send cadence.
    init(minimumInterval: TimeInterval = 0.05) {
        self.minimumInterval = minimumInterval
    }

    /// Send the first or due move, retaining only the latest move while waiting.
    mutating func offer(_ level: Float, at time: TimeInterval) -> Float? {
        guard let level = VolumeLevel.clamped(level) else { return nil }
        if let lastSent {
            guard time - lastSent >= minimumInterval else {
                heldLevel = level
                return nil
            }
        }
        lastSent = time
        heldLevel = nil
        return level
    }

    /// Flush a held move when due even if the finger has stopped moving.
    mutating func pendingDue(at time: TimeInterval) -> Float? {
        guard let heldLevel, let lastSent, time - lastSent >= minimumInterval else { return nil }
        self.lastSent = time
        self.heldLevel = nil
        return heldLevel
    }

    /// Preserve the drag's final level and let the next drag begin immediately.
    mutating func finish() -> Float? {
        let level = heldLevel
        heldLevel = nil
        lastSent = nil
        return level
    }
}
