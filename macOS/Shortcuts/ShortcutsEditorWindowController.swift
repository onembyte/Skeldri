import AppKit
import SwiftUI

/// Owns the Shortcuts editor window, like the setup guide's controller.
@MainActor
final class ShortcutsEditorWindowController {
    private var window: NSWindow?
    private let model: MacAppModel

    init(model: MacAppModel) {
        self.model = model
    }

    func show() {
        let window = window ?? makeWindow()
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: ShortcutsEditorScreen(model: model)))
        window.title = "Skeldri Shortcuts"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        return window
    }
}

/// Connects the editor's plain values to the live model.
private struct ShortcutsEditorScreen: View {
    @ObservedObject var model: MacAppModel

    var body: some View {
        ShortcutsEditorView(
            actions: model.shortcutsCatalog.actions,
            enabled: model.shortcutsEnabled,
            vpnServices: model.vpnService.availableServices(),
            onToggle: { model.shortcutsEnabled = $0 },
            onAdd: { title, symbol, name in try model.addShortcut(title: title, symbol: symbol, shortcutName: name) },
            onAddVPN: { title, symbol, id in try model.addVPNKey(title: title, symbol: symbol, serviceID: id) },
            onRemove: { model.removeShortcut(id: $0) },
            onMove: { model.moveShortcut(id: $0, to: $1) },
            onOpenShortcuts: {
                if let url = URL(string: "shortcuts://") { NSWorkspace.shared.open(url) }
            }
        )
    }
}
