import Foundation
import Testing

// Phase 2 of the Shortcuts section (docs/SHORTCUTS_PLAN.md, 2026-12-04): the
// Mac's volume and VPN keys, shown on the iPad like a Touch Bar.

/// The Mac's output volume as the iPad's slider shows it (B2).
struct VolumeStateTests {
    @Test func clampsTheLevelIntoRange() {
        #expect(VolumeState(adjustable: true, level: 1.4, muted: false, canMute: true).level == 1)
        #expect(VolumeState(adjustable: true, level: -0.2, muted: false, canMute: true).level == 0)
        #expect(VolumeState(adjustable: true, level: 0.25, muted: true, canMute: true).level == 0.25)
    }

    /// An output such as the Scarlett Solo has no volume the Mac can set.
    @Test func unavailableIsNeitherAdjustableNorMutable() {
        #expect(!VolumeState.unavailable.adjustable)
        #expect(!VolumeState.unavailable.canMute)
    }

    /// The level arrives from another device, so a value out of range is refused.
    @Test func decodingRejectsALevelOutOfRange() throws {
        let good = #"{"adjustable":true,"level":0.5,"muted":false,"canMute":true}"#
        #expect(try JSONDecoder().decode(VolumeState.self, from: Data(good.utf8)).level == 0.5)
        let bad = #"{"adjustable":true,"level":3,"muted":false,"canMute":true}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(VolumeState.self, from: Data(bad.utf8))
        }
    }

    @Test func requestedLevelsAreClampedAndNonNumbersRefused() {
        #expect(VolumeLevel.clamped(0.4) == 0.4)
        #expect(VolumeLevel.clamped(7) == 1)
        #expect(VolumeLevel.clamped(-1) == 0)
        #expect(VolumeLevel.clamped(.nan) == nil)
        #expect(VolumeLevel.clamped(.infinity) == nil)
    }
}

/// Dragging the slider must not flood the connection, and where the finger
/// stops must still reach the Mac.
struct VolumeSendThrottleTests {
    @Test func sendsTheFirstMoveAtOnce() {
        var throttle = VolumeSendThrottle(minimumInterval: 0.05)
        #expect(throttle.offer(0.3, at: 10) == 0.3)
    }

    @Test func holdsMovesInsideTheIntervalAndSendsTheLatestWhenDue() {
        var throttle = VolumeSendThrottle(minimumInterval: 0.05)
        _ = throttle.offer(0.3, at: 10)
        #expect(throttle.offer(0.32, at: 10.01) == nil)
        #expect(throttle.offer(0.35, at: 10.02) == nil)
        #expect(throttle.pendingDue(at: 10.03) == nil)
        #expect(throttle.pendingDue(at: 10.06) == 0.35)
        #expect(throttle.pendingDue(at: 10.2) == nil)
    }

    @Test func aMoveAfterTheIntervalGoesStraightOut() {
        var throttle = VolumeSendThrottle(minimumInterval: 0.05)
        _ = throttle.offer(0.3, at: 10)
        #expect(throttle.offer(0.5, at: 10.06) == 0.5)
    }

    @Test func liftingTheFingerSendsWhatIsHeldAndTheNextDragStartsFresh() {
        var throttle = VolumeSendThrottle(minimumInterval: 0.05)
        _ = throttle.offer(0.3, at: 10)
        _ = throttle.offer(0.9, at: 10.01)
        #expect(throttle.finish() == 0.9)
        #expect(throttle.finish() == nil)
        #expect(throttle.offer(0.2, at: 10.02) == 0.2)
    }

    @Test func clampsAndIgnoresNonNumbers() {
        var throttle = VolumeSendThrottle(minimumInterval: 0.05)
        #expect(throttle.offer(.nan, at: 10) == nil)
        #expect(throttle.offer(1.5, at: 10) == 1)
    }
}

/// A VPN key lights while its VPN is on and toggles it when pressed (B1).
struct VPNStatusTests {
    /// SCNetworkConnectionStatus: -1 invalid, 0 disconnected, 1 connecting,
    /// 2 connected, 3 disconnecting.
    @Test func readsSystemConfigurationStatus() {
        #expect(VPNStatus(systemConfigurationStatus: -1) == .unavailable)
        #expect(VPNStatus(systemConfigurationStatus: 0) == .disconnected)
        #expect(VPNStatus(systemConfigurationStatus: 1) == .connecting)
        #expect(VPNStatus(systemConfigurationStatus: 2) == .connected)
        #expect(VPNStatus(systemConfigurationStatus: 3) == .disconnecting)
        #expect(VPNStatus(systemConfigurationStatus: 42) == .unavailable)
    }

