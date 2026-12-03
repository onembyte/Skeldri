import Foundation
import Network

/// Shared transport configuration for both Skeldri peers.
///
/// A device that vanishes without closing its socket — an iPad powered off, a
/// device carried off the network — leaves a half-open connection that never
/// reports `.failed` or `.cancelled`. Nothing in Skeldri sends periodic
/// traffic on an idle session, so without keepalive the Mac holds that dead
/// session indefinitely and keeps presenting it as a live, authorized peer.
enum SkeldriTransport {
    /// Idle time before probing, then the spacing and number of probes. A dead
    /// peer is detected in roughly 25 seconds, fast enough that the owner is
    /// not left looking at a phantom connection, slow enough that a brief Wi-Fi
    /// stall does not drop a working session.
    static let keepaliveIdleSeconds = 10
    static let keepaliveIntervalSeconds = 5
    static let keepaliveProbeCount = 3

    static func tcpParameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        if let tcp = parameters.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = keepaliveIdleSeconds
            tcp.keepaliveInterval = keepaliveIntervalSeconds
            tcp.keepaliveCount = keepaliveProbeCount
        }
        return parameters
    }
}

/// How a connection ended, as far as this side can tell.
enum PeerStop: Equatable, Sendable {
    /// The other side closed its end in an orderly way: an app that quit, or
    /// one that hung up on purpose.
    case closedByPeer
    /// The network failed underneath: reset, unreachable or timed out.
    case failed
    /// This side cancelled the connection.
    case cancelledLocally
}

/// Reusable framed TCP receive loop with one serial ownership queue.
final class PeerConnection: @unchecked Sendable {
    /// How long a connection that sent its final message waits for the other
    /// side to read it and hang up before closing it anyway.
    static let finalMessageGrace: DispatchTimeInterval = .seconds(2)

    var onPacket: (@Sendable (FramedPacket) -> Void)?
    var onStopped: (@Sendable (PeerStop) -> Void)?
    private let connection: NWConnection
    private var framer: PacketFramer
    private let stopGate = OneShotGate()
    /// Set once the final message is on its way; touched only on the
    /// connection's queue, like the receive loop that reads it.
    private var isClosing = false

    init(connection: NWConnection, maximumPayload: Int) { self.connection = connection; framer = PacketFramer(maximumPayloadLength: maximumPayload) }

    func start(queue: DispatchQueue) {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.receive()
            case let .failed(error):
                SkeldriLogger.network.error("Connection failed: \(error.localizedDescription, privacy: .public)")
                self?.finish(.failed)
            case .cancelled: self?.finish(.cancelledLocally)
            default: break
            }
        }
        connection.start(queue: queue)
    }

    func send(_ data: Data) {
        connection.send(content: data, completion: .contentProcessed { [weak self] error in
            guard let error else { return }
            SkeldriLogger.network.error("Send failed: \(error.localizedDescription, privacy: .public)")
            self?.cancel()
            self?.finish(.failed)
        })
    }

    /// Sends `data` as the last thing on this connection and closes it once
    /// the other side has had the chance to read it.
    ///
    /// `cancel()` straight after `send(_:)` discards the queued bytes, so the
    /// other side sees a bare disconnect and never learns why. Here the write
    /// side closes after the data, the receive loop ignores anything more the
    /// other side sends, and the connection is cancelled when that side hangs
    /// up or after `finalMessageGrace`, whichever comes first. Call it on the
    /// queue the connection was started on.
    func sendFinal(_ data: Data) {
        isClosing = true
        let connection = connection
        connection.send(content: data, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { error in
            if let error {
                SkeldriLogger.network.error("Final send failed: \(error.localizedDescription, privacy: .public)")
                connection.cancel()
                return
            }
            // Holding `connection` rather than `self` keeps the timer working
            // after the owner has already let go of this peer.
            (connection.queue ?? .global()).asyncAfter(deadline: .now() + Self.finalMessageGrace) {
                connection.cancel()
            }
        })
    }

    func cancel() { connection.cancel() }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data, !isClosing {
                do { for packet in try framer.append(data) { onPacket?(packet) } }
                catch { SkeldriLogger.network.error("Malformed packet: \(error.localizedDescription, privacy: .public)"); cancel(); return }
            }
            if complete {
                // The other side is done. After a final message that is the
                // expected answer, so the connection can go now.
                if isClosing { cancel() }
                finish(.closedByPeer)
                return
            }
            if let error {
                SkeldriLogger.network.error("Receive failed: \(error.localizedDescription, privacy: .public)")
                finish(.failed)
                return
            }
            receive()
        }
    }

    private func finish(_ reason: PeerStop) {
        guard stopGate.take() else { return }
        onStopped?(reason)
    }
}
