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

@MainActor
struct ShortcutsRequestHandlerTests {
    private let runner = FakeRunner()
    private let apps = FakeApps()
    private let launcher = FakeLauncher()
    private let icons = FakeIcons()

    private func makeHandler(enabled: Bool = true, catalog: MacActionCatalog,
                             sent: @escaping @MainActor (ControlPacket) -> Void) -> ShortcutsRequestHandler {
        ShortcutsRequestHandler(
            settings: { ShortcutsSettings(enabled: enabled, catalog: catalog) },
            ownBundleID: "com.onembyte.skeldri",
            runner: runner, apps: apps, launcher: launcher, icons: icons, send: sent
        )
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
        #expect(sent == [.shortcutsCatalog(buttons: [ActionButton(id: action.id, title: "Twingate", symbol: "lock.shield")])])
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
            runner: runner, apps: apps, launcher: launcher, icons: icons, send: { sent.append($0) }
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
