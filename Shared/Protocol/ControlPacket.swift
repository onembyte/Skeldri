import Foundation

/// Codable control-plane message. Explicit associated values keep mutations deterministic.
enum ControlPacket: Codable, Sendable, Equatable {
    /// `minimumVersion` and `capabilities` arrived in protocol 8; earlier
    /// builds omit them, which `ProtocolCompatibility` reads as "exactly my
    /// version" and an empty feature set.
    case hello(version: Int, channel: ConnectionChannel, client: String, sessionID: UUID,
               minimumVersion: Int? = nil, capabilities: Set<ProtocolCapability>? = nil)
    /// The Mac's answer to a control-channel hello it accepted.
    case serverHello(version: Int, minimumVersion: Int, capabilities: Set<ProtocolCapability>)
    /// `expected` is the sender's version; with `minimumVersion` the receiver can
    /// tell which device has to update.
    case incompatibleVersion(expected: Int, minimumVersion: Int? = nil)
    case authorizationRequired
    case authorizationResult(approved: Bool)
    case ping(id: UUID, sentAt: Double)
    case pong(id: UUID, sentAt: Double)
    case videoAcknowledgement(streamID: UUID, sequence: UInt64, requiresKeyframe: Bool)
    case inputMode(SkeldriInputMode)
    case trackpad(TrackpadEvent)
    case displays([DisplayDescriptor])
    case display(DisplayDescriptor)
    case selectDisplay(id: UInt32)
    case requestLectureSourceSelection(requestID: UUID)
    case lectureSourceSelected(LectureSourceDescriptor, generation: UUID)
    case lectureSourceUnavailable(reason: LectureSourceUnavailableReason, generation: UUID)
    case leaveLectureMode
    /// The iPad requests the actions the Mac's owner allows it to run.
    case requestShortcuts
    /// The Mac supplies button metadata without exposing shortcut names.
    case shortcutsCatalog(buttons: [ActionButton])
    /// The Mac explains why the Shortcuts section is unavailable.
    case shortcutsUnavailable(ShortcutsUnavailableReason)
    /// The iPad requests an offered action with an identifier to correlate replies.
    case runAction(id: UUID, requestID: UUID)
    /// The iPad requests the applications the Mac allows it to open.
    case requestApps
    /// The Mac supplies application identifiers and names for the picker.
    case appsCatalog([AppListing])
    /// The Mac supplies icons separately to keep catalog messages small.
    case appIcons([AppIcon])
    /// The iPad requests an offered application with an identifier to correlate replies.
    case openApp(bundleID: String, requestID: UUID)
    /// The Mac reports progress or refusal for the iPad's matching request.
    case actionResult(requestID: UUID, outcome: ActionOutcome)
    /// The Mac supplies its current output state so the iPad can reflect local changes.
    case volumeState(VolumeState)
    /// The iPad requests a normalized level for the Mac's current output.
    case setVolume(level: Float)
    /// The iPad requests mute on the Mac's current output without streaming audio.
    case setMuted(Bool)
    /// The Mac supplies switch phases so the iPad lights the owner's VPN keys.
    case toggleStates([ToggleState])
    case strokeBegin(id: UUID, style: StrokeStyle, point: StrokePoint)
    case strokePoints(id: UUID, points: [StrokePoint])
    case strokeEnd(id: UUID)
    case deleteStrokes(ids: [UUID])
    case clear
    case canvasSnapshot([Stroke])
}

struct VideoConfiguration: Codable, Sendable, Equatable {
    /// Identifies one encoder lifetime so delayed frames from an old display can be rejected.
    let streamID: UUID
    let width: Int
    let height: Int
    let sps: Data
    let pps: Data
}

/// Metadata preceding one length-delimited H.264 access unit payload.
struct VideoFrameHeader: Codable, Sendable, Equatable {
    let streamID: UUID
    let sequence: UInt64
    let presentationTime: Double
    let isKeyframe: Bool
}

enum VideoEnvelopeError: Error { case truncated, invalidHeader }

/// Packs small JSON timing metadata before the encoded AVCC access unit.
enum VideoEnvelope {
    static func encode(header: VideoFrameHeader, accessUnit: Data) throws -> Data {
        let metadata = try JSONEncoder().encode(header)
        var length = UInt32(metadata.count).bigEndian
        var result = withUnsafeBytes(of: &length) { Data($0) }
        result.append(metadata); result.append(accessUnit)
        return result
    }

    static func decode(_ data: Data) throws -> (VideoFrameHeader, Data) {
        guard data.count >= 4 else { throw VideoEnvelopeError.truncated }
        let length = data.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard length <= data.count - 4 else { throw VideoEnvelopeError.truncated }
        let split = 4 + Int(length)
        guard let header = try? JSONDecoder().decode(VideoFrameHeader.self, from: data.subdata(in: 4..<split)) else { throw VideoEnvelopeError.invalidHeader }
        return (header, data.subdata(in: split..<data.count))
    }
}
