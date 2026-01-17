import SwiftUI

// MARK: - BatchActionsBar

/// Bottom toolbar showing review progress and batch action buttons.
///
/// Displays:
/// - Running tally of reviewed groups
/// - Trust Mode toggle
/// - Delete Marked button with count and size
/// - Export Report button
struct BatchActionsBar: View {

    // MARK: - Properties

    /// The duplicates view model.
    @Bindable var viewModel: DuplicatesViewModel

    // MARK: - Body

    var body: some View {
        HStack(spacing: 20) {
            // Review progress
            progressIndicator

            Divider()
                .frame(height: 24)

            // Trust mode toggle
            trustModeToggle

            Spacer()

            // Export button
            exportButton

            // Delete button
            deleteButton
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            Divider()
        }
    }

    // MARK: - Progress Indicator

    @ViewBuilder
    private var progressIndicator: some View {
        HStack(spacing: 8) {
            // Progress icon
            ZStack {
                Circle()
                    .stroke(Color.gray.opacity(0.3), lineWidth: 3)

                Circle()
                    .trim(from: 0, to: progressFraction)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                Image(systemName: "checkmark.circle")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(width: 24, height: 24)

            // Progress text
            VStack(alignment: .leading, spacing: 1) {
                Text("Reviewed")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Text("\(viewModel.reviewedCount) / \(viewModel.totalGroups)")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .monospacedDigit()
            }
        }
    }

    private var progressFraction: CGFloat {
        guard viewModel.totalGroups > 0 else { return 0 }
        return CGFloat(viewModel.reviewedCount) / CGFloat(viewModel.totalGroups)
    }

    // MARK: - Trust Mode Toggle

    @ViewBuilder
    private var trustModeToggle: some View {
        Toggle(isOn: $viewModel.trustModeEnabled) {
            HStack(spacing: 6) {
                Image(systemName: viewModel.trustModeEnabled ? "checkmark.shield.fill" : "checkmark.shield")
                    .foregroundStyle(viewModel.trustModeEnabled ? .green : .secondary)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Trust Mode")
                        .font(.caption)

                    Text(viewModel.trustModeEnabled ? "On" : "Off")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .help("When enabled, automatically accept keeper suggestions")
    }

    // MARK: - Export Button

    @ViewBuilder
    private var exportButton: some View {
        Button {
            viewModel.exportReport()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.and.arrow.up")
                Text("Export Report")
            }
            .font(.subheadline)
        }
        .buttonStyle(.bordered)
        .disabled(viewModel.groups.isEmpty)
    }

    // MARK: - Delete Button

    @ViewBuilder
    private var deleteButton: some View {
        Button(role: .destructive) {
            viewModel.showDeleteConfirmation = true
        } label: {
            HStack(spacing: 6) {
                if viewModel.isDeletingInProgress {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "trash")
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("Delete Marked")
                        .font(.subheadline)

                    if viewModel.totalMarkedForDeletion > 0 {
                        Text("\(viewModel.totalMarkedForDeletion) photos (\(viewModel.formattedDeletionSize))")
                            .font(.caption2)
                    }
                }
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(.red)
        .disabled(viewModel.totalMarkedForDeletion == 0 || viewModel.isDeletingInProgress)
    }
}

// MARK: - Compact Batch Actions Bar

/// A more compact version of the batch actions bar for smaller screens.
struct CompactBatchActionsBar: View {

    /// The duplicates view model.
    @Bindable var viewModel: DuplicatesViewModel

    var body: some View {
        HStack(spacing: 12) {
            // Progress
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle")
                    .foregroundStyle(.secondary)
                Text("\(viewModel.reviewedCount)/\(viewModel.totalGroups)")
                    .font(.caption)
                    .monospacedDigit()
            }

            Spacer()

            // Trust mode
            Toggle(isOn: $viewModel.trustModeEnabled) {
                Image(systemName: "checkmark.shield")
            }
            .toggleStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Trust Mode")

            // Export
            Button {
                viewModel.exportReport()
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.groups.isEmpty)

            // Delete
            Button(role: .destructive) {
                viewModel.showDeleteConfirmation = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "trash")
                    if viewModel.totalMarkedForDeletion > 0 {
                        Text("\(viewModel.totalMarkedForDeletion)")
                            .font(.caption)
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.small)
            .disabled(viewModel.totalMarkedForDeletion == 0 || viewModel.isDeletingInProgress)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            Divider()
        }
    }
}

// MARK: - Keyboard Shortcuts Overlay

/// Displays available keyboard shortcuts as an overlay.
struct KeyboardShortcutsOverlay: View {

    /// Whether to show the overlay.
    @Binding var isVisible: Bool

    var body: some View {
        if isVisible {
            VStack(alignment: .leading, spacing: 12) {
                Text("Keyboard Shortcuts")
                    .font(.headline)
                    .padding(.bottom, 4)

                shortcutRow(key: "Return / Right Arrow", description: "Confirm and next")
                shortcutRow(key: "S", description: "Skip group")
                shortcutRow(key: "1-9", description: "Select keeper")
                shortcutRow(key: "T", description: "Toggle Trust Mode")
                shortcutRow(key: "Command + Delete", description: "Delete all marked")
                shortcutRow(key: "Escape", description: "Close preview")

                Divider()

                Button("Got it") {
                    withAnimation {
                        isVisible = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
            }
            .padding(20)
            .frame(width: 280)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(radius: 20)
            .transition(.scale.combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func shortcutRow(key: String, description: String) -> some View {
        HStack {
            Text(key)
                .font(.caption)
                .fontWeight(.medium)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 4))

            Spacer()

            Text(description)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Preview

#Preview("BatchActionsBar") {
    VStack {
        Spacer()
        BatchActionsBar(viewModel: DuplicatesViewModel())
    }
    .frame(width: 700, height: 100)
}

#Preview("Compact") {
    VStack {
        Spacer()
        CompactBatchActionsBar(viewModel: DuplicatesViewModel())
    }
    .frame(width: 500, height: 60)
}
