import SwiftUI
import PhotoDedupCore

/// A row of LED indicators showing the status of each scan phase.
struct PhaseIndicatorRow: View {
    let currentPhase: ScanProgress.Phase?
    let isEmbeddingEnabled: Bool  // false for Exact Match mode

    private func ledState(for phase: ScanProgress.Phase) -> LEDState {
        guard let current = currentPhase else {
            return .unlit
        }

        // Special handling for embedding phase when disabled
        if phase == .embedding && !isEmbeddingEnabled {
            return .disabled
        }

        // Determine state based on phase ordering
        let phaseOrder: [ScanProgress.Phase] = [.preparing, .hashing, .embedding, .grouping, .complete]

        guard let currentIndex = phaseOrder.firstIndex(of: current),
              let phaseIndex = phaseOrder.firstIndex(of: phase) else {
            return .unlit
        }

        if current == .complete {
            // All phases complete (except disabled embedding)
            if phase == .embedding && !isEmbeddingEnabled {
                return .disabled
            }
            return .complete
        }

        if phaseIndex < currentIndex {
            return .complete
        } else if phaseIndex == currentIndex {
            return .active
        } else {
            return .unlit
        }
    }

    var body: some View {
        HStack(spacing: 24) {
            PhaseLEDView(state: ledState(for: .preparing), label: "Preparing")
            PhaseLEDView(state: ledState(for: .hashing), label: "Loading")
            PhaseLEDView(state: ledState(for: .embedding), label: "Embedding")
            PhaseLEDView(state: ledState(for: .grouping), label: "Grouping")
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview("Preparing Phase") {
    PhaseIndicatorRow(currentPhase: .preparing, isEmbeddingEnabled: true)
        .padding()
}

#Preview("Hashing Phase") {
    PhaseIndicatorRow(currentPhase: .hashing, isEmbeddingEnabled: true)
        .padding()
}

#Preview("Embedding Disabled") {
    PhaseIndicatorRow(currentPhase: .hashing, isEmbeddingEnabled: false)
        .padding()
}

#Preview("Complete") {
    PhaseIndicatorRow(currentPhase: .complete, isEmbeddingEnabled: true)
        .padding()
}
