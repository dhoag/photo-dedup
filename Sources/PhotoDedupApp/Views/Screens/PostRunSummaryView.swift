import SwiftUI
import PhotoDedupCore

// MARK: - PostRunSummaryView

/// Post-run summary - Shows cleanup results.
/// Stage 6 (F6_PostRunSummary): Summary of what was cleaned.
///
/// Displays:
/// - "Cleanup Complete" title
/// - StatCard showing session removed items count
/// - StatCard showing all-time removed items count
/// - Undo Last Run button
/// - Run Again and Browse Results buttons
/// - Toast overlay with undo action
struct PostRunSummaryView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - State

    /// Whether to show the success toast.
    @State private var showToast: Bool = false

    /// Number of items removed in this session.
    @State private var sessionRemovedCount: Int = 0

    /// Total number of items removed all-time.
    @State private var allTimeRemovedCount: Int = 0

    /// Whether an undo operation is in progress.
    @State private var isUndoing: Bool = false

    // MARK: - Constants

    /// Duration for toast auto-dismiss (in seconds).
    private let toastDuration: Double = 5.0

    // MARK: - Computed Properties

    /// Message for the toast notification.
    private var toastMessage: String {
        "\(sessionRemovedCount) items moved to Recently Deleted"
    }

    /// Display value for the session stat card.
    private var sessionRemovedText: String {
        "\(sessionRemovedCount) photos"
    }

    /// Display value for the all-time stat card.
    private var allTimeRemovedText: String {
        "\(allTimeRemovedCount) photos"
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            // Main content
            mainContent

            // Toast overlay
            toastOverlay
        }
        .frame(minWidth: 700, minHeight: 500)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PDTokens.Colors.background)
        .onAppear {
            loadCounts()
            showToastWithDelay()
        }
    }

    // MARK: - Main Content

    @ViewBuilder
    private var mainContent: some View {
        VStack(spacing: PDTokens.Spacing.xl) {
            Spacer()

            // Title section
            titleSection

            // Stat card
            statCardSection

            // Undo button
            undoButtonSection

            Spacer()
                .frame(height: PDTokens.Spacing.lg)

            // Primary action buttons
            primaryActionsSection

            Spacer()
        }
        .padding(PDTokens.Spacing.xl)
    }

    // MARK: - Title Section

    @ViewBuilder
    private var titleSection: some View {
        VStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: "sparkles")
                .font(.system(size: 48))
                .foregroundColor(PDTokens.Colors.successMuted)

            Text("Cleanup Complete")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Stat Card Section

    @ViewBuilder
    private var statCardSection: some View {
        HStack(spacing: PDTokens.Spacing.lg) {
            // Session removed stat
            StatCard(
                title: "This Session",
                value: sessionRemovedText,
                subtext: "Moved to Recently Deleted",
                icon: "trash"
            )
            .frame(maxWidth: 280)

            // All-time removed stat
            StatCard(
                title: "All Time",
                value: allTimeRemovedText,
                subtext: "Total photos cleaned up",
                icon: "chart.bar.fill"
            )
            .frame(maxWidth: 280)
        }
    }

    // MARK: - Undo Button Section

    @ViewBuilder
    private var undoButtonSection: some View {
        Button {
            performUndo()
        } label: {
            HStack(spacing: PDTokens.Spacing.sm) {
                if isUndoing {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.8)
                }
                Text("Undo Last Run")
            }
            .frame(minWidth: 140)
        }
        .pdSecondary()
        .disabled(isUndoing)
    }

    // MARK: - Primary Actions Section

    @ViewBuilder
    private var primaryActionsSection: some View {
        HStack(spacing: PDTokens.Spacing.md) {
            // Browse Results - Secondary action
            Button {
                browseResults()
            } label: {
                Text("Browse Results")
                    .frame(minWidth: 120)
            }
            .pdSecondary()

            // Run Again - Primary action
            Button {
                runAgain()
            } label: {
                Text("Run Again")
                    .frame(minWidth: 120)
            }
            .pdPrimary()
        }
    }

    // MARK: - Toast Overlay

    @ViewBuilder
    private var toastOverlay: some View {
        VStack {
            Spacer()

            if showToast {
                ToastView(
                    message: toastMessage,
                    undoAction: {
                        performUndo()
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .padding(.bottom, PDTokens.Spacing.xl)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: showToast)
    }

    // MARK: - Actions

    /// Loads the session and all-time deletion counts.
    private func loadCounts() {
        // Load session count from AppState
        sessionRemovedCount = appState?.sessionDeletionCount ?? 0

        // Load all-time count from database
        do {
            let database = DatabaseManager.shared
            if !database.isOpen {
                try database.open()
            }
            allTimeRemovedCount = try database.fetchTotalDeletionCount()
        } catch {
            // On error, show 0
            allTimeRemovedCount = 0
        }
    }

    /// Shows the toast with a slight delay for better UX.
    private func showToastWithDelay() {
        // Small delay before showing toast
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation {
                showToast = true
            }

            // Auto-dismiss after duration
            DispatchQueue.main.asyncAfter(deadline: .now() + toastDuration) {
                withAnimation {
                    showToast = false
                }
            }
        }
    }

    /// Performs the undo operation.
    private func performUndo() {
        // Hide toast if showing
        withAnimation {
            showToast = false
        }

        isUndoing = true

        // Simulate undo operation (would connect to PhotoDedupCore)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            isUndoing = false
            // After undo, could transition back to reviewing or show confirmation
            // For now, just reset the count visually
            withAnimation {
                sessionRemovedCount = 0
            }
        }
    }

    /// Transitions to browse the results.
    private func browseResults() {
        appState?.journey.transition(to: .reviewing)
    }

    /// Starts a new scan.
    private func runAgain() {
        appState?.startScan()
    }
}

// MARK: - Preview

#Preview("Post Run Summary") {
    PostRunSummaryView()
        .environment(AppState())
}

#Preview("Post Run Summary - Large Count") {
    let view = PostRunSummaryView()
    return view
        .environment(AppState())
}

#Preview("Post Run Summary - With Toast") {
    PostRunSummaryView()
        .environment(AppState())
}
