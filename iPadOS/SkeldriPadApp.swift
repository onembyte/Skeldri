import SwiftUI
import UIKit

@main
struct SkeldriPadApp: App {
    @StateObject private var model = iPadAppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.connected {
                    DrawingScreen(model: model)
                } else {
                    DiscoveryView(model: model)
                }
            }
            .task { model.start() }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    model.disconnect()
                    model.didEnterBackground()
                case .active:
                    model.didBecomeActive()
                default:
                    model.suspendPointerInput()
                }
            }
            .alert("Skeldri", isPresented: $model.showingError) {
                Button("OK") {}
            } message: {
                Text(model.errorMessage ?? "Something went wrong. Try again.")
            }
        }
    }
}

@MainActor
final class iPadAppModel: ObservableObject {
    @Published var macs: [DiscoveredMac] = []
    @Published var connected = false { didSet { UIApplication.shared.isIdleTimerDisabled = connected } }
    @Published var awaitingMacApproval = false
    @Published private(set) var discovery = DiscoveryStatus()
    @Published var errorMessage: String?
    /// What the connected Mac announced it supports; features it lacks stay hidden.
    @Published private(set) var macCapabilities: Set<ProtocolCapability> = []
    private var volumeThrottle = VolumeSendThrottle()
    private var volumeFlush: Task<Void, Never>?
    /// The Shortcuts screen's lists and status line.
    @Published private(set) var shortcutsPanel = ShortcutsPanelState()
    /// Shortcuts is an iPad-only screen over Draw mode, not a mode the Mac knows.
    @Published private(set) var showingShortcuts = false
    @Published var showingError = false
    @Published var style = StrokeStyle.defaultPen
    @Published var mode: DrawingInteractionMode = .draw
    @Published var color = Color.red
    @Published private(set) var quickColors = QuickColorPalette.standard
    /// The slot the colour picker edits. Choosing a colour both draws with it
    /// and reconfigures this slot.
    @Published private(set) var activeQuickColorIndex = 0
    @Published var width = 0.005
    @Published var videoAspectRatio: CGFloat = 16 / 10
    @Published var displays: [DisplayDescriptor] = []
    @Published var selectedDisplayID: UInt32?
    @Published var pendingDisplayID: UInt32?
    @Published var clearsDrawingsWhenSwitchingDisplays = false
    @Published var inputMode: SkeldriInputMode = .drawing
    @Published private(set) var lectureSession = LectureSession()
    @Published var trackpadSensitivity: Double {
        didSet { UserDefaults.standard.set(trackpadSensitivity, forKey: Self.trackpadSensitivityKey) }
    }
    @Published var trackpadSpeed: Double {
        didSet { UserDefaults.standard.set(trackpadSpeed, forKey: Self.trackpadSpeedKey) }
    }
    @Published var trackpadAccelerationEnabled: Bool {
        didSet { UserDefaults.standard.set(trackpadAccelerationEnabled, forKey: Self.trackpadAccelerationKey) }
    }
    let drawingState = DrawingState()
    let decoder = H264Decoder()
    private let network = iPadNetworkClient()
    private var approvalWait = ApprovalWait()
    private var discoveryHelpTimer: Task<Void, Never>?
    /// Set while in the background, where Local Network access may be changed
    /// in Settings; the search restarts on return.
    private var discoveryNeedsRestart = false
    private var trackpadSequence: UInt64 = 0
    private static let trackpadSensitivityKey = "trackpad.sensitivity"
    private static let trackpadSpeedKey = "trackpad.speed"
    private static let trackpadAccelerationKey = "trackpad.acceleration"
    private static let quickColorsKey = "drawing.quickColors"

