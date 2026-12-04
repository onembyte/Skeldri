import SwiftUI
import UIKit

/// The iPad's Shortcuts section, laid out like the MacBook Pro's Touch Bar:
/// the Apps key and the Mac owner's keys fill the screen, and a strip along the
/// bottom holds the Mac's volume. There is no text on screen (Franco,
/// 2026-12-04): keys are symbols, a key flashes to show its result, and
/// VoiceOver speaks every name and result. It covers the canvas so a tap here
/// can never draw on the Mac.
struct ShortcutsScreen: View {
    @ObservedObject var model: iPadAppModel
    @State private var showingApps = false

    var body: some View {
        ZStack {
            TouchBarPalette.background.ignoresSafeArea()
            VStack(spacing: 20) {
                keys
                if model.macSupportsVolume {
                    VolumeStrip(model: model)
                }
            }
            .padding(.horizontal, 24)
            // Clears Back and the section selector, which float above this screen.
            .padding(.top, 76)
            .padding(.bottom, 20)
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: model.shortcutsPanel.announcement) { _, text in
            if let text { UIAccessibility.post(notification: .announcement, argument: text) }
        }
        // Full screen: a Mac has dozens of apps.
        .fullScreenCover(isPresented: $showingApps) { AppsPicker(model: model) }
    }

