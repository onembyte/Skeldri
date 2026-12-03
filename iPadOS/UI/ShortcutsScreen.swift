import SwiftUI
import UIKit

/// The iPad's Shortcuts section: the Mac owner's buttons, an Apps button, and a
/// status line for the latest request. It covers the canvas so a tap here can
/// never draw on the Mac.
struct ShortcutsScreen: View {
    @ObservedObject var model: iPadAppModel
    @State private var showingApps = false

    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Shortcuts").font(.largeTitle.bold())
                    Spacer()
                    Button { model.requestShortcuts() } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
                content
                if let status = model.shortcutsPanel.status {
                    Text(status)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .liquidGlassPanel(in: Capsule())
                        .frame(maxWidth: .infinity)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .padding(.horizontal, 24)
            // Clears Back and the section selector, which float above this screen.
            .padding(.top, 76)
            .padding(.bottom, 24)
        }
        // Full screen: a Mac has dozens of apps, and a card in the middle of
        // the iPad showed only a few rows of small icons at a time.
        .fullScreenCover(isPresented: $showingApps) { AppsPicker(model: model) }
    }

    @ViewBuilder private var content: some View {
        switch model.shortcutsPanel.buttons {
        case .idle, .loading:
            ProgressView("Asking your Mac…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unavailable:
            VStack(spacing: 14) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(ShortcutsPanelState.turnedOffMessage)
                    .font(.title3)
                    .multilineTextAlignment(.center)
                Button("Try Again") { model.requestShortcuts() }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .loaded(buttons):
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 14)], spacing: 14) {
                    tile(title: "Apps", symbol: "square.grid.3x3.fill") {
                        model.requestApps()
                        showingApps = true
                    }
                    ForEach(buttons, id: \.id) { button in
                        tile(title: button.title, symbol: button.symbol) { model.runShortcut(button) }
                    }
                }
                if buttons.isEmpty {
                    Text("Add buttons in Skeldri on your Mac: open the menu-bar icon, then Edit Shortcuts…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                }
            }
        }
    }

    private func tile(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: Self.displayableSymbol(symbol))
                    .font(.system(size: 30, weight: .medium))
                    .frame(height: 36)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    /// The Mac may name a symbol this iPad's system does not have; an empty
    /// tile would look broken, so fall back to the catalog's default.
    static func displayableSymbol(_ symbol: String) -> String {
        UIImage(systemName: symbol) == nil ? MacActionCatalog.defaultSymbol : symbol
    }
}

/// Lists the Mac's apps with their icons, full screen; tapping one opens it on
/// the Mac and returns to the Shortcuts section, where the status line reports
/// the result.
private struct AppsPicker: View {
    @ObservedObject var model: iPadAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private static let iconSide = CGFloat(AppIcon.displayPoints)
    private static let iconCorner = iconSide * 0.225

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Open an App on Your Mac")
                .navigationBarTitleDisplayMode(.large)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search apps")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }

    @ViewBuilder private var content: some View {
        switch model.shortcutsPanel.apps {
        case .idle, .loading:
            ProgressView("Reading your Mac's apps…")
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .unavailable:
            Text(ShortcutsPanelState.turnedOffMessage)
                .font(.title3)
                .multilineTextAlignment(.center)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .loaded(apps):
            let shown = filtered(apps)
            ScrollView {
                if shown.isEmpty {
                    Text(query.isEmpty ? "Your Mac didn't list any apps." : "No app on your Mac matches \u{201C}\(query)\u{201D}.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(32)
                } else {
                    // Columns grow to share the full width; nothing is boxed
                    // into a narrow centre column.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.iconSide + 52), spacing: 20)], spacing: 28) {
                        ForEach(shown, id: \.bundleID) { app in
                            Button {
                                model.openApp(app)
                                dismiss()
                            } label: {
                                VStack(spacing: 10) {
                                    icon(for: app).frame(width: Self.iconSide, height: Self.iconSide)
                                    Text(app.name)
                                        .font(.body)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.center)
                                        .frame(maxWidth: .infinity)
                                }
                                .padding(.vertical, 12)
                                .padding(.horizontal, 6)
                                .frame(maxWidth: .infinity)
                                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            }
                            .buttonStyle(AppTileButtonStyle())
                            .accessibilityLabel("Open \(app.name) on the Mac")
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 20)
                }
            }
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func filtered(_ apps: [AppListing]) -> [AppListing] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(needle) }
    }

    /// Icons arrive after the list, so the app's initial holds the place until then.
    @ViewBuilder private func icon(for app: AppListing) -> some View {
        if let data = model.shortcutsPanel.icons[app.bundleID], let image = UIImage(data: data) {
            Image(uiImage: image).resizable().interpolation(.high).accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: Self.iconCorner, style: .continuous)
                .fill(.quaternary)
                .overlay {
                    Text(app.name.prefix(1).uppercased())
                        .font(.system(size: Self.iconSide * 0.42, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)
        }
    }
}

/// A soft highlight under the finger, so a tap visibly lands on one app.
private struct AppTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.08 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