    init() {
        let defaults = UserDefaults.standard
        trackpadSensitivity = defaults.object(forKey: Self.trackpadSensitivityKey) == nil
            ? 1 : defaults.double(forKey: Self.trackpadSensitivityKey)
        trackpadSpeed = defaults.object(forKey: Self.trackpadSpeedKey) == nil
            ? 1.35 : defaults.double(forKey: Self.trackpadSpeedKey)
        trackpadAccelerationEnabled = defaults.object(forKey: Self.trackpadAccelerationKey) == nil
            ? true : defaults.bool(forKey: Self.trackpadAccelerationKey)
        if let stored = defaults.data(forKey: Self.quickColorsKey),
           let restored = try? JSONDecoder().decode(QuickColorPalette.self, from: stored) {
            quickColors = restored
        }
        color = Self.swiftUIColor(quickColors.color(at: activeQuickColorIndex))
        style = StrokeStyle(
            tool: style.tool,
            red: quickColors.color(at: activeQuickColorIndex)?.red ?? style.red,
            green: quickColors.color(at: activeQuickColorIndex)?.green ?? style.green,
            blue: quickColors.color(at: activeQuickColorIndex)?.blue ?? style.blue,
            alpha: style.alpha,
            normalizedWidth: style.normalizedWidth
        )
        network.onServicesChanged = { [weak self] values in Task { @MainActor in
            self?.macs = values
            self?.discovery.macsChanged(count: values.count)
        } }
        network.onBrowserStateChanged = { [weak self] browser in Task { @MainActor in
            self?.discovery.browserChanged(to: browser)
        } }
        network.onStateChanged = { [weak self] value, error in Task { @MainActor in
            guard let self else { return }
            self.connected = value
            if !value {
                if self.lectureSession.state != .inactive {
                    self.lectureSession.apply(.disconnected)
                }
                self.inputMode = .drawing
                self.endApprovalWait()
                self.decoder.reset()
                self.showingShortcuts = false
                self.shortcutsPanel.apply(.reset)
            }
            if let error { self.errorMessage = error; self.showingError = true }
        } }
        network.onControlPacket = { [weak self] packet in Task { @MainActor in self?.apply(packet) } }
        decoder.onFrameConsumed = { [weak network] receipt in
            network?.send(.videoAcknowledgement(
                streamID: receipt.streamID,
                sequence: receipt.sequence,
                requiresKeyframe: receipt.requiresKeyframe
            ))
        }
        network.onVideoPacket = { [weak self] packet in
            guard let self else { return }
            if packet.type == .videoConfiguration, let configuration = try? JSONDecoder().decode(VideoConfiguration.self, from: packet.payload) { decoder.configure(configuration) }
            if packet.type == .videoFrame { decoder.decode(payload: packet.payload) }
        }
    }
    func start() { beginDiscovery() }
    func refreshDiscovery() { beginDiscovery() }

    func didEnterBackground() { discoveryNeedsRestart = true }

    func didBecomeActive() {
        guard discoveryNeedsRestart else { return }
        discoveryNeedsRestart = false
        if !connected { refreshDiscovery() }
    }

