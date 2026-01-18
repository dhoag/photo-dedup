import SwiftUI
import Photos
import PhotoDedupCore

// MARK: - HomeView

/// Home view displaying library status, scan controls, and progress.
///
/// This view provides the main interface for:
/// - Viewing authorization status and requesting access
/// - Displaying library statistics
/// - Configuring and starting duplicate scans
/// - Monitoring scan progress
struct HomeView: View {

    // MARK: - Properties

    /// The app view model for authorization and library state.
    var viewModel: AppViewModel

    /// The scan view model for scan controls and progress.
    @Bindable var scanViewModel: ScanViewModel

    // MARK: - Body

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                // Library Section
                librarySection

                // Last Scan Section (if available)
                if viewModel.lastScanResult != nil || viewModel.duplicateGroupCount > 0 {
                    lastScanSection
                }

                // Scan Controls Section (only if authorized)
                if viewModel.isAuthorized {
                    if scanViewModel.isScanning {
                        scanProgressSection
                    } else {
                        scanControlsSection
                    }
                }
            }
            .padding(40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert(
            "Scan Error",
            isPresented: $scanViewModel.showErrorAlert
        ) {
            Button("OK") {
                scanViewModel.clearError()
            }
        } message: {
            if let error = scanViewModel.error {
                Text(error.localizedDescription)
            }
        }
    }

    // MARK: - Library Section

    @ViewBuilder
    private var librarySection: some View {
        SectionContainer(
            title: "Photo Library",
            systemImage: "photo.stack"
        ) {
            VStack(spacing: 16) {
                // Authorization status
                authorizationRow

                // Photo count (if authorized)
                if viewModel.isAuthorized {
                    photoCountRow
                }
            }
        }
    }

    @ViewBuilder
    private var authorizationRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: authorizationIcon)
                    .foregroundStyle(authorizationColor)
                    .font(.title2)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Status")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(authorizationMessage)
                        .font(.body)
                }

                Spacer()

                // Action button based on status
                authorizationActionButton
            }

            // Show detail message if available
            if let detailMessage = authorizationDetailMessage {
                Text(detailMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            }
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var authorizationActionButton: some View {
        switch viewModel.authorizationStatus {
        case .notDetermined:
            Button("Request Access") {
                Task {
                    await viewModel.requestAuthorization()
                }
            }
            .buttonStyle(.borderedProminent)

        case .denied:
            Button("Open Settings") {
                openSystemSettings()
            }
            .buttonStyle(.bordered)

        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var photoCountRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.fill")
                .foregroundStyle(.blue)
                .font(.title2)

            VStack(alignment: .leading, spacing: 2) {
                Text("Photos in Library")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(viewModel.photoCountFormatted)
                    .font(.title3)
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }

            Spacer()
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Last Scan Section

    @ViewBuilder
    private var lastScanSection: some View {
        SectionContainer(
            title: "Last Scan",
            systemImage: "clock.arrow.circlepath"
        ) {
            VStack(spacing: 12) {
                if let result = viewModel.lastScanResult {
                    // Date row
                    InfoRow(
                        label: "Date",
                        value: result.completedAt,
                        style: .relative
                    )

                    // Mode row
                    InfoRow(
                        label: "Mode",
                        value: result.mode == .exact ? "Exact Match" : "Full (Visual)"
                    )

                    // Duplicates found
                    HStack {
                        Text("Duplicates Found")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(result.duplicateGroupCount) groups (\(result.duplicatePhotoCount) photos)")
                            .fontWeight(.medium)
                    }
                    .padding()
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                } else if viewModel.duplicateGroupCount > 0 {
                    // No scan result but we have duplicate groups from database
                    HStack {
                        Text("Duplicate Groups")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(viewModel.duplicateGroupCount)")
                            .fontWeight(.medium)
                    }
                    .padding()
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    // MARK: - Scan Controls Section

    @ViewBuilder
    private var scanControlsSection: some View {
        SectionContainer(
            title: "New Scan",
            systemImage: "magnifyingglass"
        ) {
            VStack(spacing: 20) {
                // Phase LED indicators (all unlit before scan)
                PhaseIndicatorRow(
                    currentPhase: nil,
                    isEmbeddingEnabled: scanViewModel.isEmbeddingEnabled
                )
                .padding()
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                // Mode picker
                modePickerRow

                // Threshold slider (only for full mode)
                if scanViewModel.mode == .full {
                    thresholdSliderRow
                }

                // Fresh scan toggle
                freshScanToggleRow

                // Start scan button
                Button {
                    Task {
                        await scanViewModel.startScan()
                        // Refresh data after scan completes
                        await viewModel.refreshData()
                    }
                } label: {
                    HStack {
                        Image(systemName: "play.fill")
                        Text("Start Scan")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(scanViewModel.areControlsDisabled)
            }
        }
    }

    @ViewBuilder
    private var modePickerRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Detection Mode")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Picker("Mode", selection: $scanViewModel.mode) {
                Text("Exact Match").tag(DetectionMode.exact)
                Text("Full (Visual)").tag(DetectionMode.full)
            }
            .pickerStyle(.segmented)
            .disabled(scanViewModel.areControlsDisabled)

            // Mode description
            Text(modeDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var thresholdSliderRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Similarity Threshold")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                Text(String(format: "%.2f", scanViewModel.threshold))
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .monospacedDigit()
            }

            Slider(
                value: $scanViewModel.threshold,
                in: 0.80...0.99,
                step: 0.01
            )
            .disabled(!scanViewModel.isThresholdEnabled)

            HStack {
                Text("More matches")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Stricter matching")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var freshScanToggleRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $scanViewModel.freshScan) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fresh Scan")
                        .font(.subheadline)
                    Text("Clear cached data and re-hash all photos")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .disabled(scanViewModel.areControlsDisabled)
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - Scan Progress Section

    @ViewBuilder
    private var scanProgressSection: some View {
        SectionContainer(
            title: "Scanning...",
            systemImage: "arrow.triangle.2.circlepath"
        ) {
            VStack(spacing: 20) {
                // Phase LED indicators
                PhaseIndicatorRow(
                    currentPhase: scanViewModel.progress?.phase,
                    isEmbeddingEnabled: scanViewModel.isEmbeddingEnabled
                )
                .padding()
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                // Phase description
                HStack {
                    Text("Phase")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(scanViewModel.phaseDescription)
                        .fontWeight(.medium)
                }
                .padding()
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                // Progress bar
                VStack(spacing: 8) {
                    ProgressView(value: scanViewModel.progress?.progress ?? 0) {
                        HStack {
                            Text(scanViewModel.progressText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(scanViewModel.progressPercentage)%")
                                .font(.caption)
                                .fontWeight(.medium)
                                .monospacedDigit()
                        }
                    }
                    .progressViewStyle(.linear)

                    if let timeRemaining = scanViewModel.estimatedTimeRemaining {
                        Text("Estimated time remaining: \(timeRemaining)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                // Cancel button
                Button(role: .destructive) {
                    scanViewModel.cancelScan()
                } label: {
                    HStack {
                        Image(systemName: "xmark")
                        Text("Cancel")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    // MARK: - Authorization Helpers

    private var authorizationIcon: String {
        switch viewModel.authorizationStatus {
        case .authorized, .limited:
            return "checkmark.circle.fill"
        case .denied:
            return "xmark.circle.fill"
        case .restricted:
            return "lock.circle.fill"
        case .notDetermined:
            return "questionmark.circle.fill"
        @unknown default:
            return "questionmark.circle.fill"
        }
    }

    private var authorizationColor: Color {
        switch viewModel.authorizationStatus {
        case .authorized:
            return .green
        case .limited:
            return .orange
        case .denied, .restricted:
            return .red
        case .notDetermined:
            return .secondary
        @unknown default:
            return .secondary
        }
    }

    private var authorizationMessage: String {
        switch viewModel.authorizationStatus {
        case .authorized:
            return "Full access granted"
        case .limited:
            return "Limited access - some photos may be excluded"
        case .denied:
            return "Access denied - click 'Open Settings' to grant access"
        case .restricted:
            return "Restricted by parental controls"
        case .notDetermined:
            return "Click 'Request Access' to enable photo scanning"
        @unknown default:
            return "Unknown"
        }
    }

    private var authorizationDetailMessage: String? {
        switch viewModel.authorizationStatus {
        case .denied:
            return "To scan your photo library for duplicates, photo-dedup needs access to your Photos library. Click 'Open Settings' and enable access for this app."
        case .limited:
            return "Note: You have limited photo access. Some photos may not be included in the scan. Grant full access in Settings for complete results."
        case .restricted:
            return "Photo library access is restricted on this device. Contact your administrator for assistance."
        default:
            return nil
        }
    }

    private var modeDescription: String {
        switch scanViewModel.mode {
        case .exact:
            return "Find exact duplicates using SHA-256 hash matching. Fast scan (~5 min for 100k photos)."
        case .full:
            return "Find exact duplicates AND visually similar photos. Slower scan (~30-60 min for 100k photos)."
        }
    }

    // MARK: - Actions

    private func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - SectionContainer

/// A container view for organizing content into labeled sections.
private struct SectionContainer<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Section header
            Label(title, systemImage: systemImage)
                .font(.title2)
                .fontWeight(.semibold)

            // Section content
            content()
        }
        .frame(maxWidth: 500)
    }
}

// MARK: - InfoRow

/// A row displaying a label and value pair.
private struct InfoRow: View {
    let label: String
    let valueText: String

    init(label: String, value: String) {
        self.label = label
        self.valueText = value
    }

    init(label: String, value: Date, style: Text.DateStyle) {
        self.label = label
        // We'll use a custom formatter for consistent display
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        self.valueText = formatter.string(from: value)
    }

    var body: some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(valueText)
                .fontWeight(.medium)
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Preview

#Preview {
    HomeView(
        viewModel: AppViewModel(),
        scanViewModel: ScanViewModel()
    )
    .frame(width: 600, height: 800)
}
