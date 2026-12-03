import Foundation
import Testing

struct ShortcutsProtocolTests {
    private func roundTrip(_ packet: ControlPacket) throws -> ControlPacket {
        try JSONDecoder().decode(ControlPacket.self, from: JSONEncoder().encode(packet))
    }

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test func everyShortcutsMessageRoundTrips() throws {
        let id = UUID(), request = UUID()
        let packets: [ControlPacket] = [
            .requestShortcuts,
            .shortcutsCatalog(buttons: [ActionButton(id: id, title: "Twingate", symbol: "lock.shield")]),
            .shortcutsUnavailable(.turnedOff),
            .runAction(id: id, requestID: request),
            .requestApps,
            .appsCatalog([AppListing(bundleID: "com.apple.calculator", name: "Calculator")]),
            .appIcons([AppIcon(bundleID: "com.apple.calculator", png: Data([1, 2, 3]))]),
            .openApp(bundleID: "com.apple.calculator", requestID: request),
            .actionResult(requestID: request, outcome: .started),
            .actionResult(requestID: request, outcome: .succeeded),
            .actionResult(requestID: request, outcome: .failed(message: "VPN needs a password")),
            .actionResult(requestID: request, outcome: .refused(.featureOff)),
        ]
        for packet in packets { #expect(try roundTrip(packet) == packet) }
    }

    /// Shortcuts is additive: the version rises, the minimum stays at 1.0's.
    @Test func shortcutsBuildsSpeakVersionNineAndAnnounceIt() {
        #expect(ProtocolVersion.current == 9)
        #expect(ProtocolVersion.minimumCompatible == 8)
        #expect(ProtocolCapability.supported.contains(.shortcuts))
    }

    @Test func buttonDecodingIsBounded() throws {
        let id = UUID().uuidString
        let long = String(repeating: "t", count: MacActionCatalog.maximumTitleLength + 1)
        #expect(throws: DecodingError.self) {
            try decode(ActionButton.self, #"{"id":"\#(id)","title":"\#(long)","symbol":"bolt"}"#)
        }
        #expect(throws: DecodingError.self) {
            try decode(ActionButton.self, #"{"id":"\#(id)","title":"  ","symbol":"bolt"}"#)
        }
        let longSymbol = String(repeating: "s", count: ActionButton.maximumSymbolBytes + 1)
        #expect(throws: DecodingError.self) {
            try decode(ActionButton.self, #"{"id":"\#(id)","title":"OK","symbol":"\#(longSymbol)"}"#)
        }
        #expect(try decode(ActionButton.self, #"{"id":"\#(id)","title":"OK","symbol":"bolt"}"#).title == "OK")
    }

    @Test func appListingDecodingIsBounded() throws {
        let longName = String(repeating: "n", count: AppListing.maximumNameBytes + 1)
        let longID = String(repeating: "i", count: AppListing.maximumBundleIDBytes + 1)
        #expect(throws: DecodingError.self) { try decode(AppListing.self, #"{"bundleID":"a","name":"\#(longName)"}"#) }
        #expect(throws: DecodingError.self) { try decode(AppListing.self, #"{"bundleID":"\#(longID)","name":"A"}"#) }
        #expect(throws: DecodingError.self) { try decode(AppListing.self, #"{"bundleID":"","name":"A"}"#) }
        #expect(throws: DecodingError.self) { try decode(AppListing.self, #"{"bundleID":"a","name":" "}"#) }
        #expect(try decode(AppListing.self, #"{"bundleID":"a","name":"A"}"#) == AppListing(bundleID: "a", name: "A"))
    }

    @Test func appIconDecodingRejectsOversizedImages() throws {
        let tooBig = Data(count: AppIcon.maximumPNGBytes + 1).base64EncodedString()
        #expect(throws: DecodingError.self) { try decode(AppIcon.self, #"{"bundleID":"a","png":"\#(tooBig)"}"#) }
        let fine = Data(count: 10).base64EncodedString()
        #expect(try decode(AppIcon.self, #"{"bundleID":"a","png":"\#(fine)"}"#).png.count == 10)
    }

    /// The full-screen apps picker shows icons at `displayPoints`; drawn from
    /// fewer than two pixels per point they look soft on a Retina iPad.
    @Test func iconsAreRenderedSharpForTheFullScreenPicker() {
        #expect(AppIcon.pixelSide >= 160)
        #expect(AppIcon.displayPoints * 2 == AppIcon.pixelSide)
    }

    /// Measured on 2026-12-03 over the 101 apps on Franco's Mac at 160 px:
    /// median 22 KB, largest 31 KB. The cap must not drop ordinary icons.
    @Test func sizeCapKeepsOrdinaryLargeIcons() {
        #expect(AppIcon.maximumPNGBytes >= 48 * 1024)
        // The biggest allowed icon, base64-encoded, still fits one control message.
        #expect(AppIcon.maximumPNGBytes * 4 / 3 < PacketFramer.controlLimit)
    }

    /// A failure message comes from Shortcuts or macOS, so its length is not ours
    /// to promise; it is cut, not rejected, when the Mac creates it.
    @Test func failureMessagesAreBounded() throws {
        let long = String(repeating: "m", count: ActionOutcome.maximumMessageLength + 50)
        guard case let .failed(message) = ActionOutcome.failure(long) else {
            Issue.record("expected a failure"); return
        }
        #expect(message.count == ActionOutcome.maximumMessageLength)
        let tooLong = String(repeating: "m", count: ActionOutcome.maximumMessageLength + 1)
        #expect(throws: DecodingError.self) {
            try decode(ActionOutcome.self, #"{"failed":{"message":"\#(tooLong)"}}"#)
        }
    }

    /// Icons travel in several messages so no control message nears the 1 MiB
    /// frame limit; each batch stays under the byte budget and order is kept.
    @Test func iconsAreSplitIntoBatchesUnderTheBudget() {
        let icons = (0..<5).map { AppIcon(bundleID: "app\($0)", png: Data(count: 400)) }
        let batches = AppIconBatching.batches(icons, maximumBytes: 1_000)
        #expect(batches.map { $0.map(\.bundleID) } == [["app0", "app1"], ["app2", "app3"], ["app4"]])
        #expect(AppIconBatching.batches([], maximumBytes: 1_000).isEmpty)
        // Base64 grows data by a third; the default budget must leave room in 1 MiB.
        #expect(AppIconBatching.defaultMaximumBytes * 4 / 3 < 1_048_576)
    }

    @Test func refusalReasonsTravelByName() throws {
        let json = try #require(String(data: JSONEncoder().encode(ActionOutcome.refused(.unknownAction)),
                                       encoding: .utf8))
        #expect(json.contains("unknownAction"))
    }
}
