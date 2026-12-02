import Foundation

/// Separate iPad screens from wire modes so new screens can use older Mac peers.
enum ExperienceSection: String, CaseIterable, Equatable, Sendable {
    case draw, trackpad, read, shortcuts

    /// Shortcuts keeps the Mac in Draw mode because a 1.0 Mac drops a connection
    /// that sends an unknown mode.
    var wireMode: SkeldriInputMode {
        switch self {
        case .draw, .shortcuts: .drawing
        case .trackpad: .trackpad
        case .read: .lecture
        }
    }

    init(_ mode: SkeldriInputMode) {
        switch mode {
        case .drawing: self = .draw
        case .trackpad: self = .trackpad
        case .lecture: self = .read
        }
    }

    /// Hide Shortcuts until the Mac advertises support for its requests.
    static func available(macCapabilities: Set<ProtocolCapability>) -> [ExperienceSection] {
        let sections: [ExperienceSection] = [.draw, .trackpad, .read]
        return macCapabilities.contains(.shortcuts) ? sections + [.shortcuts] : sections
    }
}

/// Keep transport-driven panel changes deterministic without requiring a UI framework.
struct ShortcutsPanelState: Equatable, Sendable {
    enum Phase<Value: Equatable & Sendable>: Equatable, Sendable {
        case idle
        case loading
        case unavailable
        case loaded(Value)
    }

    enum Event: Sendable {
        case requestedButtons
        case receivedButtons([ActionButton])
        case unavailable(ShortcutsUnavailableReason)
        case requestedApps
        case receivedApps([AppListing])
        case receivedIcons([AppIcon])
        case sent(requestID: UUID, label: String)
        case result(requestID: UUID, outcome: ActionOutcome)
        case reset
    }

    static let turnedOffMessage = "Turn on “Allow Shortcuts from iPad” in Skeldri on your Mac."

    private(set) var buttons: Phase<[ActionButton]> = .idle
    private(set) var apps: Phase<[AppListing]> = .idle
    private(set) var icons: [String: Data] = [:]
    private(set) var status: String?
    private var requestLabels: [UUID: String] = [:]

    mutating func apply(_ event: Event) {
        switch event {
        case .requestedButtons:
            buttons = .loading
        case let .receivedButtons(buttons):
            self.buttons = .loaded(buttons)
        case .unavailable:
            buttons = .unavailable
            apps = .unavailable
            icons.removeAll()
        case .requestedApps:
            apps = .loading
            icons.removeAll()
        case let .receivedApps(apps):
            self.apps = .loaded(apps)
            let bundleIDs = Set(apps.map(\.bundleID))
            icons = icons.filter { bundleIDs.contains($0.key) }
        case let .receivedIcons(receivedIcons):
            guard case let .loaded(apps) = apps else { return }
            let bundleIDs = Set(apps.map(\.bundleID))
            for icon in receivedIcons where bundleIDs.contains(icon.bundleID) {
                icons[icon.bundleID] = icon.png
            }
        case let .sent(requestID, label):
            requestLabels[requestID] = label
            status = "\(label): Starting…"
        case let .result(requestID, outcome):
            // Correlation prevents unknown or already completed requests changing the panel.
            guard let label = requestLabels[requestID] else { return }
            let message: String
            switch outcome {
            case .started:
                message = "Running on the Mac…"
            case .succeeded:
                message = "Done"
            case let .failed(failure):
                message = failure
            case .refused(.featureOff):
                message = "Shortcuts is turned off on the Mac."
            case .refused(.notApproved):
                message = "This iPad is not approved on the Mac."
            case .refused(.unknownAction):
                message = "The Mac no longer has this button. Refresh the list."
            }
            status = "\(label): \(message)"
            if outcome != .started {
                requestLabels.removeValue(forKey: requestID)
            }
        case .reset:
            self = Self()
        }
    }
}