    @ViewBuilder private var keys: some View {
        switch model.shortcutsPanel.buttons {
        case .idle, .loading:
            ProgressView()
                .controlSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityLabel("Asking your Mac")
        case .unavailable:
            // Turned off on the Mac. The Mac pushes the keys when it is turned
            // on; this key asks again in case that push was missed.
            TouchBarKey(symbol: "arrow.clockwise", label: ShortcutsPanelState.turnedOffMessage,
                        dimmed: true) { model.requestShortcuts() }
                .frame(width: TouchBarKey.minimumWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case let .loaded(buttons):
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: TouchBarKey.minimumWidth), spacing: 14)],
                          spacing: 14) {
                    TouchBarKey(symbol: "square.grid.3x3.fill", label: "Apps",
                                feedback: model.shortcutsPanel.feedback[.apps],
                                onFeedbackShown: { model.feedbackShown(.apps) },
                                onFeedbackTimedOut: { model.feedbackTimedOut(.apps) }) {
                        model.requestApps()
                        showingApps = true
                    }
                    ForEach(buttons, id: \.id) { button in
                        TouchBarKey(symbol: Self.displayableSymbol(button.symbol), label: button.title,
                                    toggle: model.shortcutsPanel.toggles[button.id],
                                    feedback: model.shortcutsPanel.feedback[.action(button.id)],
                                    onFeedbackShown: { model.feedbackShown(.action(button.id)) },
                                    onFeedbackTimedOut: { model.feedbackTimedOut(.action(button.id)) }) {
                            model.runShortcut(button)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    /// The Mac may name a symbol this iPad's system does not have; an empty
    /// key would look broken, so fall back to the catalog's default.
    static func displayableSymbol(_ symbol: String) -> String {
        UIImage(systemName: symbol) == nil ? MacActionCatalog.defaultSymbol : symbol
    }
}

/// Soft, low-contrast tones on a dark surface, like the Touch Bar.
enum TouchBarPalette {
    static let background = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let strip = Color(red: 0.03, green: 0.03, blue: 0.035)
    static let stripEdge = Color.white.opacity(0.07)
    static let key = Color(red: 0.19, green: 0.19, blue: 0.21)
    static let keyPressed = Color(red: 0.26, green: 0.26, blue: 0.28)
    static let symbol = Color(white: 0.90)
    /// A VPN key while its VPN is connected.
    static let lit = Color(red: 0.27, green: 0.40, blue: 0.55)
    static let succeeded = Color(red: 0.40, green: 0.62, blue: 0.47)
    static let failed = Color(red: 0.72, green: 0.42, blue: 0.40)
    static let track = Color(white: 0.24)
    static let trackFill = Color(white: 0.82)
    static let knob = Color(white: 0.95)
}

/// One Touch Bar key: a symbol on a dark rounded key. A VPN key lights while
/// its VPN is on; any key flashes green or red when its result arrives.
private struct TouchBarKey: View {
    static let minimumWidth: CGFloat = 150
    static let height: CGFloat = 96

    let symbol: String
    let label: String
    var toggle: ToggleState.Phase?
    var feedback: KeyFeedback?
    var dimmed = false
    var onFeedbackShown: () -> Void = {}
    var onFeedbackTimedOut: () -> Void = {}
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(TouchBarPalette.symbol.opacity(dimmed || feedback == .working ? 0.45 : 1))
                .frame(maxWidth: .infinity, minHeight: Self.height)
                .overlay(alignment: .topTrailing) {
                    if feedback == .working {
                        ProgressView().controlSize(.small).padding(10)
                    }
                }
                .background(fill, in: shape)
                .overlay(shape.strokeBorder(flashColor ?? .clear, lineWidth: 2))
                .contentShape(shape)
        }
        .buttonStyle(TouchBarKeyStyle())
        .animation(.easeOut(duration: 0.2), value: feedback)
        .animation(.easeOut(duration: 0.25), value: toggle)
        .accessibilityLabel(label)
        .accessibilityValue(accessibilityValue)
        .task(id: feedback) {
            // A result shows for 3 seconds, then the key returns to rest; a key
            // still waiting gives up after the longest a Mac action may take.
            switch feedback {
            case .succeeded, .failed:
                try? await Task.sleep(for: .seconds(ShortcutsPanelState.resultDisplaySeconds))
                if !Task.isCancelled { onFeedbackShown() }
            case .working:
                try? await Task.sleep(for: .seconds(ShortcutsPanelState.workingTimeoutSeconds))
                if !Task.isCancelled { onFeedbackTimedOut() }
            case nil:
                return
            }
        }
        .onChange(of: toggle) { _, phase in
            pulsing = !reduceMotion && (phase == .turningOn || phase == .turningOff)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    private var fill: Color {
        if let flashColor { return flashColor.opacity(0.35) }
        switch toggle {
        case .on: return TouchBarPalette.lit
        case .turningOn, .turningOff: return TouchBarPalette.lit.opacity(pulsing ? 0.55 : 0.35)
        case .off, nil: return TouchBarPalette.key
        }
    }

    private var flashColor: Color? {
        switch feedback {
        case .succeeded: TouchBarPalette.succeeded
        case .failed: TouchBarPalette.failed
        case .working, nil: nil
        }
    }

    private var accessibilityValue: String {
        switch toggle {
        case .on: "Connected"
        case .turningOn: "Connecting"
        case .turningOff: "Disconnecting"
        case .off: "Off"
        case nil: ""
        }
    }
}

/// Keys darken a little under the finger, as on the Touch Bar.
private struct TouchBarKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? 0.08 : 0)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

/// The Touch Bar strip: mute, then the Mac's volume across the full width.
/// Greyed out while the Mac's output has no volume it can set.
private struct VolumeStrip: View {
    @ObservedObject var model: iPadAppModel
    /// Where the finger is, shown until the Mac confirms the new level.
    @State private var localLevel: Float?
    @State private var dragging = false

    private var volume: VolumeState { model.shortcutsPanel.volume ?? .unavailable }
    private var shownLevel: Float { localLevel ?? volume.level }

    var body: some View {
        HStack(spacing: 18) {
            Button { model.setMacMuted(!volume.muted) } label: {
                Image(systemName: volume.muted ? "speaker.slash.fill" : "speaker.fill")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(TouchBarPalette.symbol)
                    .frame(width: 88, height: 56)
                    .background(TouchBarPalette.key, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(TouchBarKeyStyle())
            .disabled(!volume.canMute)
            .opacity(volume.canMute ? 1 : 0.35)
            .accessibilityLabel(volume.muted ? "Unmute the Mac" : "Mute the Mac")

            Image(systemName: "speaker.wave.1.fill")
                .foregroundStyle(TouchBarPalette.symbol.opacity(0.6))
                .accessibilityHidden(true)
            track
            Image(systemName: "speaker.wave.3.fill")
                .foregroundStyle(TouchBarPalette.symbol.opacity(0.6))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(height: 84)
        .background(TouchBarPalette.strip, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(TouchBarPalette.stripEdge))
        .onChange(of: model.shortcutsPanel.volume) { _, _ in
            // The Mac confirmed; show its level again unless a drag is under way.
            if !dragging { localLevel = nil }
        }
    }

    private var track: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let knob: CGFloat = 30
            let x = CGFloat(volume.muted ? 0 : shownLevel) * (width - knob)
            ZStack(alignment: .leading) {
                Capsule().fill(TouchBarPalette.track).frame(height: 6)
                Capsule().fill(TouchBarPalette.trackFill).frame(width: x + knob / 2, height: 6)
                Circle().fill(TouchBarPalette.knob).frame(width: knob, height: knob).offset(x: x)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragging = true
                        let level = Float(min(max((value.location.x - knob / 2) / (width - knob), 0), 1))
                        localLevel = level
                        model.volumeSliderMoved(to: level)
                    }
                    .onEnded { _ in
                        dragging = false
                        model.volumeSliderReleased()
                    }
            )
        }
        .frame(height: 56)
        .disabled(!volume.adjustable)
        .opacity(volume.adjustable ? 1 : 0.35)
        .accessibilityElement()
        .accessibilityLabel("Mac volume")
        .accessibilityValue(volume.adjustable
            ? "\(Int((shownLevel * 100).rounded())) percent\(volume.muted ? ", muted" : "")"
            : "Not adjustable on this output")
        .accessibilityAdjustableAction { direction in
            guard volume.adjustable else { return }
            // The Mac's own volume keys move in sixteenths.
            let step: Float = direction == .increment ? 1 / 16 : -1 / 16
            let level = min(max(shownLevel + step, 0), 1)
            localLevel = level
            model.volumeSliderMoved(to: level)
            model.volumeSliderReleased()
        }
    }
}

/// Lists the Mac's apps as icons only, full screen, with a search field;
/// tapping one opens it on the Mac and returns to the keys, where the Apps key
/// flashes the result.
private struct AppsPicker: View {
    @ObservedObject var model: iPadAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private static let iconSide = CGFloat(AppIcon.displayPoints)
    private static let iconCorner = iconSide * 0.225

    var body: some View {
        NavigationStack {
            content
                .background(TouchBarPalette.background.ignoresSafeArea())
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel("Close")
                    }
                }
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch model.shortcutsPanel.apps {
        case .idle, .loading:
            ProgressView()
                .controlSize(.large)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityLabel("Reading your Mac's apps")
        case .unavailable:
            Image(systemName: "nosign")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .accessibilityLabel(ShortcutsPanelState.turnedOffMessage)
        case let .loaded(apps):
            ScrollView {
                // Columns grow to share the full width; nothing is boxed into
                // a narrow centre column.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.iconSide + 28), spacing: 20)], spacing: 24) {
                    ForEach(filtered(apps), id: \.bundleID) { app in
                        Button {
                            model.openApp(app)
                            dismiss()
                        } label: {
                            icon(for: app)
                                .frame(width: Self.iconSide, height: Self.iconSide)
                                .padding(10)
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
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func filtered(_ apps: [AppListing]) -> [AppListing] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return apps }
        return apps.filter { $0.name.localizedCaseInsensitiveContains(needle) }
    }

    /// Icons arrive after the list, so a plain rounded square holds the place.
    @ViewBuilder private func icon(for app: AppListing) -> some View {
        if let data = model.shortcutsPanel.icons[app.bundleID], let image = UIImage(data: data) {
            Image(uiImage: image).resizable().interpolation(.high).accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: Self.iconCorner, style: .continuous)
                .fill(TouchBarPalette.key)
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
                    .fill(Color.white.opacity(configuration.isPressed ? 0.08 : 0))
            )
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
