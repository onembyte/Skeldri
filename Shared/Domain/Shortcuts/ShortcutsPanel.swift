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

/// Identify a panel key so correlated results can flash the control that was pressed.
enum ShortcutKey: Hashable, Sendable {
    /// App launches share the built-in Apps key for feedback.
    case apps
    /// Owner-defined keys retain their offered action identity.
    case action(UUID)
}

/// Keys show progress and terminal feedback without adding a visible status line.
enum KeyFeedback: Equatable, Sendable {
    /// Keep progress visible until the Mac reports a terminal outcome.
    case working
    /// A successful result flashes before returning to the key's normal appearance.
    case succeeded
    /// Failures and refusals share a flash while VoiceOver explains the reason.
    case failed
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
        /// Associate progress and announcements with the key the user pressed.
        case sent(requestID: UUID, key: ShortcutKey, label: String)
        case result(requestID: UUID, outcome: ActionOutcome)
        /// Let the view finish a terminal flash without clearing active work.
        case feedbackShown(ShortcutKey)
        /// End a wait whose result never came; a result that comes later still flashes.
        case feedbackTimedOut(ShortcutKey)
        /// Replace switch readings so removed VPN keys cannot stay lit.
        case receivedToggleStates([ToggleState])
        /// Follow the authoritative output reading pushed by the Mac.
        case receivedVolume(VolumeState)
        case reset
    }

    static let turnedOffMessage = "Turn on “Allow Shortcuts from iPad” in Skeldri on your Mac."

    /// How long a key shows its result (Franco, 2026-12-04: "3 seconds only").
    static let resultDisplaySeconds: Double = 3
    /// How long a key waits for a result before it stops looking busy; longer
    /// than the Mac's 30-second VPN timeout, so a slow VPN still reports.
    static let workingTimeoutSeconds: Double = 35

    private(set) var buttons: Phase<[ActionButton]> = .idle
    private(set) var apps: Phase<[AppListing]> = .idle
    private(set) var icons: [String: Data] = [:]
    /// VoiceOver retains the outcome wording when the panel has no visible text.
    private(set) var announcement: String?
    /// Per-key feedback lets the view flash the result beside the user's gesture.
    private(set) var feedback: [ShortcutKey: KeyFeedback] = [:]
    /// Persistent VPN lighting is independent of an individual request's flash.
    private(set) var toggles: [UUID: ToggleState.Phase] = [:]
    /// No volume is shown until the Mac supplies its current output capabilities.
    private(set) var volume: VolumeState?

    /// Keep a request's key and spoken label together until its final result.
    private struct PendingRequest: Equatable, Sendable {
        let key: ShortcutKey
        let label: String
    }

    private var requests: [UUID: PendingRequest] = [:]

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
            toggles.removeAll()
            volume = nil
            feedback.removeAll()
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
        case let .sent(requestID, key, label):
            requests[requestID] = PendingRequest(key: key, label: label)
            feedback[key] = .working
            announcement = "\(label): Starting…"
        case let .result(requestID, outcome):
            // Correlation prevents unknown or already completed requests changing the panel.
            guard let request = requests[requestID] else { return }
            let message: String
            switch outcome {
            case .started:
                feedback[request.key] = .working
                message = "Running on the Mac…"
            case .succeeded:
                feedback[request.key] = .succeeded
                message = "Done"
            case let .failed(failure):
                feedback[request.key] = .failed
                message = failure
            case .refused(.featureOff):
                feedback[request.key] = .failed
                message = "Shortcuts is turned off on the Mac."
            case .refused(.notApproved):
                feedback[request.key] = .failed
                message = "This iPad is not approved on the Mac."
            case .refused(.unknownAction):
                feedback[request.key] = .failed
                message = "The Mac no longer has this key."
            }
            announcement = "\(request.label): \(message)"
            if outcome != .started {
                requests.removeValue(forKey: requestID)
            }
        case let .feedbackShown(key):
            if feedback[key] == .succeeded || feedback[key] == .failed {
                feedback.removeValue(forKey: key)
            }
        case let .feedbackTimedOut(key):
            if feedback[key] == .working {
                feedback.removeValue(forKey: key)
            }
        case let .receivedToggleStates(states):
            toggles = states.reduce(into: [:]) { $0[$1.actionID] = $1.phase }
        case let .receivedVolume(volume):
            self.volume = volume
        case .reset:
            self = Self()
        }
    }
}