    @Test func aKeyLightsWhileItsVPNIsOn() {
        #expect(VPNStatus.unavailable.phase == .off)
        #expect(VPNStatus.disconnected.phase == .off)
        #expect(VPNStatus.connecting.phase == .turningOn)
        #expect(VPNStatus.connected.phase == .on)
        #expect(VPNStatus.disconnecting.phase == .turningOff)
    }

    /// One key per VPN: a press connects it when off, and disconnects it when
    /// it is on or on its way.
    @Test func aPressTogglesTheVPN() {
        #expect(VPNStatus.disconnected.command == .connect)
        #expect(VPNStatus.connected.command == .disconnect)
        #expect(VPNStatus.connecting.command == .disconnect)
        #expect(VPNStatus.disconnecting.command == nil)
        #expect(VPNStatus.unavailable.command == nil)
    }

    /// Spike N2: Twingate's tunnel stopped itself one second after a start, so
    /// falling back to disconnected is a failure, not a success.
    @Test func aConnectSucceedsWhenConnectedAndFailsWhenTheVPNStopsItself() {
        #expect(VPNCommand.connect.outcome(reaching: .connecting) == nil)
        #expect(VPNCommand.connect.outcome(reaching: .connected) == .succeeded)
        #expect(VPNCommand.connect.outcome(reaching: .disconnected) == .failure(VPNCommand.stoppedMessage))
        #expect(VPNCommand.connect.outcome(reaching: .unavailable) == .failure(VPNCommand.unavailableMessage))
    }

    @Test func aDisconnectSucceedsWhenDisconnected() {
        #expect(VPNCommand.disconnect.outcome(reaching: .disconnecting) == nil)
        #expect(VPNCommand.disconnect.outcome(reaching: .connected) == nil)
        #expect(VPNCommand.disconnect.outcome(reaching: .disconnected) == .succeeded)
        #expect(VPNCommand.disconnect.outcome(reaching: .unavailable) == .failure(VPNCommand.unavailableMessage))
    }

    @Test func messagesFitTheWireLimit() {
        for message in [VPNCommand.stoppedMessage, VPNCommand.unavailableMessage, VPNCommand.busyMessage] {
            #expect(!message.isEmpty && message.count <= ActionOutcome.maximumMessageLength)
        }
    }
}

struct ToggleStateTests {
    @Test func roundTrips() throws {
        let state = ToggleState(actionID: UUID(), phase: .turningOn)
        #expect(try JSONDecoder().decode(ToggleState.self, from: JSONEncoder().encode(state)) == state)
    }

    /// A phase a later Mac adds must not break this iPad's connection.
    @Test func anUnknownPhaseReadsAsOff() throws {
        let json = #"{"actionID":"\#(UUID().uuidString)","phase":"blinking"}"#
        #expect(try JSONDecoder().decode(ToggleState.self, from: Data(json.utf8)).phase == .off)
    }
}

/// The owner adds a VPN key on the Mac by picking one of the Mac's VPNs.
struct VPNKeyCatalogTests {
    private let twingateID = "A68C1006-E9D0-4758-A57E-5BF09E06C8D4"
    private let fortiID = "5387FDDF-AC8F-43EA-BEC3-46FB846FCF00"

    @Test func addsAVPNKeyWithTrimmedTextAndADefaultSymbol() throws {
        var catalog = MacActionCatalog()
        let key = try catalog.addVPN(title: " Twingate ", symbol: " ", serviceID: twingateID)
        #expect(key.title == "Twingate")
        #expect(key.symbol == MacActionCatalog.defaultVPNSymbol)
        #expect(key.kind == .vpn(serviceID: twingateID))
        #expect(key.shortcutName == nil)
        #expect(catalog.vpnKeys == [VPNKey(actionID: key.id, serviceID: twingateID)])
    }