    /// Starts a clean search and, if nothing turns up, adds help after a delay.
    private func beginDiscovery() {
        discovery.restart()
        discoveryHelpTimer?.cancel()
        discoveryHelpTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(DiscoveryStatus.helpDelaySeconds))
            guard !Task.isCancelled else { return }
            self?.discovery.helpDelayElapsed()
        }
        network.startBrowsing()
    }

    func connect(_ mac: DiscoveredMac) {
        beginApprovalWait()
        network.connect(to: mac.endpoint)
    }

    /// The person gave up waiting for the Mac's answer.
    func cancelConnectionRequest() {
        endApprovalWait()
        network.disconnect()
    }

    private func beginApprovalWait() {
        let attempt = approvalWait.begin()
        awaitingMacApproval = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(ApprovalWait.timeout))
            self?.approvalTimedOut(attempt)
        }
    }

    private func endApprovalWait() {
        approvalWait.end()
        awaitingMacApproval = false
    }

    private func approvalTimedOut(_ attempt: UInt64) {
        guard approvalWait.timeoutFired(for: attempt) else { return }
        awaitingMacApproval = false
        network.disconnect()
        errorMessage = "Your Mac didn't respond. Make sure Skeldri is open on the Mac and both devices are on the same Wi\u{2011}Fi network, then try again."
        showingError = true
    }
    func disconnect() {
        sendTrackpadReset()
        if inputMode == .lecture { network.send(.leaveLectureMode) }
        network.send(.inputMode(.drawing))
        network.disconnect()
        decoder.reset()
        inputMode = .drawing
        lectureSession.apply(.leave)
        endApprovalWait()
        macCapabilities = []
        showingShortcuts = false
        shortcutsPanel.apply(.reset)
    }

    // MARK: Sections and Shortcuts

    var section: ExperienceSection { showingShortcuts ? .shortcuts : ExperienceSection(inputMode) }
    var availableSections: [ExperienceSection] { ExperienceSection.available(macCapabilities: macCapabilities) }

    /// Shortcuts puts the Mac in Draw mode: that leaves Read, where the Mac
    /// refuses actions, and Trackpad, whose touches the screen would hide.
    func selectSection(_ section: ExperienceSection) {
        if section == .shortcuts {
            guard macCapabilities.contains(.shortcuts) else { return }
            setInputMode(.drawing)
            showingShortcuts = true
            requestShortcuts()
        } else {
            showingShortcuts = false
            setInputMode(section.wireMode)
        }
    }

    func requestShortcuts() {
        shortcutsPanel.apply(.requestedButtons)
        network.send(.requestShortcuts)
    }

    func requestApps() {
        shortcutsPanel.apply(.requestedApps)
        network.send(.requestApps)
    }

    func runShortcut(_ button: ActionButton) {
        let requestID = UUID()
        shortcutsPanel.apply(.sent(requestID: requestID, key: .action(button.id), label: button.title))
        network.send(.runAction(id: button.id, requestID: requestID))
    }

    func openApp(_ app: AppListing) {
        let requestID = UUID()
        // The picker closes on a tap, so the Apps key flashes the result.
        shortcutsPanel.apply(.sent(requestID: requestID, key: .apps, label: app.name))
        network.send(.openApp(bundleID: app.bundleID, requestID: requestID))
    }

    /// Ends a key's flash once the screen has shown it.
    func feedbackShown(_ key: ShortcutKey) {
        shortcutsPanel.apply(.feedbackShown(key))
    }

    /// Stops a key looking busy when its result never arrived.
    func feedbackTimedOut(_ key: ShortcutKey) {
        shortcutsPanel.apply(.feedbackTimedOut(key))
    }

    /// Whether the Mac can take volume changes; older Macs cannot.
    var macSupportsVolume: Bool { macCapabilities.contains(.volume) }

    /// A slider move: sent at once or held, so a drag cannot flood the link.
    func volumeSliderMoved(to level: Float) {
        guard macSupportsVolume else { return }
        if let due = volumeThrottle.offer(level, at: ProcessInfo.processInfo.systemUptime) {
            network.send(.setVolume(level: due))
        }
        // A finger that stops moving still gets its last position sent.
        volumeFlush?.cancel()
        volumeFlush = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard let self, !Task.isCancelled,
                  let due = self.volumeThrottle.pendingDue(at: ProcessInfo.processInfo.systemUptime) else { return }
            self.network.send(.setVolume(level: due))
        }
    }

    /// The finger lifted: send where it stopped.
    func volumeSliderReleased() {
        volumeFlush?.cancel()
        if let last = volumeThrottle.finish() { network.send(.setVolume(level: last)) }
    }

    func setMacMuted(_ muted: Bool) {
        guard macSupportsVolume else { return }
        network.send(.setMuted(muted))
    }
    func setInputMode(_ newMode: SkeldriInputMode) {
        guard newMode != inputMode else { return }
        let transition = ExperienceModeTransition(from: inputMode, to: newMode)
        if transition.mustResetTrackpad { sendTrackpadReset() }
        if inputMode == .lecture {
            network.send(.leaveLectureMode)
            lectureSession.apply(.leave)
        }

        inputMode = newMode
        network.send(.inputMode(newMode))
        if newMode == .lecture {
            beginLectureSourceSelection()
        }
    }
    func requestLectureSourceSelection() {
        guard inputMode == .lecture else { return }
        beginLectureSourceSelection()
    }
    func suspendPointerInput() {
        guard inputMode == .trackpad else { return }
        sendTrackpadReset()
    }
    func sendTrackpadMove(deltaX: CGFloat, deltaY: CGFloat) {
        sendTrackpad(.move(sequence: nextTrackpadSequence(), deltaX: Float(deltaX), deltaY: Float(deltaY)))
    }
    func sendTrackpadScroll(deltaX: CGFloat, deltaY: CGFloat) {
        sendTrackpad(.scroll(sequence: nextTrackpadSequence(), deltaX: Float(deltaX), deltaY: Float(deltaY)))
    }
    func sendTrackpadMagnify(delta: CGFloat) {
        sendTrackpad(.magnify(sequence: nextTrackpadSequence(), delta: Float(delta)))
    }
    func sendTrackpadButton(_ button: TrackpadButton, isDown: Bool, clickCount: Int) {
        sendTrackpad(.button(sequence: nextTrackpadSequence(), button: button, isDown: isDown, clickCount: clickCount))
    }
    var trackpadMotionSettings: TrackpadMotionSettings {
        TrackpadMotionSettings(
            sensitivity: CGFloat(trackpadSensitivity),
            speed: CGFloat(trackpadSpeed),
            accelerationEnabled: trackpadAccelerationEnabled
        )
    }
    func choosePen() { mode = .draw; style = StrokeStyle(tool: .pen, red: style.red, green: style.green, blue: style.blue, alpha: 1, normalizedWidth: Float(width)) }
    func chooseHighlighter() { mode = .draw; style = StrokeStyle(tool: .highlighter, red: style.red, green: style.green, blue: style.blue, alpha: 0.3, normalizedWidth: Float(max(width, 0.015))) }
    func updateColor(_ color: Color) {
        let resolved = UIColor(color)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        style = StrokeStyle(tool: style.tool, red: Float(r), green: Float(g), blue: Float(b),
                            alpha: style.alpha, normalizedWidth: style.normalizedWidth)
        // The picker is also the editor for the selected quick slot.
        quickColors.update(QuickColor(red: Float(r), green: Float(g), blue: Float(b)),
                           at: activeQuickColorIndex)
        persistQuickColors()
    }

    func selectQuickColor(at index: Int) {
        guard let slot = quickColors.color(at: index) else { return }
        activeQuickColorIndex = index
        color = Self.swiftUIColor(slot)
        style = StrokeStyle(tool: style.tool, red: slot.red, green: slot.green, blue: slot.blue,
                            alpha: style.alpha, normalizedWidth: style.normalizedWidth)
    }

    private func persistQuickColors() {
        guard let data = try? JSONEncoder().encode(quickColors) else { return }
        UserDefaults.standard.set(data, forKey: Self.quickColorsKey)
    }

    static func swiftUIColor(_ quickColor: QuickColor?) -> Color {
        guard let quickColor else { return .red }
        return Color(red: Double(quickColor.red), green: Double(quickColor.green),
                     blue: Double(quickColor.blue))
    }
    func updateWidth(_ width: Double) { style = StrokeStyle(tool: style.tool, red: style.red, green: style.green, blue: style.blue, alpha: style.alpha, normalizedWidth: Float(width)) }
    func handleLocal(_ packet: ControlPacket) { apply(packet); network.send(packet) }
    func undo() { if let id = drawingState.undo() { network.send(.deleteStrokes(ids: [id])) } }
    func clear() { drawingState.clear(); network.send(.clear) }
    func selectDisplay(_ id: UInt32) {
        guard selectedDisplayID != id, pendingDisplayID != id else { return }
        if clearsDrawingsWhenSwitchingDisplays { clear() }
        pendingDisplayID = id
        network.send(.selectDisplay(id: id))
    }
    private func sendTrackpadReset() {
        sendTrackpad(.reset(sequence: nextTrackpadSequence()))
    }
    private func sendTrackpad(_ event: TrackpadEvent) {
        if inputMode != .trackpad {
            guard case .reset = event else { return }
        }
        network.send(.trackpad(event))
    }
    private func nextTrackpadSequence() -> UInt64 {
        defer { trackpadSequence &+= 1 }
        return trackpadSequence
    }
    private func apply(_ packet: ControlPacket) {
        switch packet {
        case .authorizationRequired:
            if !approvalWait.isWaiting { beginApprovalWait() }
        case let .authorizationResult(approved):
            endApprovalWait()
            if approved {
                connected = true
            } else {
                network.disconnect()
                errorMessage = "The connection was not allowed on the Mac."
                showingError = true
            }
        case let .strokeBegin(id, style, point): drawingState.begin(id:id, style:style, point:point)
        case let .strokePoints(id, points): drawingState.append(id:id, points:points)
        case let .strokeEnd(id): drawingState.finish(id:id)
        case let .deleteStrokes(ids): drawingState.delete(ids:ids)
        case .clear: drawingState.clear()
        case let .canvasSnapshot(value): drawingState.replace(with:value)
        case let .displays(values): displays = values
        case let .display(display):
            // Read mode owns the viewport; a display announcement must not reset
            // its decoder or aspect ratio underneath the reader.
            guard inputMode != .lecture else { break }
            // Only a real switch invalidates decoder state. Resetting when the
            // iPad merely learns its first display races the video channel:
            // control packets hop to the main actor while video configuration
            // is applied synchronously, so this reset could land after the
            // decoder was configured and leave it with no format at all.
            if let current = selectedDisplayID, current != display.id { decoder.reset() }
            selectedDisplayID = display.id
            if pendingDisplayID == display.id { pendingDisplayID = nil }
            videoAspectRatio = CGFloat(display.aspectRatio)
        case let .lectureSourceSelected(source, generation):
            if lectureSession.apply(.sourceSelected(source, generation: generation)) {
                decoder.reset()
                videoAspectRatio = CGFloat(source.aspectRatio)
            }
        case let .lectureSourceUnavailable(reason, generation):
            lectureSession.apply(.sourceUnavailable(reason, generation: generation))
        case let .serverHello(_, _, capabilities):
            macCapabilities = capabilities
        case let .shortcutsCatalog(buttons): shortcutsPanel.apply(.receivedButtons(buttons))
        case let .shortcutsUnavailable(reason): shortcutsPanel.apply(.unavailable(reason))
        case let .appsCatalog(apps): shortcutsPanel.apply(.receivedApps(apps))
        case let .appIcons(icons): shortcutsPanel.apply(.receivedIcons(icons))
        case let .actionResult(requestID, outcome): shortcutsPanel.apply(.result(requestID: requestID, outcome: outcome))
        case let .toggleStates(states): shortcutsPanel.apply(.receivedToggleStates(states))
        case let .volumeState(volume): shortcutsPanel.apply(.receivedVolume(volume))
        case let .incompatibleVersion(expected, minimumVersion):
            SkeldriLogger.network.error("Mac speaks protocol \(expected); this iPad speaks \(ProtocolVersion.current)")
            let compatibility = ProtocolCompatibility.evaluate(
                localVersion: ProtocolVersion.current, localMinimum: ProtocolVersion.minimumCompatible,
                peerVersion: expected, peerMinimum: minimumVersion
            )
            switch VersionMismatchAdvice(compatibility) {
            case .updateOtherDevice?:
                errorMessage = "This Mac has an older version of Skeldri. Update Skeldri on the Mac, then try again."
            case .updateThisDevice?:
                errorMessage = "This Mac has a newer version of Skeldri. Update Skeldri on this iPad, then try again."
            case nil:
                errorMessage = "Skeldri on this Mac and this iPad can't work together. Update both, then try again."
            }
            showingError = true
        default: break
        }
    }
    private func beginLectureSourceSelection() {
        let requestID = UUID()
        lectureSession.apply(.enter(requestID: requestID))
        network.send(.requestLectureSourceSelection(requestID: requestID))
    }
}
