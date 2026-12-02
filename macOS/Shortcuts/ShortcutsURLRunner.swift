import AppKit

/// Retains per-run reports until Shortcuts opens the corresponding callback link.
@MainActor
final class ShortcutsURLRunner: ShortcutRunning {
    private struct PendingRun {
        let startedAt: Date
        let report: @MainActor (ActionOutcome) -> Void
    }

    private var pending: [UUID: PendingRun] = [:]

    func run(shortcutNamed name: String, report: @escaping @MainActor (ActionOutcome) -> Void) {
        let now = Date()
        pending = pending.filter { now.timeIntervalSince($0.value.startedAt) <= 5 * 60 }

        let token = UUID()
        guard let url = ShortcutCallbackURL.run(shortcutNamed: name, token: token) else {
            report(.failure("The shortcut could not be opened on the Mac."))
            return
        }
        pending[token] = PendingRun(startedAt: now, report: report)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.open(url, configuration: configuration) { [weak self] _, error in
            Task { @MainActor in
                // A fast callback or expiry may have already completed this run.
                guard let self, let run = self.pending[token] else { return }
                if let error {
                    self.pending.removeValue(forKey: token)
                    run.report(.failure(error.localizedDescription))
                } else {
                    run.report(.started)
                }
            }
        }
    }

    /// Unknown tokens cannot complete another invocation or replay an earlier result.
    @discardableResult
    func handleCallback(_ url: URL) -> Bool {
        guard let result = ShortcutCallbackURL.result(from: url),
              let run = pending.removeValue(forKey: result.token) else { return false }
        run.report(result.outcome)
        return true
    }
}
