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

    /// Total bytes removed all-time.
    @State private var allTimeBytesRemoved: Int64 = 0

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

            Text("Summary")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Stat Card Section

    /// Formatted all-time bytes as string.
    private var allTimeBytesText: String {
        ByteCountFormatter.string(fromByteCount: allTimeBytesRemoved, countStyle: .file)
    }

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

            // All-time removed stat with GB savings
            StatCard(
                title: "All Time",
                value: allTimeRemovedText,
                subtext: "Total photos cleaned up\nSaving \(allTimeBytesText)",
                icon: "chart.bar.fill"
            )
            .frame(maxWidth: 280)
        }
    }


    // MARK: - Toast Overlay

    @ViewBuilder
    private var toastOverlay: some View {
        VStack {
            Spacer()

            if showToast {
                // Informational toast without undo button
                // (Photos API doesn't support restoring from Recently Deleted)
                ToastView(
                    message: toastMessage,
                    undoAction: nil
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

        // Load all-time count and bytes from database
        do {
            let database = DatabaseManager.shared
            if !database.isOpen {
                try database.open()
            }
            allTimeRemovedCount = try database.fetchTotalDeletionCount()
            allTimeBytesRemoved = try database.fetchTotalDeletionBytes()
        } catch {
            // On error, show 0
            allTimeRemovedCount = 0
            allTimeBytesRemoved = 0
        }
    }

    /// Shows the toast with a slight delay for better UX.
    /// Only shows toast if coming from Results > Remove Duplicates.
    private func showToastWithDelay() {
        // Only show toast if coming from Results > Remove Duplicates
        guard appState?.journey.showToastOnSummary == true else { return }

        // Reset the flag
        appState?.journey.showToastOnSummary = false

        // Small delay before showing toast
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation {
                showToast = true
            }

            // Auto-dismiss after duration (deletion commits after this)
            DispatchQueue.main.asyncAfter(deadline: .now() + toastDuration) {
                withAnimation {
                    showToast = false
                }
                // Note: Deletion is committed by DuplicatesViewModel after toast closes
                // There is no undo API for Recently Deleted photos
            }
        }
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
