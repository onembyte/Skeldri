import Foundation
import Network

/// Bonjour TCP server that classifies each connection using its first hello packet.
final class MacNetworkServer: @unchecked Sendable {
    var onConnectionChanged: (@Sendable (Bool) -> Void)?
    var onControlPacket: (@Sendable (ControlPacket) -> Void)?
    var onVideoChannelChanged: (@Sendable (Bool) -> Void)?
    var onVideoRecoveryRequested: (@Sendable () -> Void)?
    var onInputModeChanged: (@Sendable (SkeldriInputMode) -> Void)?
    var onTrackpadEvent: (@Sendable (TrackpadEvent) -> Void)?
    var onAuthorizationChanged: (@Sendable (Bool) -> Void)?
    var onListenerStateChanged: (@Sendable (Bool, String?) -> Void)?
    private let queue = DispatchQueue(label: "Skeldri.network.server")
    private var listener: NWListener?
    /// Connections must be retained while waiting for their first hello packet.
    /// The channel-specific properties take ownership after classification.
    private var pendingPeers: [ObjectIdentifier: PeerConnection] = [:]
    private var control: PeerConnection?
    private var video: PeerConnection?
    private var controlSessionID: UUID?
    private var videoSessionID: UUID?
    private var authorized = false
    private var authorizationGeneration = 0
    /// The experience the peer last declared. Read mode is enforced here, not
    /// only in the iPad's presentation layer.
    private var peerInputMode: SkeldriInputMode = .drawing
    private let videoFlowLock = NSLock()
    private var videoSendWindow = VideoSendWindow(maximumOutstandingFrames: 2)
    private var videoConfigurationGate = VideoConfigurationGate()
    private let serviceID: String
    /// What the connected iPad announced it supports; empty for builds before
    /// protocol 8.
    private(set) var peerCapabilities: Set<ProtocolCapability> = []

    init(defaults: UserDefaults = .standard) {
        let key = "SkeldriBonjourServiceID"
        if let existing = defaults.string(forKey: key) {
            serviceID = existing
        } else {
            let created = UUID().uuidString
            defaults.set(created, forKey: key)
            serviceID = created
        }
    }

