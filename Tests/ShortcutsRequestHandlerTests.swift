import Foundation
import Testing

@MainActor
private final class FakeRunner: ShortcutRunning {
    var ran: [String] = []
    var outcomes: [ActionOutcome] = [.started]
    func run(shortcutNamed name: String, report: @escaping @MainActor (ActionOutcome) -> Void) {
        ran.append(name)
        outcomes.forEach(report)
    }
}

@MainActor
private final class FakeApps: InstalledAppsProviding {
    var list: [AppCandidate] = []
    func candidates() -> [AppCandidate] { list }
}

@MainActor
private final class FakeLauncher: AppLaunching {
    var opened: [AppEntry] = []
    var outcome: ActionOutcome = .succeeded
    func open(_ entry: AppEntry, report: @escaping @MainActor (ActionOutcome) -> Void) {
        opened.append(entry)
        report(outcome)
    }
}

/// A reference the settings closure can read while the test flips it.
@MainActor
private final class Toggle { var enabled = true }

@MainActor
private final class FakeIcons: AppIconRendering {
    var sizes: [String: Int] = [:]
    func png(for entry: AppEntry) -> Data? { sizes[entry.bundleID].map { Data(count: $0) } }
}

/// The Mac's output, as CoreAudio would report it.
@MainActor
private final class FakeVolume: OutputVolumeControlling {
    var state = VolumeState(adjustable: true, level: 0.5, muted: false, canMute: true)
    var levels: [Float] = []
    var mutes: [Bool] = []
    func currentState() -> VolumeState { state }
    func setLevel(_ level: Float) { levels.append(level) }
    func setMuted(_ muted: Bool) { mutes.append(muted) }
}

/// The Mac's VPN services, as SystemConfiguration would report them.
@MainActor
private final class FakeVPN: VPNControlling {
    var statuses: [String: VPNStatus] = [:]
    var performed: [String] = []
    var outcomes: [ActionOutcome] = [.started, .succeeded]
    func status(serviceID: String) -> VPNStatus { statuses[serviceID] ?? .unavailable }
    func perform(_ command: VPNCommand, serviceID: String, report: @escaping @MainActor (ActionOutcome) -> Void) {
        performed.append("\(command) \(serviceID)")
        outcomes.forEach(report)
    }
}

@MainActor
struct ShortcutsRequestHandlerTests {
    private let runner = FakeRunner()
    private let apps = FakeApps()
    private let launcher = FakeLauncher()
    private let icons = FakeIcons()
    private let volume = FakeVolume()
    private let vpn = FakeVPN()

    private func makeHandler(enabled: Bool = true, catalog: MacActionCatalog,
                             sent: @escaping @MainActor (ControlPacket) -> Void) -> ShortcutsRequestHandler {
        ShortcutsRequestHandler(
            settings: { ShortcutsSettings(enabled: enabled, catalog: catalog) },
            ownBundleID: "com.onembyte.skeldri",
            runner: runner, apps: apps, launcher: launcher, icons: icons,
            volume: volume, vpn: vpn, send: sent
        )
    }

    private func vpnCatalog() throws -> (MacActionCatalog, MacAction) {
        var catalog = MacActionCatalog()
        let key = try catalog.addVPN(title: "Twingate", symbol: "lock.shield", serviceID: "tg")
        return (catalog, key)
    }

    private func catalog() throws -> (MacActionCatalog, MacAction) {
        var catalog = MacActionCatalog()
        let action = try catalog.add(title: "Twingate", symbol: "lock.shield", shortcutName: "Twingate On")
        return (catalog, action)
    }

    @Test func answersTurnedOffWhenTheSectionIsOff() throws {
        var sent: [ControlPacket] = []
        let handler = makeHandler(enabled: false, catalog: try catalog().0) { sent.append($0) }
        #expect(handler.handle(.requestShortcuts, sessionApproved: true))
        #expect(handler.handle(.requestApps, sessionApproved: true))
        #expect(sent == [.shortcutsUnavailable(.turnedOff), .shortcutsUnavailable(.turnedOff)])
    }

