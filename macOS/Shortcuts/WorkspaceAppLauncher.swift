import AppKit

/// Uses the Mac's offered local URL and brings the requested app to the foreground.
@MainActor
struct WorkspaceAppLauncher: AppLaunching {
    func open(_ entry: AppEntry, report: @escaping @MainActor (ActionOutcome) -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: entry.url, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error {
                    report(.failure(error.localizedDescription))
                } else {
                    report(.succeeded)
                }
            }
        }
    }
}
