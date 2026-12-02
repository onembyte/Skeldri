import Foundation
import Testing

struct ProtocolCompatibilityTests {
    @Test func sameVersionIsCompatible() {
        #expect(ProtocolCompatibility.evaluate(localVersion: 8, localMinimum: 8, peerVersion: 8, peerMinimum: 8)
                == .compatible(negotiated: 8))
    }

    /// A newer peer that still supports this build's version must not be turned
    /// away: both sides speak the older of the two.
    @Test func newerPeerThatStillSupportsUsNegotiatesDown() {
        #expect(ProtocolCompatibility.evaluate(localVersion: 8, localMinimum: 8, peerVersion: 10, peerMinimum: 8)
                == .compatible(negotiated: 8))
        #expect(ProtocolCompatibility.evaluate(localVersion: 10, localMinimum: 8, peerVersion: 8, peerMinimum: 8)
                == .compatible(negotiated: 8))
    }

    @Test func peerBelowOurMinimumMustUpdate() {
        #expect(ProtocolCompatibility.evaluate(localVersion: 10, localMinimum: 9, peerVersion: 8, peerMinimum: 8)
                == .peerTooOld)
    }

    @Test func peerThatRequiresNewerThanUsMeansWeMustUpdate() {
        #expect(ProtocolCompatibility.evaluate(localVersion: 8, localMinimum: 8, peerVersion: 11, peerMinimum: 9)
                == .localTooOld)
    }

    /// Builds before negotiation (protocol 7 and earlier) sent no minimum and
    /// accepted only their own version.
    @Test func peerWithoutMinimumAcceptsOnlyItsOwnVersion() {
        #expect(ProtocolCompatibility.evaluate(localVersion: 8, localMinimum: 8, peerVersion: 7, peerMinimum: nil)
                == .peerTooOld)
        #expect(ProtocolCompatibility.evaluate(localVersion: 8, localMinimum: 8, peerVersion: 9, peerMinimum: nil)
                == .localTooOld)
    }

    /// 1.0 (protocol 8) is the oldest build later versions keep working with.
    @Test func everyBuildStillAcceptsOnePointZero() {
        #expect(ProtocolVersion.current >= 8)
        #expect(ProtocolVersion.minimumCompatible == 8)
        #expect(ProtocolVersion.minimumCompatible <= ProtocolVersion.current)
    }
}

struct ControlPacketDecodingTests {
    private func decode(_ json: String) -> ControlPacketDecoding {
        ControlPacketDecoding.decode(Data(json.utf8))
    }

    @Test func knownMessageDecodes() throws {
        let data = try JSONEncoder().encode(ControlPacket.clear)
        #expect(ControlPacketDecoding.decode(data) == .packet(.clear))
    }

    /// A newer peer's message this build has never heard of is ignored, not
    /// treated as an attack, so the session survives.
    @Test func wellFormedUnknownMessageIsReportedAsUnknown() {
        #expect(decode(#"{"runShortcut":{"id":"3"}}"#) == .unknown(kind: "runShortcut"))
        #expect(decode(#"{"somethingNew":{}}"#) == .unknown(kind: "somethingNew"))
    }

    /// A message type this build knows, with a payload it cannot read, is still
    /// a protocol violation.
    @Test func knownMessageWithBrokenPayloadIsMalformed() {
        #expect(decode(#"{"hello":{"version":"eight"}}"#) == .malformed)
        #expect(decode(#"{"selectDisplay":{}}"#) == .malformed)
        #expect(decode(#"{"clear":5}"#) == .malformed)
    }

    @Test func anythingThatIsNotOneMessageIsMalformed() {
        #expect(decode("not json") == .malformed)
        #expect(decode("[]") == .malformed)
        #expect(decode("{}") == .malformed)
        #expect(decode(#"{"a":{},"b":{}}"#) == .malformed)
        #expect(decode(#"{"somethingNew":5}"#) == .malformed)
    }

    /// Bounds what an unknown peer can push into the log.
    @Test func overlongUnknownKindIsMalformed() {
        let kind = String(repeating: "x", count: ControlPacketDecoding.maximumKindLength + 1)
        #expect(decode(#"{"\#(kind)":{}}"#) == .malformed)
    }
}

struct ProtocolNegotiationMessageTests {
    @Test func helloCarriesMinimumAndCapabilities() throws {
        let id = UUID()
        let hello = ControlPacket.hello(version: 8, channel: .control, client: "iPad", sessionID: id,
                                        minimumVersion: 8, capabilities: [.draw, .trackpad, .read])
        let decoded = try JSONDecoder().decode(ControlPacket.self, from: JSONEncoder().encode(hello))
        #expect(decoded == hello)
    }

    /// Hellos from builds before negotiation have neither field.
    @Test func helloWithoutNegotiationFieldsStillDecodes() throws {
        let id = UUID()
        let json = #"{"hello":{"version":7,"channel":"control","client":"iPad","sessionID":"\#(id.uuidString)"}}"#
        let decoded = try JSONDecoder().decode(ControlPacket.self, from: Data(json.utf8))
        #expect(decoded == .hello(version: 7, channel: .control, client: "iPad", sessionID: id))
    }

    /// Capabilities are open strings, so a newer peer's unknown feature does not
    /// break decoding.
    @Test func unknownCapabilityDecodes() throws {
        let json = #"{"serverHello":{"version":9,"minimumVersion":8,"capabilities":["draw","shortcuts"]}}"#
        let decoded = try JSONDecoder().decode(ControlPacket.self, from: Data(json.utf8))
        #expect(decoded == .serverHello(version: 9, minimumVersion: 8,
                                        capabilities: [.draw, ProtocolCapability(rawValue: "shortcuts")]))
    }

    @Test func incompatibleVersionNamesTheMinimum() throws {
        let packet = ControlPacket.incompatibleVersion(expected: 9, minimumVersion: 8)
        let decoded = try JSONDecoder().decode(ControlPacket.self, from: JSONEncoder().encode(packet))
        #expect(decoded == packet)
    }

    @Test func thisBuildAnnouncesItsFeatures() {
        #expect(ProtocolCapability.supported.isSuperset(of: [.draw, .trackpad, .read]))
    }
}

struct VersionMismatchAdviceTests {
    @Test func tellsWhichDeviceToUpdate() {
        #expect(VersionMismatchAdvice(.peerTooOld) == .updateOtherDevice)
        #expect(VersionMismatchAdvice(.localTooOld) == .updateThisDevice)
        #expect(VersionMismatchAdvice(.compatible(negotiated: 8)) == nil)
    }
}
