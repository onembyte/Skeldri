import SwiftUI

/// The Mac owner's buttons for the iPad's Shortcuts section. It takes plain
/// values and closures, so it can be rendered and checked on its own.
struct ShortcutsEditorView: View {
    let actions: [MacAction]
    let enabled: Bool
    let onToggle: @MainActor @Sendable (Bool) -> Void
    let onAdd: (_ title: String, _ symbol: String, _ shortcutName: String) throws -> Void
    let onRemove: (UUID) -> Void
    let onMove: (_ id: UUID, _ index: Int) -> Void
    let onOpenShortcuts: () -> Void

    @State private var title = ""
    @State private var shortcutName = ""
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
                    Text("An approved iPad can run these buttons and open apps on this Mac. It never sees the shortcut names.")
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
                    TextField("Button name, e.g. Twingate", text: $title)
                    TextField("Shortcut name, exactly as in Shortcuts", text: $shortcutName)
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
                                      || shortcutName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let error {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .padding(4)
            }

            HStack(alignment: .firstTextBaseline) {
                Text("To switch a VPN, make a shortcut with the Set VPN action, then add it here.")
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
                Text(action.shortcutName).font(.caption).foregroundStyle(.secondary)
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

    /// SwiftUI gives the destination before the moved row is taken out; the
    /// catalog wants the index after, so a downward move shifts by one.
    private func move(from source: IndexSet, to destination: Int) {
        guard let index = source.first, actions.indices.contains(index) else { return }
        onMove(actions[index].id, destination > index ? destination - 1 : destination)
    }

    private func add() {
        do {
            try onAdd(title, symbol, shortcutName)
            title = ""
            shortcutName = ""
            symbol = MacActionCatalog.defaultSymbol
            error = nil
        } catch let validation as MacActionCatalog.ValidationError {
            error = ShortcutsEditorCopy.message(for: validation)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
