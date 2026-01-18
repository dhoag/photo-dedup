import SwiftUI

/// Represents the visual state of a phase LED indicator.
enum LEDState {
    case unlit      // Not yet started
    case active     // Currently in progress (red)
    case complete   // Finished (green)
    case disabled   // Skipped/not applicable (gray)
}

/// A small round LED indicator for a scan phase.
struct PhaseLEDView: View {
    let state: LEDState
    let label: String

    private var fillColor: Color {
        switch state {
        case .unlit:
            return .clear
        case .active:
            return .red
        case .complete:
            return .green
        case .disabled:
            return .gray.opacity(0.5)
        }
    }

    private var borderColor: Color {
        switch state {
        case .unlit:
            return .secondary.opacity(0.3)
        case .active:
            return .red
        case .complete:
            return .green
        case .disabled:
            return .gray.opacity(0.3)
        }
    }

    private var glowRadius: CGFloat {
        state == .active ? 4 : 0
    }

    var body: some View {
        VStack(spacing: 6) {
            Circle()
                .fill(fillColor)
                .frame(width: 12, height: 12)
                .overlay(
                    Circle()
                        .stroke(borderColor, lineWidth: 1.5)
                )
                .shadow(color: state == .active ? .red.opacity(0.5) : .clear, radius: glowRadius)

            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .opacity(state == .disabled ? 0.5 : 1.0)
        }
    }
}

#Preview {
    HStack(spacing: 24) {
        PhaseLEDView(state: .unlit, label: "Unlit")
        PhaseLEDView(state: .active, label: "Active")
        PhaseLEDView(state: .complete, label: "Complete")
        PhaseLEDView(state: .disabled, label: "Disabled")
    }
    .padding()
}
