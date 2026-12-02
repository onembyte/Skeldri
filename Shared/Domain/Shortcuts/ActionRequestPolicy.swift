import Foundation

/// A session may request only actions it was offered and the owner still allows.
enum ActionRequestPolicy {
    enum Decision: Equatable, Sendable {
        case run(MacAction)
        case refused(RefusalReason)
    }

    enum RefusalReason: String, Codable, Equatable, Sendable {
        case featureOff
        case notApproved
        case unknownAction
    }

    static func decide(
        actionID: UUID,
        featureEnabled: Bool,
        sessionApproved: Bool,
        offeredIDs: Set<UUID>,
        catalog: MacActionCatalog
    ) -> Decision {
        guard featureEnabled else { return .refused(.featureOff) }
        guard sessionApproved else { return .refused(.notApproved) }
        guard offeredIDs.contains(actionID), let action = catalog.action(id: actionID) else {
            return .refused(.unknownAction)
        }
        return .run(action)
    }
}
