import Foundation

/// Scans only the sandbox-readable folders; shared policy decides which apps to offer.
@MainActor
struct InstalledApplications: InstalledAppsProviding {
    func candidates() -> [AppCandidate] {
        let files = FileManager.default
        return InstalledAppFolders.standard.flatMap { path -> [AppCandidate] in
            guard let urls = try? files.contentsOfDirectory(
                at: URL(fileURLWithPath: path, isDirectory: true),
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { return [] }
            return urls.compactMap { url in
                guard url.pathExtension.lowercased() == "app",
                      let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return nil }
                let displayName = files.displayName(atPath: url.path)
                let name = displayName.lowercased().hasSuffix(".app")
                    ? String(displayName.dropLast(4)) : displayName
                return AppCandidate(
                    bundleID: bundleID,
                    name: name,
                    url: url,
                    // LSUIElement menu-bar apps remain useful launch targets.
                    isBackgroundOnly: bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool == true
                )
            }
        }
    }
}
