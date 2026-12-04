import Foundation
import SystemConfiguration

/// One of the Mac's VPN configurations, as the owner picks it in the editor.
struct VPNService: Identifiable, Equatable, Sendable {
    let serviceID: String
    let name: String
    var id: String { serviceID }
}

/// Lists the Mac's VPN configurations, reports their state, and connects or
/// disconnects them, the same way `scutil --nc` and Shortcuts' Set VPN do.
///
/// Spikes N1 and N2 (2026-12-04) showed the App Sandbox allows all three. A VPN
/// whose own app must be running or signed in may stop itself right after a
/// start (Twingate did); that ends as a failed connect, never as success.
@MainActor
final class SystemConfigurationVPN: VPNControlling {
    /// Called on the main actor whenever a watched VPN changes state.
    var onChange: (@MainActor () -> Void)?

    /// How long a connect or disconnect may take before the key reports failure.
    static let commandTimeout: TimeInterval = 30
    static let timeoutMessage = "The VPN did not finish switching. Check it on the Mac."

    private struct PendingCommand {
        let command: VPNCommand
        let report: @MainActor (ActionOutcome) -> Void
        /// A connect counts a fall back to disconnected only after it was seen connecting.
        var sawProgress: Bool
        let started: Date
    }

    private var connections: [String: SCNetworkConnection] = [:]
    private var pending: [String: PendingCommand] = [:]

    /// The Mac's enabled VPN configurations, sorted by name.
    func availableServices() -> [VPNService] {
        guard let prefs = SCPreferencesCreate(nil, "Skeldri" as CFString, nil),
              let services = SCNetworkServiceCopyAll(prefs) as? [SCNetworkService] else { return [] }
        return services.compactMap { service -> VPNService? in
            guard SCNetworkServiceGetEnabled(service), Self.isVPN(service),
                  let id = SCNetworkServiceGetServiceID(service) as String?,
                  let name = SCNetworkServiceGetName(service) as String? else { return nil }
            return VPNService(serviceID: id, name: name)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Watches exactly these services, so their keys light up as they change.
    func observe(serviceIDs: [String]) {
        let wanted = Set(serviceIDs)
        for (id, connection) in connections where !wanted.contains(id) {
            SCNetworkConnectionSetDispatchQueue(connection, nil)
            connections[id] = nil
        }
        for id in wanted where connections[id] == nil { _ = connection(for: id) }
    }

    func status(serviceID: String) -> VPNStatus {
        guard let connection = connection(for: serviceID) else { return .unavailable }
        return VPNStatus(systemConfigurationStatus: SCNetworkConnectionGetStatus(connection).rawValue)
    }

    func perform(_ command: VPNCommand, serviceID: String, report: @escaping @MainActor (ActionOutcome) -> Void) {
        guard let connection = connection(for: serviceID) else {
            report(.failure(VPNCommand.unavailableMessage))
            return
        }
        // A newer press replaces an older one still waiting on the same VPN.
        pending[serviceID]?.report(.failure(Self.timeoutMessage))
        pending[serviceID] = PendingCommand(command: command, report: report, sawProgress: false, started: .now)
        report(.started)
        let accepted = switch command {
        case .connect: SCNetworkConnectionStart(connection, nil, false)
        case .disconnect: SCNetworkConnectionStop(connection, true)
        }
        guard accepted else {
            pending[serviceID] = nil
            report(.failure(String(cString: SCErrorString(SCError()))))
            return
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.commandTimeout))
            self?.expire(serviceID: serviceID)
        }
    }

    /// Ends a command that never reached a final state.
    private func expire(serviceID: String) {
        guard let waiting = pending[serviceID],
              Date.now.timeIntervalSince(waiting.started) >= Self.commandTimeout else { return }
        pending[serviceID] = nil
        waiting.report(waiting.command.outcome(reaching: status(serviceID: serviceID))
            ?? .failure(Self.timeoutMessage))
    }

    fileprivate func statusChanged(serviceID: String, status: VPNStatus) {
        if var waiting = pending[serviceID] {
            if status == .connecting || status == .disconnecting { waiting.sawProgress = true }
            let early = waiting.command == .connect && status == .disconnected && !waiting.sawProgress
            if !early, let outcome = waiting.command.outcome(reaching: status) {
                pending[serviceID] = nil
                waiting.report(outcome)
            } else {
                pending[serviceID] = waiting
            }
        }
        onChange?()
    }

    private func connection(for serviceID: String) -> SCNetworkConnection? {
        if let existing = connections[serviceID] { return existing }
        var context = SCNetworkConnectionContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil
        )
        guard let connection = SCNetworkConnectionCreateWithServiceID(
            nil, serviceID as CFString, vpnStatusCallout, &context
        ) else { return nil }
        SCNetworkConnectionSetDispatchQueue(connection, .main)
        connections[serviceID] = connection
        return connection
    }

    private static func isVPN(_ service: SCNetworkService) -> Bool {
        guard let interface = SCNetworkServiceGetInterface(service),
              let type = SCNetworkInterfaceGetInterfaceType(interface) else { return false }
        // Network Extension VPNs (Twingate, FortiClient) report "VPN"; the SDK
        // has no public constant for it (spike N1 read this value).
        if type as String == "VPN" || type == kSCNetworkInterfaceTypeIPSec { return true }
        // L2TP appears as PPP over its own interface type. (macOS dropped PPTP.)
        guard type == kSCNetworkInterfaceTypePPP,
              let lower = SCNetworkInterfaceGetInterface(interface),
              let lowerType = SCNetworkInterfaceGetInterfaceType(lower) else { return false }
        return lowerType == kSCNetworkInterfaceTypeL2TP
    }
}

/// SystemConfiguration calls this on the main queue set in `connection(for:)`.
private func vpnStatusCallout(_ connection: SCNetworkConnection,
                              _ status: SCNetworkConnectionStatus,
                              _ info: UnsafeMutableRawPointer?) {
    guard let info, let serviceID = SCNetworkConnectionCopyServiceID(connection) as String? else { return }
    // Resolve the adapter here: a main-actor class is safe to hand over; the raw pointer is not.
    let vpn = Unmanaged<SystemConfigurationVPN>.fromOpaque(info).takeUnretainedValue()
    let raw = status.rawValue
    MainActor.assumeIsolated {
        vpn.statusChanged(serviceID: serviceID, status: VPNStatus(systemConfigurationStatus: raw))
    }
}
