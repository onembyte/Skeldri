import Foundation
import Network
import Testing

/// Real sockets over loopback: these properties only exist in the transport.
struct PeerConnectionTests {
    /// The Mac's last words, such as "update Skeldri" or "not allowed", must
    /// reach the iPad. Sending and then cancelling straight away discarded
    /// them, and the iPad showed a network error instead of the reason.
    @Test func finalMessageArrivesBeforeTheConnectionCloses() async throws {
        let farewell = PacketFramer.frame(type: .control, payload: Data("goodbye".utf8))
        let pair = try await LoopbackPair.make { server in server.sendFinal(farewell) }
        defer { pair.close() }

        try await waitUntil { pair.client.stop != nil }
        #expect(pair.client.packets.map(\.payload) == [Data("goodbye".utf8)])
        #expect(pair.client.stop == .closedByPeer)
    }

    /// An orderly hang-up from the other side is not a network failure; the
    /// iPad words the two differently.
    @Test func orderlyHangUpIsReportedAsClosedByPeer() async throws {
        let pair = try await LoopbackPair.make { server in server.cancel() }
        defer { pair.close() }

        try await waitUntil { pair.client.stop != nil }
        #expect(pair.client.stop == .closedByPeer)
    }

    @Test func localCancelIsReportedAsCancelledLocally() async throws {
        let pair = try await LoopbackPair.make { _ in }
        defer { pair.close() }

        pair.client.peer.cancel()
        try await waitUntil { pair.client.stop != nil }
        #expect(pair.client.stop == .cancelledLocally)
    }

    /// After its final message a connection reads nothing more: a peer that
    /// was turned away must not get its later packets handled.
    @Test func packetsArrivingAfterTheFinalMessageAreIgnored() async throws {
        let pair = try await LoopbackPair.make { server in
            server.sendFinal(PacketFramer.frame(type: .control, payload: Data("bye".utf8)))
        }
        defer { pair.close() }

        try await waitUntil { !pair.client.packets.isEmpty }
        pair.client.peer.send(PacketFramer.frame(type: .control, payload: Data("late".utf8)))
        try await Task.sleep(for: .milliseconds(200))
        #expect(pair.serverPackets.isEmpty)
    }
}

// MARK: - Loopback harness

/// Thread-safe record of what one side of a connection saw.
private final class PeerRecorder: @unchecked Sendable {
    let peer: PeerConnection
    private let lock = NSLock()
    private var receivedPackets: [FramedPacket] = []
    private var stopReason: PeerStop?

    init(_ peer: PeerConnection) {
        self.peer = peer
        peer.onPacket = { [weak self] packet in self?.lock.withLock { self?.receivedPackets.append(packet) } }
        peer.onStopped = { [weak self] reason in self?.lock.withLock { self?.stopReason = reason } }
    }

    var packets: [FramedPacket] { lock.withLock { receivedPackets } }
    var stop: PeerStop? { lock.withLock { stopReason } }
}

private final class LoopbackPair: @unchecked Sendable {
    let listener: NWListener
    let client: PeerRecorder
    private let lock = NSLock()
    private var server: PeerRecorder?

    private init(listener: NWListener, client: PeerRecorder) {
        self.listener = listener
        self.client = client
    }

    var serverPackets: [FramedPacket] { lock.withLock { server?.packets ?? [] } }

    /// Opens a listener on loopback, connects a client to it, and runs
    /// `onAccept` with the server's side once that side is ready.
    static func make(onAccept: @escaping @Sendable (PeerConnection) -> Void) async throws -> LoopbackPair {
        let queue = DispatchQueue(label: "Skeldri.tests.loopback")
        let parameters = SkeldriTransport.tcpParameters()
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters, on: .any)

        let port: NWEndpoint.Port = try await withCheckedThrowingContinuation { continuation in
            let resumed = OneShotGate()
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let port = listener.port, resumed.take() { continuation.resume(returning: port) }
                case let .failed(error):
                    if resumed.take() { continuation.resume(throwing: error) }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { _ in }
            listener.start(queue: queue)
        }

        let clientConnection = NWConnection(host: "127.0.0.1", port: port, using: SkeldriTransport.tcpParameters())
        let client = PeerRecorder(PeerConnection(connection: clientConnection, maximumPayload: PacketFramer.controlLimit))
        let pair = LoopbackPair(listener: listener, client: client)

        listener.newConnectionHandler = { [weak pair] connection in
            guard let pair else { connection.cancel(); return }
            let peer = PeerConnection(connection: connection, maximumPayload: PacketFramer.controlLimit)
            let recorder = PeerRecorder(peer)
            pair.lock.withLock { pair.server = recorder }
            peer.start(queue: queue)
            // The server's side is usable once its socket is up; give the
            // receive loop a moment to start, as a real accept would.
            queue.asyncAfter(deadline: .now() + .milliseconds(50)) { onAccept(peer) }
        }
        client.peer.start(queue: queue)
        return pair
    }

    func close() {
        client.peer.cancel()
        lock.withLock { server?.peer.cancel() }
        listener.cancel()
    }
}

private func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else {
            Issue.record("Timed out waiting for the connection")
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}