    @Test func refusesABlankTitleABlankVPNOrTheSameVPNTwice() throws {
        var catalog = MacActionCatalog()
        #expect(throws: MacActionCatalog.ValidationError.emptyVPN) {
            try catalog.addVPN(title: "Twingate", symbol: "", serviceID: "  ")
        }
        #expect(throws: MacActionCatalog.ValidationError.emptyTitle) {
            try catalog.addVPN(title: " ", symbol: "", serviceID: fortiID)
        }
        try catalog.addVPN(title: "Twingate", symbol: "", serviceID: twingateID)
        #expect(throws: MacActionCatalog.ValidationError.duplicateVPN) {
            try catalog.addVPN(title: "Twingate again", symbol: "", serviceID: twingateID)
        }
        #expect(catalog.actions.count == 1)
    }

    @Test func vpnKeysCountTowardTheLimit() throws {
        var catalog = MacActionCatalog()
        for index in 0..<MacActionCatalog.maximumCount {
            try catalog.add(title: "Button \(index)", symbol: "", shortcutName: "Shortcut \(index)")
        }
        #expect(throws: MacActionCatalog.ValidationError.full) {
            try catalog.addVPN(title: "Twingate", symbol: "", serviceID: twingateID)
        }
    }

    @Test func shortcutsKeepTheirName() throws {
        var catalog = MacActionCatalog()
        let action = try catalog.add(title: "Lights", symbol: "", shortcutName: "Lights On")
        #expect(action.kind == .shortcut(name: "Lights On"))
        #expect(action.shortcutName == "Lights On")
        #expect(catalog.vpnKeys.isEmpty)
    }

    /// The iPad sees a VPN key like any other: an identifier, a title and a symbol.
    @Test func buttonsOmitTheServiceID() throws {
        var catalog = MacActionCatalog()
        let key = try catalog.addVPN(title: "Twingate", symbol: "lock.shield", serviceID: twingateID)
        #expect(catalog.buttons == [ActionButton(id: key.id, title: "Twingate", symbol: "lock.shield")])
        let json = try #require(String(data: JSONEncoder().encode(catalog.buttons), encoding: .utf8))
        #expect(!json.contains(twingateID))
    }

    @Test func aMixedListSurvivesEncoding() throws {
        var catalog = MacActionCatalog()
        try catalog.add(title: "Lights", symbol: "", shortcutName: "Lights On")
        try catalog.addVPN(title: "Twingate", symbol: "", serviceID: twingateID)
        let decoded = try JSONDecoder().decode(MacActionCatalog.self, from: JSONEncoder().encode(catalog))
        #expect(decoded == catalog)
    }

    /// 1.1 (3) saved its buttons with a shortcut name and no kind; they must still load.
    @Test func readsTheListSavedByBuild3() throws {
        let id = UUID()
        let json = #"{"actions":[{"id":"\#(id.uuidString)","title":"Twingate","symbol":"lock.shield","shortcutName":"Twingate On"}]}"#
        let catalog = try JSONDecoder().decode(MacActionCatalog.self, from: Data(json.utf8))
        #expect(catalog.action(id: id)?.kind == .shortcut(name: "Twingate On"))
    }

    @Test func theDefaultVPNSymbolIsOfferedInTheEditor() {
        #expect(ShortcutsEditorCopy.symbolChoices.contains(MacActionCatalog.defaultVPNSymbol))
    }
}

struct TouchBarProtocolTests {
    private func roundTrip(_ packet: ControlPacket) throws -> ControlPacket {
        try JSONDecoder().decode(ControlPacket.self, from: JSONEncoder().encode(packet))
    }

    @Test func everyNewMessageRoundTrips() throws {
        let packets: [ControlPacket] = [
            .volumeState(VolumeState(adjustable: true, level: 0.5, muted: false, canMute: true)),
            .volumeState(.unavailable),
            .setVolume(level: 0.75),
            .setMuted(true),
            .toggleStates([ToggleState(actionID: UUID(), phase: .on)]),
        ]
        for packet in packets { #expect(try roundTrip(packet) == packet) }
    }

    /// Volume is additive: version 10, the minimum stays at 1.0's 8, and the
    /// Mac announces it so the iPad shows the strip only when it works.
    @Test func volumeBuildsSpeakVersionTenAndAnnounceIt() {
        #expect(ProtocolVersion.current == 10)
        #expect(ProtocolVersion.minimumCompatible == 8)
        #expect(ProtocolCapability.volume.rawValue == "volume")
        #expect(ProtocolCapability.supported.contains(.volume))
    }

    /// Reading must not change the Mac's sound any more than it may run an action.
    @Test func readModeRefusesVolumeChanges() {
        #expect(!LectureInputPolicy.allows(.setVolume(level: 0.5), whileIn: .lecture))
        #expect(!LectureInputPolicy.allows(.setMuted(true), whileIn: .lecture))
        #expect(LectureInputPolicy.allows(.setVolume(level: 0.5), whileIn: .drawing))
        #expect(LectureInputPolicy.allows(.volumeState(.unavailable), whileIn: .lecture))
    }
}