    func start() throws {
        // Accepted connections inherit these, so a peer that disappears without
        // closing is eventually reaped instead of held as a live session.
        let listener = try NWListener(using: SkeldriTransport.tcpParameters())
        // "min" lets a future iPad tell before connecting whether this Mac is too old for it.
        let record = NWTXTRecord(["id": serviceID, "protocol": String(ProtocolVersion.current),
                                  "min": String(ProtocolVersion.minimumCompatible)])
        listener.service = NWListener.Service(
            // nil lets Bonjour use the computer name. Host.current() resolved
            // every address synchronously and could stall the main thread at launch.
            name: nil,
            type: "_skeldri._tcp",
            txtRecord: record
        )
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.onListenerStateChanged?(true, nil)
            case let .failed(error):
                SkeldriLogger.network.error("Listener failed: \(error.localizedDescription)")
                self?.onListenerStateChanged?(false, error.localizedDescription)
            case .cancelled:
                self?.onListenerStateChanged?(false, nil)
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        self.listener = listener
        listener.start(queue: queue)
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            pendingPeers.values.forEach { $0.cancel() }
            pendingPeers.removeAll()
            control?.cancel()
            video?.cancel()
            listener?.cancel()
        }
    }

    func sendControl(_ packet: ControlPacket) {
        guard authorized else { return }
        guard let data = try? JSONEncoder().encode(packet) else { return }
        control?.send(PacketFramer.frame(type: .control, payload: data))
    }

    /// Resolves the visible Mac-side consent prompt. Until approval, the server
    /// suppresses every control mutation and all screen data.
    func authorizeCurrentClient(_ approved: Bool) {
        queue.async { [weak self] in
            guard let self, let control, controlSessionID != nil else { return }
            authorizationGeneration += 1
            authorized = approved
            if approved {
                send(.authorizationResult(approved: true), to: control)
                onAuthorizationChanged?(true)
            } else {
                onAuthorizationChanged?(false)
                disconnectCurrentClient(farewell: .authorizationResult(approved: false))
            }
        }
    }

    func disconnectClient() {
        queue.async { [weak self] in self?.disconnectCurrentClient() }
    }

    func sendVideoConfiguration(_ configuration: VideoConfiguration) {
        guard SessionAuthorizationPolicy.mayTransmit(
            authorized: authorized, controlSessionID: controlSessionID, videoSessionID: videoSessionID
        ) else { return }
        guard let data = try? JSONEncoder().encode(configuration) else { return }
        let shouldSend = videoFlowLock.withLock {
            guard videoConfigurationGate.shouldSend(streamID: configuration.streamID) else { return false }
            videoSendWindow.begin(streamID: configuration.streamID)
            return true
        }
        guard shouldSend else { return }
        video?.send(PacketFramer.frame(type: .videoConfiguration, payload: data))
    }

    /// Returns false when the end-to-end acknowledgement window is full. The
    /// encoder uses that signal to force an independently decodable next frame.
    func sendVideoFrame(_ accessUnit: Data, header: VideoFrameHeader) -> Bool {
        guard SessionAuthorizationPolicy.mayTransmit(
            authorized: authorized, controlSessionID: controlSessionID, videoSessionID: videoSessionID
        ), let video,
              videoFlowLock.withLock({ videoSendWindow.reserve(streamID: header.streamID, sequence: header.sequence) }),
              let data = try? VideoEnvelope.encode(header: header, accessUnit: accessUnit) else { return false }
        video.send(PacketFramer.frame(type: .videoFrame, payload: data))
        return true
    }

    func acknowledgeVideoFrame(streamID: UUID, through sequence: UInt64) {
        videoFlowLock.withLock { videoSendWindow.acknowledge(streamID: streamID, through: sequence) }
    }

    private func accept(_ connection: NWConnection) {
        guard pendingPeers.count < 8 else {
            connection.cancel()
            SkeldriLogger.network.warning("Rejected excess unclassified connection")
            return
        }
        let peer = PeerConnection(connection: connection, maximumPayload: PacketFramer.controlLimit)
        let identifier = ObjectIdentifier(peer)
        pendingPeers[identifier] = peer
        peer.onPacket = { [weak self, weak peer] packet in self?.classifyOrHandle(peer: peer, packet: packet) }
        peer.onStopped = { [weak self, weak peer] reason in
            guard let self, let peer else { return }
            self.pendingPeers.removeValue(forKey: ObjectIdentifier(peer))
            if self.control === peer {
                SkeldriLogger.network.notice("Control channel ended: \(String(describing: reason), privacy: .public)")
                self.control = nil
                self.authorized = false
                self.controlSessionID = nil
                self.authorizationGeneration += 1
                self.video?.cancel()
                self.peerInputMode = .drawing
                self.onInputModeChanged?(.drawing)
                self.onAuthorizationChanged?(false)
                self.onConnectionChanged?(false)
            }
            if self.video === peer {
                self.video = nil
                self.videoSessionID = nil
                self.videoFlowLock.withLock {
                    self.videoSendWindow.reset()
                    self.videoConfigurationGate.reset()
                }
                self.onVideoChannelChanged?(false)
            }
        }
        peer.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 10) { [weak self, weak peer] in
            guard let self, let peer,
                  pendingPeers[identifier] === peer else { return }
            pendingPeers.removeValue(forKey: identifier)
            peer.cancel()
        }
    }

    private func classifyOrHandle(peer: PeerConnection?, packet: FramedPacket) {
        guard let peer, packet.type == .control else { peer?.cancel(); return }
        let message: ControlPacket
        switch ControlPacketDecoding.decode(packet.payload) {
        case let .packet(decoded):
            message = decoded
        case let .unknown(kind):
            // A newer iPad may send messages this Mac has never heard of.
            // Ignoring them keeps the session; it changes nothing here.
            SkeldriLogger.network.info("Ignored unknown control message \(kind, privacy: .public)")
            return
        case .malformed:
            peer.cancel()
            return
        }
        if case let .hello(version, channel, _, sessionID, minimumVersion, capabilities) = message {
            let compatibility = ProtocolCompatibility.evaluate(
                localVersion: ProtocolVersion.current, localMinimum: ProtocolVersion.minimumCompatible,
                peerVersion: version, peerMinimum: minimumVersion
            )
            guard case .compatible = compatibility else {
                SkeldriLogger.network.notice("Turned away an iPad speaking protocol \(version, privacy: .public)")
                // The iPad must read why before the connection closes, or it
                // can only guess at a network problem.
                sendFinal(.incompatibleVersion(expected: ProtocolVersion.current,
                                               minimumVersion: ProtocolVersion.minimumCompatible), to: peer)
                return
            }
            switch channel {
            case .control:
                control?.cancel()
                // A new session must re-earn approval, and the application
                // layer has to hear the revocation. Clearing `authorized`
                // silently leaves the Mac believing the previous session is
                // still approved: it shows a connected state, suppresses the
                // approval prompt, and meanwhile refuses to serve the peer
                // that is actually waiting for it.
                revokeAuthorization()
                peerInputMode = .drawing
                controlSessionID = sessionID
                if let videoSessionID, videoSessionID != sessionID {
                    video?.cancel()
                    video = nil
                    self.videoSessionID = nil
                }
                control = peer
                pendingPeers.removeValue(forKey: ObjectIdentifier(peer))
                SkeldriLogger.network.info("Control channel connected")
                onConnectionChanged?(true)
                peerCapabilities = capabilities ?? []
                onControlPacket?(message)
                send(.serverHello(version: ProtocolVersion.current,
                                  minimumVersion: ProtocolVersion.minimumCompatible,
                                  capabilities: ProtocolCapability.supported), to: peer)
                send(.authorizationRequired, to: peer)
                beginAuthorizationTimeout(for: sessionID)
            case .video:
                guard SessionAuthorizationPolicy.acceptsVideo(
                    sessionID: sessionID, controlSessionID: controlSessionID
                ) else { peer.cancel(); return }
                video?.cancel()
                video = peer
                videoSessionID = sessionID
                videoFlowLock.withLock {
                    videoSendWindow.reset()
                    videoConfigurationGate.reset()
                }
                pendingPeers.removeValue(forKey: ObjectIdentifier(peer))
                SkeldriLogger.network.info("Video channel connected")
                onVideoChannelChanged?(true)
            }
        } else if peer === control, authorized {
            guard LectureInputPolicy.allows(message, whileIn: peerInputMode) else {
                SkeldriLogger.network.warning("Rejected a mutating packet while the peer is in Read mode")
                return
            }
            if case let .videoAcknowledgement(streamID, sequence, requiresKeyframe) = message {
                acknowledgeVideoFrame(streamID: streamID, through: sequence)
                if requiresKeyframe {
                    // A keyframe alone cannot revive a peer that lost its
                    // format description, and the gate otherwise suppresses
                    // SPS/PPS for the rest of this encoder generation. Reopen
                    // it so the forced keyframe is preceded by the format.
                    videoFlowLock.withLock { videoConfigurationGate.reset() }
                    onVideoRecoveryRequested?()
                }
            } else if case let .inputMode(mode) = message {
                peerInputMode = mode
                onInputModeChanged?(mode)
            } else if case let .trackpad(event) = message {
                onTrackpadEvent?(event)
            } else {
                onControlPacket?(message)
            }
        }
    }

    /// Revokes approval and tells the application layer. Never clear
    /// `authorized` without going through here: a silent revocation
    /// desynchronizes the Mac's view of the session from the server's.
    private func revokeAuthorization() {
        authorized = false
        onAuthorizationChanged?(false)
    }

    private func send(_ packet: ControlPacket, to peer: PeerConnection) {
        if let data = try? JSONEncoder().encode(packet) { peer.send(PacketFramer.frame(type: .control, payload: data)) }
    }

    /// Sends `packet` as the peer's last message, then closes the connection
    /// once the peer has read it. See `PeerConnection.sendFinal(_:)`.
    private func sendFinal(_ packet: ControlPacket, to peer: PeerConnection) {
        guard let data = try? JSONEncoder().encode(packet) else { peer.cancel(); return }
        peer.sendFinal(PacketFramer.frame(type: .control, payload: data))
    }

    private func beginAuthorizationTimeout(for sessionID: UUID) {
        authorizationGeneration += 1
        let generation = authorizationGeneration
        queue.asyncAfter(deadline: .now() + ApprovalWait.macDecisionTimeout) { [weak self] in
            guard let self, generation == authorizationGeneration,
                  controlSessionID == sessionID, !authorized else { return }
            disconnectCurrentClient(farewell: .authorizationResult(approved: false))
        }
    }

    /// Ends the current session. A `farewell` is delivered to the iPad before
    /// its control connection closes, so it can say why.
    private func disconnectCurrentClient(farewell: ControlPacket? = nil) {
        let hadControl = control != nil
        let hadVideo = video != nil
        let oldControl = control
        let oldVideo = video
        authorizationGeneration += 1
        authorized = false
        peerInputMode = .drawing
        controlSessionID = nil
        videoSessionID = nil
        control = nil
        video = nil
        videoFlowLock.withLock {
            videoSendWindow.reset()
            videoConfigurationGate.reset()
        }
        if let oldControl, let farewell { sendFinal(farewell, to: oldControl) } else { oldControl?.cancel() }
        oldVideo?.cancel()
        onInputModeChanged?(.drawing)
        if hadControl {
            onAuthorizationChanged?(false)
            onConnectionChanged?(false)
        }
        if hadVideo { onVideoChannelChanged?(false) }
    }
}
