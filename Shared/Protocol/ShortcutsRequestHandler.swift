import Foundation

/// A fresh snapshot lets the owner's changes govern each incoming request.
struct ShortcutsSettings: Sendable {
    let enabled: Bool
    let catalog: MacActionCatalog
}

/// Keeps shortcut execution outside the application layer while preserving progress reports.
@MainActor
protocol ShortcutRunning {
    func run(shortcutNamed name: String, report: @escaping @MainActor (ActionOutcome) -> Void)
}

/// Supplies discovery values so shared policy can filter apps without AppKit.
@MainActor
protocol InstalledAppsProviding {
    func candidates() -> [AppCandidate]
}

/// Launches the local copy the Mac offered, without accepting a peer-supplied path.
@MainActor
protocol AppLaunching {
    func open(_ entry: AppEntry, report: @escaping @MainActor (ActionOutcome) -> Void)
}

/// Keeps platform image rendering outside shared catalog and size policies.
@MainActor
protocol AppIconRendering {
    func png(for entry: AppEntry) -> Data?
}

/// Owns one session's offers so incoming identifiers cannot authorize arbitrary Mac actions.
@MainActor
final class ShortcutsRequestHandler {
    private let settings: @MainActor () -> ShortcutsSettings
    private let ownBundleID: String
    private let runner: any ShortcutRunning
    private let apps: any InstalledAppsProviding
    private let launcher: any AppLaunching
    private let icons: any AppIconRendering
    private let send: @MainActor (ControlPacket) -> Void

    private var offeredActionIDs: Set<UUID> = []
    private var offeredApps: [String: AppEntry] = [:]

    /// Injected ports keep execution and transport replaceable without changing authorization.
    init(
        settings: @escaping @MainActor () -> ShortcutsSettings,
        ownBundleID: String,
        runner: any ShortcutRunning,
        apps: any InstalledAppsProviding,
        launcher: any AppLaunching,
        icons: any AppIconRendering,
        send: @escaping @MainActor (ControlPacket) -> Void
    ) {
        self.settings = settings
        self.ownBundleID = ownBundleID
        self.runner = runner
        self.apps = apps
        self.launcher = launcher
        self.icons = icons
        self.send = send
    }

    /// Returns whether this handler consumed the packet so other use cases can share transport.
    @discardableResult
    func handle(_ packet: ControlPacket, sessionApproved: Bool) -> Bool {
        switch packet {
        case .requestShortcuts:
            let current = settings()
            guard current.enabled else {
                send(.shortcutsUnavailable(.turnedOff))
                return true
            }
            let buttons = current.catalog.buttons
            offeredActionIDs = Set(buttons.map(\.id))
            send(.shortcutsCatalog(buttons: buttons))

        case let .runAction(id, requestID):
            let current = settings()
            switch ActionRequestPolicy.decide(
                actionID: id,
                featureEnabled: current.enabled,
                sessionApproved: sessionApproved,
                offeredIDs: offeredActionIDs,
                catalog: current.catalog
            ) {
            case let .refused(reason):
                send(.actionResult(requestID: requestID, outcome: .refused(reason)))
            case let .run(action):
                runner.run(shortcutNamed: action.shortcutName) { [send] outcome in
                    send(.actionResult(requestID: requestID, outcome: outcome))
                }
            }

        case .requestApps:
            guard settings().enabled else {
                send(.shortcutsUnavailable(.turnedOff))
                return true
            }
            let entries = AppCatalogPolicy.entries(from: apps.candidates(), excluding: ownBundleID)
            offeredApps = Dictionary(uniqueKeysWithValues: entries.map { ($0.bundleID, $0) })
            send(.appsCatalog(entries.map { AppListing(bundleID: $0.bundleID, name: $0.name) }))

            let renderedIcons = entries.compactMap { entry -> AppIcon? in
                guard let png = icons.png(for: entry), png.count <= AppIcon.maximumPNGBytes else {
                    return nil
                }
                return AppIcon(bundleID: entry.bundleID, png: png)
            }
            for batch in AppIconBatching.batches(renderedIcons) {
                send(.appIcons(batch))
            }

        case let .openApp(bundleID, requestID):
            let current = settings()
            guard current.enabled else {
                send(.actionResult(requestID: requestID, outcome: .refused(.featureOff)))
                return true
            }
            guard sessionApproved else {
                send(.actionResult(requestID: requestID, outcome: .refused(.notApproved)))
                return true
            }
            guard AppCatalogPolicy.mayOpen(
                bundleID: bundleID,
                featureEnabled: current.enabled,
                sessionApproved: sessionApproved,
                offeredBundleIDs: Set(offeredApps.keys)
            ), let entry = offeredApps[bundleID] else {
                send(.actionResult(requestID: requestID, outcome: .refused(.unknownAction)))
                return true
            }
            launcher.open(entry) { [send] outcome in
                send(.actionResult(requestID: requestID, outcome: outcome))
            }

        default:
            return false
        }
        return true
    }

    /// A new session must receive its own catalogs before it can request any action.
    func reset() {
        offeredActionIDs.removeAll()
        offeredApps.removeAll()
    }
}
