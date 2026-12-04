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

/// Keeps output control behind a port so shared requests need no CoreAudio types.
@MainActor
protocol OutputVolumeControlling {
    /// Read the current output so the iPad follows changes made on the Mac.
    func currentState() -> VolumeState
    /// Apply a validated level to whichever output the Mac currently uses.
    func setLevel(_ level: Float)
    /// Apply mute independently of whether the output exposes a settable level.
    func setMuted(_ muted: Bool)
}

/// Keeps VPN service access behind a port instead of importing SystemConfiguration.
@MainActor
protocol VPNControlling {
    /// Query the owner's saved service so a press uses its latest state.
    func status(serviceID: String) -> VPNStatus
    /// Reports every outcome; the last one is final so requests retain their correlation.
    func perform(_ command: VPNCommand, serviceID: String, report: @escaping @MainActor (ActionOutcome) -> Void)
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
    private let volume: any OutputVolumeControlling
    private let vpn: any VPNControlling
    private let send: @MainActor (ControlPacket) -> Void

    private var offeredActionIDs: Set<UUID> = []
    private var offeredApps: [String: AppEntry] = [:]
    private var requestedShortcuts = false

    /// Injected ports keep execution and transport replaceable without changing authorization.
    init(
        settings: @escaping @MainActor () -> ShortcutsSettings,
        ownBundleID: String,
        runner: any ShortcutRunning,
        apps: any InstalledAppsProviding,
        launcher: any AppLaunching,
        icons: any AppIconRendering,
        volume: any OutputVolumeControlling,
        vpn: any VPNControlling,
        send: @escaping @MainActor (ControlPacket) -> Void
    ) {
        self.settings = settings
        self.ownBundleID = ownBundleID
        self.runner = runner
        self.apps = apps
        self.launcher = launcher
        self.icons = icons
        self.volume = volume
        self.vpn = vpn
        self.send = send
    }

    /// Returns whether this handler consumed the packet so other use cases can share transport.
    @discardableResult
    func handle(_ packet: ControlPacket, sessionApproved: Bool) -> Bool {
        switch packet {
        case .requestShortcuts:
            if sessionApproved { requestedShortcuts = true }
            sendShortcuts(settings())

        case let .setVolume(level):
            guard settings().enabled else {
                send(.shortcutsUnavailable(.turnedOff))
                return true
            }
            guard sessionApproved, let level = VolumeLevel.clamped(level) else { return true }
            volume.setLevel(level)

        case let .setMuted(muted):
            guard settings().enabled else {
                send(.shortcutsUnavailable(.turnedOff))
                return true
            }
            guard sessionApproved else { return true }
            volume.setMuted(muted)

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
                run(action, requestID: requestID)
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
        requestedShortcuts = false
    }

    /// Push output changes only to an approved session that requested this section.
    func volumeDidChange() {
        guard requestedShortcuts, settings().enabled else { return }
        send(.volumeState(volume.currentState()))
    }

    /// Keep VPN key lighting synchronized with changes made outside Skeldri.
    func vpnStatusDidChange() {
        guard requestedShortcuts else { return }
        let current = settings()
        guard current.enabled else { return }
        sendToggleStates(current.catalog)
    }

    /// Refresh offers and controls after owner edits, including re-enabling the section.
    func settingsDidChange() {
        guard requestedShortcuts else { return }
        sendShortcuts(settings())
    }

    private func sendShortcuts(_ current: ShortcutsSettings) {
        guard current.enabled else {
            send(.shortcutsUnavailable(.turnedOff))
            return
        }
        let buttons = current.catalog.buttons
        offeredActionIDs = Set(buttons.map(\.id))
        send(.shortcutsCatalog(buttons: buttons))
        sendToggleStates(current.catalog)
        send(.volumeState(volume.currentState()))
    }

    private func sendToggleStates(_ catalog: MacActionCatalog) {
        send(.toggleStates(catalog.vpnKeys.map { key in
            ToggleState(actionID: key.actionID, phase: vpn.status(serviceID: key.serviceID).phase)
        }))
    }

    private func run(_ action: MacAction, requestID: UUID) {
        switch action.kind {
        case let .shortcut(name):
            runner.run(shortcutNamed: name) { [send] outcome in
                send(.actionResult(requestID: requestID, outcome: outcome))
            }
        case let .vpn(serviceID):
            let status = vpn.status(serviceID: serviceID)
            guard let command = status.command else {
                let message = status == .unavailable ? VPNCommand.unavailableMessage : VPNCommand.busyMessage
                send(.actionResult(requestID: requestID, outcome: .failure(message)))
                return
            }
            vpn.perform(command, serviceID: serviceID) { [send] outcome in
                send(.actionResult(requestID: requestID, outcome: outcome))
            }
        }
    }
}
