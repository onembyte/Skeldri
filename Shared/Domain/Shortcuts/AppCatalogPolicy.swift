import Foundation

/// Discovery supplies values so app selection needs no application framework.
struct AppCandidate: Equatable, Sendable {
    let bundleID: String
    let name: String
    let url: URL
    let isBackgroundOnly: Bool
}

/// Retains the chosen local copy when discovery finds several copies of an app.
struct AppEntry: Codable, Equatable, Sendable {
    let bundleID: String
    let name: String
    let url: URL
}

/// Offers usable apps once per bundle ID, preferring the owner's Applications copy.
enum AppCatalogPolicy {
    static func entries(from candidates: [AppCandidate], excluding ownBundleID: String) -> [AppEntry] {
        var entriesByBundleID: [String: AppEntry] = [:]

        for candidate in candidates {
            let bundleID = candidate.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !candidate.isBackgroundOnly, bundleID != ownBundleID,
                  !bundleID.isEmpty, !name.isEmpty else { continue }

            if let existing = entriesByBundleID[bundleID] {
                guard candidate.url.path.hasPrefix("/Applications/"),
                      !existing.url.path.hasPrefix("/Applications/") else { continue }
            }
            entriesByBundleID[bundleID] = AppEntry(bundleID: bundleID, name: name, url: candidate.url)
        }

        // Bundle IDs break name ties so dictionary iteration cannot shuffle the list.
        return entriesByBundleID.values.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.bundleID < rhs.bundleID : order == .orderedAscending
        }
    }

    /// App requests have the same explicit opt-in and session boundary as shortcuts.
    static func mayOpen(
        bundleID: String,
        featureEnabled: Bool,
        sessionApproved: Bool,
        offeredBundleIDs: Set<String>
    ) -> Bool {
        featureEnabled && sessionApproved && offeredBundleIDs.contains(bundleID)
    }
}

/// Running Mac actions requires the owner's explicit opt-in on the Mac.
enum ShortcutsSection {
    static let enabledByDefault = false
}
