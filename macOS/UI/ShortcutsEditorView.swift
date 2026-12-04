import SwiftUI

/// The Mac owner's buttons for the iPad's Shortcuts section. It takes plain
/// values and closures, so it can be rendered and checked on its own.
struct ShortcutsEditorView: View {
    let actions: [MacAction]
    let enabled: Bool
    /// This Mac's VPN configurations, for VPN keys.
    let vpnServices: [VPNService]
    let onToggle: @MainActor @Sendable (Bool) -> Void
    let onAdd: (_ title: String, _ symbol: String, _ shortcutName: String) throws -> Void
    let onAddVPN: (_ title: String, _ symbol: String, _ serviceID: String) throws -> Void
    let onRemove: (UUID) -> Void
    let onMove: (_ id: UUID, _ index: Int) -> Void
    let onOpenShortcuts: () -> Void

    /// What a new key does: run a shortcut, or switch one of this Mac's VPNs.
    private enum NewKeyKind: Hashable { case shortcut, vpn }

    @State private var kind = NewKeyKind.shortcut
    @State private var title = ""
    @State private var shortcutName = ""
    @State private var serviceID = ""
    @State private var symbol = MacActionCatalog.defaultSymbol
    @State private var error: String?

    var body: some View {
        // Capture only what the binding needs: SwiftUI requires a Sendable
        // setter, and the view itself holds non-Sendable closures.
        let isEnabled = enabled
        let toggle = onToggle
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: Binding(get: { isEnabled }, set: { toggle($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Shortcuts from iPad").font(.headline)
                    Text("An approved iPad can press these buttons, open apps and set this Mac's volume. It never sees shortcut names or VPN settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .toggleStyle(.switch)

            GroupBox("Buttons on the iPad") {
                if actions.isEmpty {
                    Text("No buttons yet. Add one below.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                } else {
                    List {
                        ForEach(actions, id: \.id, content: row)
                            .onMove(perform: move)
                    }
                    .listStyle(.inset)
                    .frame(height: min(CGFloat(actions.count) * 44 + 12, 240))
                }
            }

            GroupBox("Add a button") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Kind", selection: $kind) {
                        Text("Shortcut").tag(NewKeyKind.shortcut)
                        Text("VPN").tag(NewKeyKind.vpn)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .onChange(of: kind) { _, newKind in
                        error = nil
                        symbol = newKind == .vpn ? MacActionCatalog.defaultVPNSymbol : MacActionCatalog.defaultSymbol
                    }
                    if kind == .vpn {
                        Picker("VPN", selection: $serviceID) {
                            Text("Choose a VPN").tag("")
                            ForEach(vpnServices) { Text($0.name).tag($0.serviceID) }
                        }
                        .onChange(of: serviceID) { _, id in
                            // The VPN's own name is a good start for the button's.
                            if title.isEmpty, let service = vpnServices.first(where: { $0.serviceID == id }) {
                                title = service.name
                            }
                        }
                        if vpnServices.isEmpty {
                            Text("This Mac has no VPN set up.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    TextField(kind == .vpn ? "Button name, e.g. Twingate" : "Button name, e.g. Lights", text: $title)
                    if kind == .shortcut {
                        TextField("Shortcut name, exactly as in Shortcuts", text: $shortcutName)
                    }
                    HStack {
                        Picker("Symbol", selection: $symbol) {
                            ForEach(ShortcutsEditorCopy.symbolChoices, id: \.self) { name in
                                Label(ShortcutsEditorCopy.symbolName(name), systemImage: name).tag(name)
                            }
                        }
                        .frame(maxWidth: 220)
                        Spacer()
                        Button("Add", action: add)
                            .keyboardShortcut(.defaultAction)
                            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty
                                      || (kind == .shortcut ? shortcutName : serviceID)
                                          .trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .padding(4)
            }

            HStack(alignment: .firstTextBaseline) {
                Text("A VPN key lights up on the iPad while its VPN is connected. Shortcut keys run shortcuts from the Shortcuts app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Open Shortcuts", action: onOpenShortcuts)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func row(_ action: MacAction) -> some View {
        HStack(spacing: 10) {
            Image(systemName: action.symbol)
                .frame(width: 22)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(action.title)
                Text(detail(for: action)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(role: .destructive) { onRemove(action.id) } label: {
                Image(systemName: "minus.circle.fill")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(action.title)")
        }
        .padding(.vertical, 2)
    }

    /// What the key does, in the owner's words: the shortcut, or which VPN.
    private func detail(for action: MacAction) -> String {
        switch action.kind {
        case let .shortcut(name): return name
        case let .vpn(serviceID):
            let name = vpnServices.first { $0.serviceID == serviceID }?.name
            return name.map { "VPN: \($0)" } ?? "VPN no longer on this Mac"
        }
    }

    /// SwiftUI gives the destination before the moved row is taken out; the
    /// catalog wants the index after, so a downward move shifts by one.
    private func move(from source: IndexSet, to destination: Int) {
        guard let index = source.first, actions.indices.contains(index) else { return }
        onMove(actions[index].id, destination > index ? destination - 1 : destination)
    }

    private func add() {
        do {
            switch kind {
            case .shortcut: try onAdd(title, symbol, shortcutName)
            case .vpn: try onAddVPN(title, symbol, serviceID)
            }
            title = ""
            shortcutName = ""
            serviceID = ""
            symbol = kind == .vpn ? MacActionCatalog.defaultVPNSymbol : MacActionCatalog.defaultSymbol
            error = nil
        } catch let validation as MacActionCatalog.ValidationError {
            error = ShortcutsEditorCopy.message(for: validation)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
