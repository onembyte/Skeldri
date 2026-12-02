import SwiftUI

/// Compact, mutually exclusive Draw / Trackpad / Read / Shortcuts navigation.
/// Each segment owns its full hit target so touches cannot pass into the active
/// canvas below it. Shortcuts appears only when the Mac supports it.
struct ExperienceModeSelector: View {
    let sections: [ExperienceSection]
    @Binding var selection: ExperienceSection

    var body: some View {
        HStack(spacing: 4) {
            ForEach(sections, id: \.self) { section in
                segment(section, symbol: Self.symbol(for: section), label: Self.label(for: section))
            }
        }
        .padding(5)
        .liquidGlassPanel(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Experience mode")
    }

    private static func symbol(for section: ExperienceSection) -> String {
        switch section {
        case .draw: "pencil.tip"
        case .trackpad: "hand.point.up.left"
        case .read: "book.closed"
        case .shortcuts: "square.grid.2x2"
        }
    }

    private static func label(for section: ExperienceSection) -> String {
        switch section {
        case .draw: "Draw"
        case .trackpad: "Trackpad"
        case .read: "Read"
        case .shortcuts: "Shortcuts"
        }
    }

    private func segment(_ mode: ExperienceSection, symbol: String, label: String) -> some View {
        Button {
            selection = mode
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(selection == mode ? Color.accentColor : Color.primary)
                // 44 points is the minimum comfortable touch target; the circular
                // indicator stays visually smaller than the target it sits in.
                .frame(width: 44, height: 44)
                .background {
                    Circle()
                        .fill(selection == mode ? Color.accentColor.opacity(0.17) : Color.clear)
                        .padding(2)
                }
                .overlay {
                    Circle()
                        .stroke(selection == mode ? Color.accentColor.opacity(0.52) : Color.clear, lineWidth: 0.75)
                        .padding(2)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(selection == mode ? "Selected" : "Not selected")
        .accessibilityAddTraits(selection == mode ? .isSelected : [])
    }
}