    @Test func sendsButtonsWithoutShortcutNames() throws {
        let (catalog, action) = try catalog()
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.handle(.requestShortcuts, sessionApproved: true)
        #expect(sent.first == .shortcutsCatalog(buttons: [ActionButton(id: action.id, title: "Twingate", symbol: "lock.shield")]))
    }

    /// The list comes with each VPN key's state and the volume, so the iPad can
    /// draw the whole Touch Bar from one request.
    @Test func sendsTheKeysTheirStatesAndTheVolume() throws {
        let (catalog, key) = try vpnCatalog()
        vpn.statuses["tg"] = .connected
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.handle(.requestShortcuts, sessionApproved: true)
        #expect(sent == [
            .shortcutsCatalog(buttons: [ActionButton(id: key.id, title: "Twingate", symbol: "lock.shield")]),
            .toggleStates([ToggleState(actionID: key.id, phase: .on)]),
            .volumeState(volume.state),
        ])
    }

    @Test func aVPNKeyConnectsWhenOffAndDisconnectsWhenOn() throws {
        let (catalog, key) = try vpnCatalog()
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.handle(.requestShortcuts, sessionApproved: true)
        sent.removeAll()
        vpn.statuses["tg"] = .disconnected
        let first = UUID()
        handler.handle(.runAction(id: key.id, requestID: first), sessionApproved: true)
        vpn.statuses["tg"] = .connected
        let second = UUID()
        handler.handle(.runAction(id: key.id, requestID: second), sessionApproved: true)
        #expect(vpn.performed == ["connect tg", "disconnect tg"])
        #expect(runner.ran.isEmpty)
        #expect(sent == [
            .actionResult(requestID: first, outcome: .started), .actionResult(requestID: first, outcome: .succeeded),
            .actionResult(requestID: second, outcome: .started), .actionResult(requestID: second, outcome: .succeeded),
        ])
    }

    @Test func aVPNKeySaysWhyNothingHappened() throws {
        let (catalog, key) = try vpnCatalog()
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.handle(.requestShortcuts, sessionApproved: true)
        sent.removeAll()
        vpn.statuses["tg"] = .disconnecting
        let first = UUID()
        handler.handle(.runAction(id: key.id, requestID: first), sessionApproved: true)
        vpn.statuses["tg"] = .unavailable
        let second = UUID()
        handler.handle(.runAction(id: key.id, requestID: second), sessionApproved: true)
        #expect(vpn.performed.isEmpty)
        #expect(sent == [
            .actionResult(requestID: first, outcome: .failure(VPNCommand.busyMessage)),
            .actionResult(requestID: second, outcome: .failure(VPNCommand.unavailableMessage)),
        ])
    }

    @Test func setsTheVolumeAndMuteInAnApprovedSession() throws {
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: MacActionCatalog()) { sent.append($0) }
        #expect(handler.handle(.setVolume(level: 0.3), sessionApproved: true))
        #expect(handler.handle(.setVolume(level: 1.8), sessionApproved: true))
        #expect(handler.handle(.setMuted(true), sessionApproved: true))
        #expect(volume.levels == [0.3, 1])
        #expect(volume.mutes == [true])
        #expect(sent.isEmpty)
    }

    @Test func refusesVolumeChangesWhenOffOrUnapproved() throws {
        var sent: [ControlPacket] = []
        let off = makeHandler(enabled: false, catalog: MacActionCatalog()) { sent.append($0) }
        #expect(off.handle(.setVolume(level: 0.3), sessionApproved: true))
        #expect(off.handle(.setMuted(true), sessionApproved: true))
        #expect(sent == [.shortcutsUnavailable(.turnedOff), .shortcutsUnavailable(.turnedOff)])
        sent.removeAll()
        let on = makeHandler(catalog: MacActionCatalog()) { sent.append($0) }
        #expect(on.handle(.setVolume(level: 0.3), sessionApproved: false))
        #expect(on.handle(.setMuted(true), sessionApproved: false))
        #expect(volume.levels.isEmpty && volume.mutes.isEmpty)
        #expect(sent.isEmpty)
    }

    /// Changes made on the Mac (its volume keys, a VPN switched in its menu bar)
    /// reach an iPad that asked for the section, and only that one.
    @Test func pushesVolumeAndVPNChangesOnlyAfterTheIPadAsked() throws {
        let (catalog, key) = try vpnCatalog()
        vpn.statuses["tg"] = .disconnected
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.volumeDidChange()
        handler.vpnStatusDidChange()
        #expect(sent.isEmpty)
        handler.handle(.requestShortcuts, sessionApproved: true)
        sent.removeAll()
        volume.state = VolumeState(adjustable: true, level: 0.9, muted: false, canMute: true)
        handler.volumeDidChange()
        vpn.statuses["tg"] = .connecting
        handler.vpnStatusDidChange()
        #expect(sent == [.volumeState(volume.state),
                         .toggleStates([ToggleState(actionID: key.id, phase: .turningOn)])])
        handler.reset()
        sent.removeAll()
        handler.volumeDidChange()
        handler.vpnStatusDidChange()
        #expect(sent.isEmpty)
    }

    /// With no Refresh button, editing the list or the switch on the Mac
    /// updates the iPad at once, including turning the section back on.
    @Test func pushesTheListWhenTheOwnerChangesIt() throws {
        let (catalog, _) = try vpnCatalog()
        let toggle = Toggle()
        toggle.enabled = false
        var sent: [ControlPacket] = []
        let handler = ShortcutsRequestHandler(
            settings: { ShortcutsSettings(enabled: toggle.enabled, catalog: catalog) },
            ownBundleID: "com.onembyte.skeldri",
            runner: runner, apps: apps, launcher: launcher, icons: icons,
            volume: volume, vpn: vpn, send: { sent.append($0) }
        )
        handler.handle(.requestShortcuts, sessionApproved: true)
        #expect(sent == [.shortcutsUnavailable(.turnedOff)])
        sent.removeAll()
        handler.volumeDidChange()
        #expect(sent.isEmpty)
        toggle.enabled = true
        handler.settingsDidChange()
        #expect(sent.first == .shortcutsCatalog(buttons: catalog.buttons))
        #expect(sent.count == 3)
        toggle.enabled = false
        sent.removeAll()
        handler.settingsDidChange()
        #expect(sent == [.shortcutsUnavailable(.turnedOff)])
    }

    @Test func runsAnOfferedActionAndForwardsEveryOutcome() throws {
        let (catalog, action) = try catalog()
        var sent: [ControlPacket] = []
        runner.outcomes = [.started, .succeeded]
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.handle(.requestShortcuts, sessionApproved: true)
        sent.removeAll()
        let request = UUID()
        handler.handle(.runAction(id: action.id, requestID: request), sessionApproved: true)
        #expect(runner.ran == ["Twingate On"])
        #expect(sent == [.actionResult(requestID: request, outcome: .started),
                         .actionResult(requestID: request, outcome: .succeeded)])
    }

    /// The iPad may only run what this Mac offered to this session.
    @Test func refusesAnActionBeforeTheCatalogWasSent() throws {
        let (catalog, action) = try catalog()
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        let request = UUID()
        handler.handle(.runAction(id: action.id, requestID: request), sessionApproved: true)
        #expect(runner.ran.isEmpty)
        #expect(sent == [.actionResult(requestID: request, outcome: .refused(.unknownAction))])
    }

    @Test func refusesEverythingWhenTurnedOffAfterTheCatalogWasSent() throws {
        let (catalog, action) = try catalog()
        var sent: [ControlPacket] = []
        let toggle = Toggle()
        let handler = ShortcutsRequestHandler(
            settings: { ShortcutsSettings(enabled: toggle.enabled, catalog: catalog) },
            ownBundleID: "com.onembyte.skeldri",
            runner: runner, apps: apps, launcher: launcher, icons: icons,
            volume: volume, vpn: vpn, send: { sent.append($0) }
        )
        handler.handle(.requestShortcuts, sessionApproved: true)
        toggle.enabled = false
        sent.removeAll()
        let request = UUID()
        handler.handle(.runAction(id: action.id, requestID: request), sessionApproved: true)
        #expect(runner.ran.isEmpty)
        #expect(sent == [.actionResult(requestID: request, outcome: .refused(.featureOff))])
    }

    @Test func refusesBeforeApproval() throws {
        let (catalog, action) = try catalog()
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.handle(.requestShortcuts, sessionApproved: true)
        sent.removeAll()
        let request = UUID()
        handler.handle(.runAction(id: action.id, requestID: request), sessionApproved: false)
        #expect(sent == [.actionResult(requestID: request, outcome: .refused(.notApproved))])
    }

    @Test func sendsTheAppListThenIconsInBatchesSkippingOversizedOnes() throws {
        var sent: [ControlPacket] = []
        apps.list = [
            AppCandidate(bundleID: "z", name: "Zoom", url: URL(fileURLWithPath: "/Applications/Zoom.app"), isBackgroundOnly: false),
            AppCandidate(bundleID: "c", name: "Calculator", url: URL(fileURLWithPath: "/System/Applications/Calculator.app"), isBackgroundOnly: false),
            AppCandidate(bundleID: "com.onembyte.skeldri", name: "Skeldri", url: URL(fileURLWithPath: "/Applications/Skeldri.app"), isBackgroundOnly: false),
        ]
        icons.sizes = ["c": 100, "z": AppIcon.maximumPNGBytes + 1]
        let handler = makeHandler(catalog: MacActionCatalog()) { sent.append($0) }
        handler.handle(.requestApps, sessionApproved: true)
        #expect(sent == [
            .appsCatalog([AppListing(bundleID: "c", name: "Calculator"), AppListing(bundleID: "z", name: "Zoom")]),
            .appIcons([AppIcon(bundleID: "c", png: Data(count: 100))]),
        ])
    }

    @Test func opensAnOfferedAppAndRefusesOthers() throws {
        var sent: [ControlPacket] = []
        apps.list = [AppCandidate(bundleID: "c", name: "Calculator",
                                  url: URL(fileURLWithPath: "/System/Applications/Calculator.app"), isBackgroundOnly: false)]
        let handler = makeHandler(catalog: MacActionCatalog()) { sent.append($0) }
        handler.handle(.requestApps, sessionApproved: true)
        sent.removeAll()
        let first = UUID(), second = UUID()
        handler.handle(.openApp(bundleID: "c", requestID: first), sessionApproved: true)
        handler.handle(.openApp(bundleID: "com.example.never-offered", requestID: second), sessionApproved: true)
        #expect(launcher.opened.map(\.bundleID) == ["c"])
        #expect(sent == [.actionResult(requestID: first, outcome: .succeeded),
                         .actionResult(requestID: second, outcome: .refused(.unknownAction))])
    }

    /// A new session starts with nothing offered.
    @Test func resetForgetsWhatWasOffered() throws {
        let (catalog, action) = try catalog()
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: catalog) { sent.append($0) }
        handler.handle(.requestShortcuts, sessionApproved: true)
        handler.reset()
        sent.removeAll()
        let request = UUID()
        handler.handle(.runAction(id: action.id, requestID: request), sessionApproved: true)
        #expect(sent == [.actionResult(requestID: request, outcome: .refused(.unknownAction))])
    }

    @Test func ignoresMessagesThatAreNotShortcuts() throws {
        var sent: [ControlPacket] = []
        let handler = makeHandler(catalog: MacActionCatalog()) { sent.append($0) }
        #expect(!handler.handle(.clear, sessionApproved: true))
        #expect(sent.isEmpty)
    }
}
