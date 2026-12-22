import SwiftUI

// MARK: - ResultsSummaryView

/// Results summary screen - Browse-first approach showing what was found.
/// Stage 2: Show results before any actions.
struct ResultsSummaryView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - State

    /// View model for loading duplicate groups from database
    @State private var viewModel = DuplicatesViewModel()

    /// Whether groups have been loaded
    @State private var groupsLoaded = false

    /// Show confirmation dialog for Easy duplicates removal
    @State private var showEasyRemovalConfirmation = false

    /// Show confirmation dialog for Similar duplicates removal
    @State private var showSimilarRemovalConfirmation = false

    // MARK: - Body

    var body: some View {
        if let appState {
            VStack(spacing: 0) {
                Spacer()

                // Header section
                headerSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                // Safety text
                safetyTextSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                // Stat cards
                statCardsSection(appState: appState, groups: viewModel.groups)

                Spacer()
            }
            .padding(PDTokens.Spacing.xl)
            .frame(minWidth: 1200, minHeight: 700)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PDTokens.Colors.background)
            .task {
                if !groupsLoaded {
                    await viewModel.loadGroups()
                    groupsLoaded = true
                }
            }
        } else {
            emptyStateView
        }
    }

    // MARK: - Header Section

    @ViewBuilder
    private var headerSection: some View {
        VStack(spacing: PDTokens.Spacing.md) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 48))
                .foregroundColor(PDTokens.Colors.successMuted)

            Text("Scan Complete")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Safety Text Section

    @ViewBuilder
    private var safetyTextSection: some View {
        Text("Nothing is deleted yet.")
            .font(PDTokens.Typography.body)
            .foregroundColor(PDTokens.Colors.textSecondary)
    }

    // MARK: - Stat Cards Section

    @ViewBuilder
    private func statCardsSection(appState: AppState, groups: [GroupInfo]) -> some View {
        // Count groups by mode, excluding protected groups
        let easyGroups = groups.filter { $0.group.mode == .exact && !$0.isProtected }
        let similarGroups = groups.filter { $0.group.mode == .full && !$0.isProtected }

        // Count protected groups (for display in confirmation)
        let protectedEasyCount = groups.filter { $0.group.mode == .exact && $0.isProtected }.count
        let protectedSimilarCount = groups.filter { $0.group.mode == .full && $0.isProtected }.count

        // Count photos that can be deleted (every photo that is not a keeper)
        let easyPhotoCount = easyGroups.reduce(0) { $0 + $1.photos.count - $1.keepers.count }
        let similarPhotoCount = similarGroups.reduce(0) { $0 + $1.photos.count - $1.keepers.count }
        let similarGroupCount = similarGroups.count

        // Calculate potential savings (sum of all deletable photo sizes)
        let easySavings = easyGroups.reduce(Int64(0)) { $0 + $1.totalDeletionSize }
        let similarSavings = similarGroups.reduce(Int64(0)) { $0 + $1.totalDeletionSize }

        HStack(spacing: PDTokens.Spacing.lg) {
            // Easy duplicates card
            StatCard(
                title: "Easy duplicates",
                value: formatCount(easyPhotoCount),
                subtext: "Potential savings: \(formatBytes(easySavings))",
                icon: "doc.on.doc",
                ctaPrimary: !easyGroups.isEmpty ? {
                    appState.enterReview(category: .easy)
                } : nil,
                ctaPrimaryLabel: !easyGroups.isEmpty ? "Browse Easy" : nil,
                ctaSecondary: easyPhotoCount > 0 ? {
                    showEasyRemovalConfirmation = true
                } : nil,
                ctaSecondaryLabel: easyPhotoCount > 0 ? "Remove All" : nil
            )
            .frame(minWidth: 280, maxWidth: 320)
            .confirmationDialog(
                "Remove \(easyPhotoCount) Easy Duplicates?",
                isPresented: $showEasyRemovalConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    removeDuplicatesBatch(groups: easyGroups)
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                if protectedEasyCount > 0 {
                    Text("Photos will be moved to the \"Recently Deleted\" folder in Photos. You have 30 days to recover them.\n\n\(protectedEasyCount) protected group\(protectedEasyCount == 1 ? "" : "s") will be kept.")
                } else {
                    Text("Photos will be moved to the \"Recently Deleted\" folder in Photos. You have 30 days to recover them.")
                }
            }

            // Similar photos card
            StatCard(
                title: "Similar photos",
                value: formatGroupCount(similarGroupCount),
                subtext: "Potential savings: \(formatBytes(similarSavings))",
                icon: "photo.stack",
                ctaPrimary: !similarGroups.isEmpty ? {
                    appState.enterReview(category: .similar)
                } : nil,
                ctaPrimaryLabel: !similarGroups.isEmpty ? "Browse Similar" : nil,
                ctaSecondary: similarPhotoCount > 0 ? {
                    showSimilarRemovalConfirmation = true
                } : nil,
                ctaSecondaryLabel: similarPhotoCount > 0 ? "Remove All" : nil
            )
            .frame(minWidth: 280, maxWidth: 320)
            .confirmationDialog(
                "Remove \(similarPhotoCount) Similar Duplicates?",
                isPresented: $showSimilarRemovalConfirmation,
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    removeDuplicatesBatch(groups: similarGroups)
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                if protectedSimilarCount > 0 {
                    Text("Photos will be moved to the \"Recently Deleted\" folder in Photos. You have 30 days to recover them.\n\n\(protectedSimilarCount) protected group\(protectedSimilarCount == 1 ? "" : "s") will be kept.")
                } else {
                    Text("Photos will be moved to the \"Recently Deleted\" folder in Photos. You have 30 days to recover them.")
                }
            }
        }
    }

    /// Removes all duplicates in the given groups and transitions to summary.
    /// Deletion happens immediately since user already confirmed via dialog.
    private func removeDuplicatesBatch(groups: [GroupInfo]) {
        guard let appState = appState else { return }

        // Perform deletion asynchronously, then transition to summary only if confirmed
        Task { @MainActor in
            // Delete immediately - user already confirmed via SwiftUI dialog
            // Photos will show its own confirmation dialog
            let result = await viewModel.deleteBatchImmediately(groups: groups)

            // Only navigate if user confirmed Photos deletion (not cancelled)
            if !result.wasCancelled {
                appState.journey.showToastOnSummary = true
                appState.recordDeletions(count: result.photosDeleted)
                appState.journey.transition(to: .postRunSummary)
            }
        }
    }

    // MARK: - Empty State

    @ViewBuilder
    private var emptyStateView: some View {
        VStack {
            Text("Loading...")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PDTokens.Colors.background)
    }

    // MARK: - Helper Methods

    /// Formats a count as a string (e.g., "245 photos").
    private func formatCount(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let formattedNumber = formatter.string(from: NSNumber(value: count)) ?? "\(count)"
        return "\(formattedNumber) photos"
    }

    /// Formats a group count as a string (e.g., "143 groups").
    private func formatGroupCount(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let formattedNumber = formatter.string(from: NSNumber(value: count)) ?? "\(count)"
        return "\(formattedNumber) groups"
    }

    /// Formats bytes as a human-readable string (e.g., "1.5 GB").
    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

// MARK: - Previews

#Preview("Results Summary") {
    ResultsSummaryView()
        .environment(AppState())
}
