import dnssd
import Foundation
import Network

struct DiscoveredMac: Identifiable, Hashable {
    let endpoint: NWEndpoint
    let id: String
    let name: String
}

/// iPad Bonjour browser and dual-channel client adapter.
final class iPadNetworkClient: @unchecked Sendable {
    var onServicesChanged: (@Sendable ([DiscoveredMac]) -> Void)?
    var onBrowserStateChanged: (@Sendable (DiscoveryStatus.Browser) -> Void)?
    var onStateChanged: (@Sendable (Bool, String?) -> Void)?
    var onControlPacket: (@Sendable (ControlPacket) -> Void)?
    var onVideoPacket: (@Sendable (FramedPacket) -> Void)?
    private let queue = DispatchQueue(label: "Skeldri.network.client")
    private var browser: NWBrowser?
    private var browserGeneration = 0
    private var control: PeerConnection?
    private var video: PeerConnection?
    private var sessionID = UUID()
    private var connectionGenerations = ConnectionGenerationGate()
    /// What the Mac has said on the current connection, so an unexpected end
    /// can be explained. Touched only on `queue`.
    private var endTracker = ConnectionEndTracker()

    func startBrowsing() {
        queue.async { [weak self] in self?.restartBrowser() }
    }

    func refreshBrowsing() { startBrowsing() }

    func connect(to endpoint: NWEndpoint) {
        queue.async { [weak self] in
            guard let self else { return }
            disconnectCurrent(notify: false)
            let generation = connectionGenerations.begin()
            endTracker.reset()
            sessionID = UUID()
            control = makeConnection(endpoint: endpoint, channel: .control, maximum: PacketFramer.controlLimit,
                                     sessionID: sessionID, generation: generation)
            video = makeConnection(endpoint: endpoint, channel: .video, maximum: PacketFramer.videoLimit,
                                   sessionID: sessionID, generation: generation)
        }
    }

    func disconnect() { queue.async { [weak self] in self?.disconnectCurrent(notify: true) } }
    func send(_ packet: ControlPacket) {
        guard let data = try? JSONEncoder().encode(packet) else { return }
        let framed = PacketFramer.frame(type: .control, payload: data)
        queue.async { [weak self] in self?.control?.send(framed) }
    }

    private func makeConnection(endpoint: NWEndpoint, channel: ConnectionChannel, maximum: Int,
                                sessionID: UUID, generation: UInt64) -> PeerConnection {
        let peer = PeerConnection(connection: NWConnection(to: endpoint, using: SkeldriTransport.tcpParameters()),
                                  maximumPayload: maximum)
        peer.onPacket = { [weak self] packet in
            guard let self else { return }
            if packet.type == .control {
                switch ControlPacketDecoding.decode(packet.payload) {
                case let .packet(message):
                    endTracker.received(message)
                    // The video channel carries one control message: the Mac's
                    // refusal of a version it cannot work with. It may close
                    // before the control channel, so its reason counts too.
                    if channel == .control { onControlPacket?(message) }
                    else if case .incompatibleVersion = message { onControlPacket?(message) }
                // A newer Mac may send messages this iPad has never heard of.
                case let .unknown(kind):
                    endTracker.receivedUnknownMessage()
                    SkeldriLogger.network.info("Ignored unknown control message \(kind, privacy: .public)")
                case .malformed: SkeldriLogger.network.error("Ignored a malformed control message")
                }
            }
            if channel == .video { onVideoPacket?(packet) }
        }
        peer.onStopped = { [weak self] reason in
            self?.handleUnexpectedStop(generation: generation, channel: channel, reason: reason)
        }
        peer.start(queue: queue)
        let hello = ControlPacket.hello(version: ProtocolVersion.current, channel: channel, client: "iPad",
                                        sessionID: sessionID, minimumVersion: ProtocolVersion.minimumCompatible,
                                        capabilities: ProtocolCapability.supported)
        if let payload = try? JSONEncoder().encode(hello) { peer.send(PacketFramer.frame(type: .control, payload: payload)) }
        return peer
    }

    private func disconnectCurrent(notify: Bool) {
        connectionGenerations.invalidate()
        let oldControl = control
        let oldVideo = video
        control = nil
        video = nil
        oldControl?.cancel()
        oldVideo?.cancel()
        if notify { onStateChanged?(false, nil) }
    }

    private func handleUnexpectedStop(generation: UInt64, channel: ConnectionChannel, reason: PeerStop) {
        guard connectionGenerations.contains(generation) else { return }
        let explanation = endTracker.explanation(for: reason)
        SkeldriLogger.network.notice(
            "\(String(describing: channel), privacy: .public) channel ended: \(String(describing: reason), privacy: .public), \(String(describing: explanation), privacy: .public)"
        )
        disconnectCurrent(notify: false)
        onStateChanged?(false, explanation.message)
    }

    private func restartBrowser() {
        browserGeneration += 1
        let generation = browserGeneration
        browser?.browseResultsChangedHandler = nil
        browser?.stateUpdateHandler = nil
        browser?.cancel()
        browser = nil
        onServicesChanged?([])

        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_skeldri._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, generation == browserGeneration else { return }
            onServicesChanged?(deduplicatedServices(from: results))
        }
        browser.stateUpdateHandler = { [weak self] state in
            guard let self, generation == browserGeneration else { return }
            switch state {
            case .ready:
                onBrowserStateChanged?(.ready)
            case let .waiting(error):
                // Waiting for a network is normal; waiting because Local Network
                // access is off never ends on its own.
                if Self.isLocalNetworkDenied(error) { onBrowserStateChanged?(.localNetworkDenied) }
            case let .failed(error):
                SkeldriLogger.network.error("Mac search failed: \(error.localizedDescription)")
                onBrowserStateChanged?(Self.isLocalNetworkDenied(error) ? .localNetworkDenied : .unavailable)
            case .setup, .cancelled:
                break
            @unknown default:
                break
            }
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    /// Browsing without Local Network access reports this DNS-SD policy error
    /// (Apple TN3179), including while the permission alert is still showing.
    private static func isLocalNetworkDenied(_ error: NWError) -> Bool {
        if case let .dns(code) = error { return code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) }
        return false
    }

    private func deduplicatedServices(from results: Set<NWBrowser.Result>) -> [DiscoveredMac] {
        var unique: [String: DiscoveredMac] = [:]
        for result in results {
            let endpoint = result.endpoint
            let serviceName: String
            if case let .service(name, _, _, _) = endpoint { serviceName = name }
            else { serviceName = String(describing: endpoint) }

            let stableID: String?
            if case let .bonjour(record) = result.metadata { stableID = record["id"] }
            else { stableID = nil }

            let identity = DiscoveryIdentity.key(stableID: stableID, serviceName: serviceName)
            let candidate = DiscoveredMac(endpoint: endpoint, id: identity, name: serviceName)
            if let current = unique[identity] {
                // Prefer the original name over Bonjour's longer auto-renamed duplicate.
                if candidate.name.count < current.name.count { unique[identity] = candidate }
            } else {
                unique[identity] = candidate
            }
        }
        return unique.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
