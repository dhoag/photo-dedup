import SwiftUI
import Photos
import AppKit

// MARK: - Screen Views
// These views provide the UI for each stage of the Photo Dedup journey.

// MARK: - WelcomeView

/// Welcome screen - First launch safety and scope selection.
/// Stage 0: Establish safety and user control.
struct WelcomeView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - Body

    var body: some View {
        if let appState {
            @Bindable var journey = appState.journey

            VStack(spacing: 0) {
                Spacer()

                // Header section
                headerSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                // Safety bullets
                safetyBulletsSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                // Scan type selection
                scanTypeSection(journey: journey)

                Spacer()

                // Continue button
                footerSection(appState: appState)
            }
            .padding(PDTokens.Spacing.xl)
            .frame(minWidth: 900, minHeight: 600)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PDTokens.Colors.background)
        } else {
            emptyStateView
        }
    }

    // MARK: - Header Section

    @ViewBuilder
    private var headerSection: some View {
        VStack(spacing: PDTokens.Spacing.md) {
            Text("Photo Dedup")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)

            Text("Clean up duplicate photos — safely")
                .font(PDTokens.Typography.section)
                .foregroundColor(PDTokens.Colors.textSecondary)
        }
    }

    // MARK: - Safety Bullets Section

    @ViewBuilder
    private var safetyBulletsSection: some View {
        VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
            safetyBulletRow("Never deletes originals")
            safetyBulletRow("Undo is supported")
            safetyBulletRow("You stay in control")
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
    }

    @ViewBuilder
    private func safetyBulletRow(_ text: String) -> some View {
        HStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: PDTokens.Typography.sizeSection))
                .foregroundColor(PDTokens.Colors.successMuted)

            Text(text)
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Scan Type Section

    @ViewBuilder
    private func scanTypeSection(journey: JourneyStateManager) -> some View {
        VStack(alignment: .leading, spacing: PDTokens.Spacing.md) {
            Text("What to scan for:")
                .font(PDTokens.Typography.bodyMedium)
                .foregroundColor(PDTokens.Colors.textSecondary)

            VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
                scanTypeToggle(
                    label: "Easy duplicates (exact matches)",
                    scanType: .easy,
                    journey: journey
                )

                scanTypeToggle(
                    label: "Similar photos (visual match)",
                    scanType: .similar,
                    journey: journey
                )
            }
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
    }

    @ViewBuilder
    private func scanTypeToggle(
        label: String,
        scanType: ScanType,
        journey: JourneyStateManager
    ) -> some View {
        Toggle(isOn: Binding(
            get: { journey.scanTypes.contains(scanType) },
            set: { isSelected in
                if isSelected {
                    journey.scanTypes.insert(scanType)
                } else {
                    // Ensure at least one type is selected
                    if journey.scanTypes.count > 1 {
                        journey.scanTypes.remove(scanType)
                    }
                }
            }
        )) {
            Text(label)
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
        .toggleStyle(.checkbox)
    }

    // MARK: - Footer Section

    @ViewBuilder
    private func footerSection(appState: AppState) -> some View {
        HStack {
            Spacer()

            Button("Start Scan") {
                // Set auto-start flag and transition to scanning stage
                appState.scanState.shouldAutoStartScan = true
                appState.journey.transition(to: .scanning)
            }
            .pdPrimary()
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
}

// MARK: - ScanProgressView

/// Scan progress screen - Shows scan status with meaningful progress.
/// Stage 1: Transparency during scanning.
///
/// User must explicitly click "Start Scan" to begin - the scan does NOT auto-start.
struct ScanProgressView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - State

    @State private var scanViewModel = ScanViewModel()
    @State private var hasStarted = false

    // MARK: - Constants

    private let steps = [
        "Preparing photos",
        "Analyzing visual similarity",
        "Grouping duplicates"
    ]

    // MARK: - Body

    var body: some View {
        if let appState {
            VStack(spacing: 0) {
                Spacer()

                // Title
                titleSection

                Spacer()
                    .frame(height: PDTokens.Spacing.xl)

                if hasStarted {
                    // Progress stepper (only after scan starts)
                    progressStepperSection

                    Spacer()
                        .frame(height: PDTokens.Spacing.lg)

                    // Progress details
                    progressDetailsSection

                    Spacer()
                        .frame(height: PDTokens.Spacing.lg)

                    // Helper text
                    helperTextSection
                } else {
                    // Pre-scan info
                    preScanInfoSection(appState: appState)
                }

                Spacer()

                // Footer buttons
                footerSection(appState: appState)
            }
            .padding(PDTokens.Spacing.xl)
            .frame(minWidth: 1000, minHeight: 600)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PDTokens.Colors.background)
            .task {
                // Auto-start scan if flag is set (from WelcomeView's Start Scan button)
                if appState.scanState.shouldAutoStartScan && !hasStarted {
                    appState.scanState.shouldAutoStartScan = false
                    await startScan(appState: appState)
                }
            }
        } else {
            emptyStateView
        }
    }

    // MARK: - Title Section

    @ViewBuilder
    private var titleSection: some View {
        VStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: hasStarted ? "magnifyingglass" : "photo.stack")
                .font(.system(size: 48))
                .foregroundColor(PDTokens.Colors.accent)

            Text(hasStarted ? "Scanning your library" : "Ready to scan")
                .font(PDTokens.Typography.title)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Pre-Scan Info Section

    @ViewBuilder
    private func preScanInfoSection(appState: AppState) -> some View {
        VStack(spacing: PDTokens.Spacing.lg) {
            // Scan type summary
            VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
                Text("Scan configuration:")
                    .font(PDTokens.Typography.bodyMedium)
                    .foregroundColor(PDTokens.Colors.textSecondary)

                if appState.journey.scanTypes.contains(.easy) {
                    HStack(spacing: PDTokens.Spacing.sm) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(PDTokens.Colors.successMuted)
                        Text("Easy duplicates (exact matches)")
                            .font(PDTokens.Typography.body)
                            .foregroundColor(PDTokens.Colors.textPrimary)
                    }
                }

                if appState.journey.scanTypes.contains(.similar) {
                    HStack(spacing: PDTokens.Spacing.sm) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(PDTokens.Colors.successMuted)
                        Text("Similar photos (visual match)")
                            .font(PDTokens.Typography.body)
                            .foregroundColor(PDTokens.Colors.textPrimary)
                    }
                }
            }
            .padding(PDTokens.Spacing.lg)
            .frame(maxWidth: 400, alignment: .leading)
            .background(PDTokens.Colors.surface)
            .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))

            Text("Click Start Scan when you're ready.")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textTertiary)
        }
    }

    // MARK: - Progress Stepper Section

    @ViewBuilder
    private var progressStepperSection: some View {
        VStack(spacing: PDTokens.Spacing.lg) {
            ProgressStepper(
                steps: steps,
                activeStepIndex: activeStepIndex,
                percentByStep: percentByStep
            )
        }
        .padding(PDTokens.Spacing.lg)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
        .frame(maxWidth: 400)
    }

    // MARK: - Progress Details Section

    @ViewBuilder
    private var progressDetailsSection: some View {
        if let progress = scanViewModel.progress {
            VStack(spacing: PDTokens.Spacing.sm) {
                // Overall progress bar
                ProgressView(value: progress.progress)
                    .progressViewStyle(.linear)
                    .tint(PDTokens.Colors.accent)
                    .frame(maxWidth: 400)

                // Progress stats
                HStack {
                    Text("\(progress.processedPhotos) of \(progress.totalPhotos) photos")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textSecondary)

                    Spacer()

                    Text("\(Int(progress.progress * 100))%")
                        .font(PDTokens.Typography.metaMedium)
                        .foregroundColor(PDTokens.Colors.accent)
                        .monospacedDigit()
                }
                .frame(maxWidth: 400)

                // Estimated time remaining
                if let eta = scanViewModel.estimatedTimeRemaining {
                    Text("Estimated time remaining: \(eta)")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textTertiary)
                }
            }
        }
    }

    // MARK: - Helper Text Section

    @ViewBuilder
    private var helperTextSection: some View {
        Text("You can cancel at any time without losing your photos.")
            .font(PDTokens.Typography.body)
            .foregroundColor(PDTokens.Colors.textTertiary)
    }

    // MARK: - Footer Section

    @ViewBuilder
    private func footerSection(appState: AppState) -> some View {
        HStack(spacing: PDTokens.Spacing.md) {
            // Back/Cancel button
            Button(hasStarted ? "Cancel" : "Back") {
                if hasStarted {
                    cancelScan(appState: appState)
                } else {
                    appState.journey.transition(to: .welcome)
                }
            }
            .pdSecondary()

            if !hasStarted {
                // Start Scan button
                Button("Start Scan") {
                    Task {
                        await startScan(appState: appState)
                    }
                }
                .pdPrimary()
            }
        }
    }

    // MARK: - Empty State

    @ViewBuilder
    private var emptyStateView: some View {
        VStack {
            ProgressView()
                .progressViewStyle(.circular)
            Text("Loading...")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PDTokens.Colors.background)
    }

    // MARK: - Computed Properties

    /// Maps scan phase to step index for the ProgressStepper.
    private var activeStepIndex: Int {
        guard let progress = scanViewModel.progress else { return 0 }

        switch progress.phase {
        case .preparing, .loading:
            return 0
        case .hashing, .embedding:
            return 1
        case .grouping:
            return 2
        case .complete:
            return 3 // All steps completed
        }
    }

    /// Provides progress percentages for each step.
    private var percentByStep: [Double]? {
        guard let progress = scanViewModel.progress else { return nil }

        switch progress.phase {
        case .preparing, .loading:
            return [progress.progress, 0.0, 0.0]
        case .hashing, .embedding:
            return [1.0, progress.progress, 0.0]
        case .grouping:
            return [1.0, 1.0, progress.progress]
        case .complete:
            return [1.0, 1.0, 1.0]
        }
    }

    // MARK: - Actions

    /// Starts the scan explicitly when user clicks Start Scan.
    private func startScan(appState: AppState) async {
        hasStarted = true

        // Configure scan mode based on journey selections
        let journey = appState.journey
        if journey.scanTypes.contains(.similar) {
            scanViewModel.mode = .full
            scanViewModel.threshold = Float(journey.similarityThreshold)
        } else {
            scanViewModel.mode = .exact
        }

        // Set up completion handler
        scanViewModel.onScanComplete = { result in
            appState.completeScan(result: result)
        }

        // Start the scan
        await scanViewModel.startScan()
    }

    /// Cancels the scan and returns to welcome.
    private func cancelScan(appState: AppState) {
        scanViewModel.cancelScan()
        appState.cancelScan()
    }
}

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
        // Count groups by mode
        let easyGroups = groups.filter { $0.group.mode == .exact }
        let similarGroups = groups.filter { $0.group.mode == .full }

        // Easy: count photos that can be deleted (total - 1 per group)
        let easyPhotoCount = easyGroups.reduce(0) { $0 + max(0, $1.photos.count - 1) }
        let similarGroupCount = similarGroups.count

        HStack(spacing: PDTokens.Spacing.lg) {
            // Easy duplicates card
            StatCard(
                title: "Easy duplicates",
                value: formatCount(easyPhotoCount),
                subtext: "Exact matches",
                icon: "doc.on.doc",
                ctaPrimary: {
                    appState.enterReview(category: .easy)
                },
                ctaPrimaryLabel: "Browse Easy"
            )
            .frame(minWidth: 280, maxWidth: 320)

            // Similar photos card
            StatCard(
                title: "Similar photos",
                value: formatGroupCount(similarGroupCount),
                subtext: "Visual matches",
                icon: "photo.stack",
                ctaPrimary: {
                    appState.enterReview(category: .similar)
                },
                ctaPrimaryLabel: "Browse Similar"
            )
            .frame(minWidth: 280, maxWidth: 320)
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
}

// MARK: - DuplicateBrowserView

/// Duplicate browser - Main review interface with NavigationSplitView.
/// Stage 3: Agreement building through review.
struct DuplicateBrowserView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?

    // MARK: - State

    /// The duplicates view model
    @State private var viewModel = DuplicatesViewModel()

    /// Search text for filtering groups
    @State private var searchText = ""

    /// Selected category filter
    @State private var selectedCategory: DuplicateCategory? = nil

    /// Sidebar visibility
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    // MARK: - Computed Properties

    /// Whether sidebar is visible (bound to journey state)
    private var sidebarVisible: Bool {
        appState?.journey.sidebarVisible ?? true
    }

    /// Whether inspector is visible (bound to journey state)
    private var inspectorVisible: Bool {
        appState?.journey.inspectorVisible ?? false
    }

    /// Filtered groups based on category and search
    private var filteredGroups: [GroupInfo] {
        var groups = viewModel.groups

        // Filter by category
        if let category = selectedCategory ?? appState?.journey.currentCategory {
            switch category {
            case .easy:
                groups = groups.filter { $0.group.mode == .exact }
            case .similar:
                groups = groups.filter { $0.group.mode == .full }
            }
        }

        // Filter by search text
        if !searchText.isEmpty {
            groups = groups.filter { group in
                "Group \(group.id)".localizedCaseInsensitiveContains(searchText)
            }
        }

        return groups
    }

    /// Count of easy (exact) duplicate groups
    private var easyCount: Int {
        viewModel.groups.filter { $0.group.mode == .exact }.count
    }

    /// Count of similar groups
    private var similarCount: Int {
        viewModel.groups.filter { $0.group.mode == .full }.count
    }

    /// Currently selected group
    private var selectedGroup: GroupInfo? {
        guard let id = viewModel.selectedGroupId else { return nil }
        return viewModel.groups.first { $0.id == id }
    }

    /// Left photo for comparison (first in group)
    private var leftPhoto: PhotoInfo? {
        selectedGroup?.photos.first
    }

    /// Right photo for comparison (second in group)
    private var rightPhoto: PhotoInfo? {
        guard let photos = selectedGroup?.photos, photos.count > 1 else { return nil }
        return photos[1]
    }

    /// Metadata for left photo
    private var leftMetadata: PhotoMetadata? {
        guard let photo = leftPhoto else { return nil }
        return PhotoMetadata(
            resolution: photo.resolution,
            fileSize: photo.photo.fileSize ?? 0,
            date: photo.photo.createdAt ?? Date()
        )
    }

    /// Metadata for right photo
    private var rightMetadata: PhotoMetadata? {
        guard let photo = rightPhoto else { return nil }
        return PhotoMetadata(
            resolution: photo.resolution,
            fileSize: photo.photo.fileSize ?? 0,
            date: photo.photo.createdAt ?? Date()
        )
    }

    /// Recommendation side based on keeper
    private var recommendationSide: RecommendationSide? {
        guard let left = leftPhoto, let right = rightPhoto else { return nil }
        if left.isKeeper { return .left }
        if right.isKeeper { return .right }
        return nil
    }

    /// Inspector sections for "Why this recommendation?"
    private var inspectorSections: [InspectorSection] {
        guard let group = selectedGroup else { return [] }

        var sections: [InspectorSection] = []

        // Quality factors
        var qualityFactors: [String] = []
        if let left = leftPhoto, let right = rightPhoto {
            // Compare resolution
            let leftPixels = left.photo.pixelCount ?? 0
            let rightPixels = right.photo.pixelCount ?? 0
            if leftPixels > rightPixels {
                qualityFactors.append("Higher resolution (\(left.resolution) vs \(right.resolution))")
            } else if rightPixels > leftPixels {
                qualityFactors.append("Higher resolution (\(right.resolution) vs \(left.resolution))")
            }

            // Compare file size
            let leftSize = left.photo.fileSize ?? 0
            let rightSize = right.photo.fileSize ?? 0
            if leftSize > rightSize * 2 {
                qualityFactors.append("Larger file size indicates more detail")
            } else if rightSize > leftSize * 2 {
                qualityFactors.append("Larger file size indicates more detail")
            }

            // Compare dates
            if let leftDate = left.photo.createdAt, let rightDate = right.photo.createdAt {
                if leftDate < rightDate {
                    qualityFactors.append("Original photo (older creation date)")
                } else if rightDate < leftDate {
                    qualityFactors.append("Original photo (older creation date)")
                }
            }
        }

        if !qualityFactors.isEmpty {
            sections.append(.bullets(id: "quality", title: "Quality Factors", items: qualityFactors))
        }

        // Comparison data
        var comparisonPairs: [(key: String, value: String)] = []
        if let keeper = group.keeper {
            comparisonPairs.append(("Resolution", keeper.resolution))
            comparisonPairs.append(("File Size", keeper.formattedFileSize))
            comparisonPairs.append(("Date", keeper.formattedDate))
        }

        if !comparisonPairs.isEmpty {
            sections.append(.keyValues(id: "comparison", title: "Recommended Photo", pairs: comparisonPairs))
        }

        return sections
    }

    // MARK: - Body

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            // Sidebar
            browserSidebarView
                .navigationSplitViewColumnWidth(min: 220, ideal: 280, max: 350)
        } detail: {
            // Detail area with optional inspector
            HStack(spacing: 0) {
                // Main detail content
                browserDetailView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Inspector panel (conditionally shown)
                if inspectorVisible {
                    Divider()
                        .background(PDTokens.Colors.divider)

                    InspectorPanel(
                        sections: inspectorSections,
                        isOpen: Binding(
                            get: { appState?.journey.inspectorVisible ?? false },
                            set: { appState?.journey.inspectorVisible = $0 }
                        )
                    )
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .toast(
            isPresented: .init(
                get: { viewModel.toastManager.isShowing },
                set: { viewModel.toastManager.isShowing = $0 }
            ),
            message: viewModel.toastManager.message,
            undoAction: viewModel.toastManager.undoAction
        )
        .searchable(text: $searchText, placement: .sidebar, prompt: "Search groups...")
        .background(PDTokens.Colors.background)
        .toolbar {
            browserToolbarContent
        }
        // Keyboard shortcuts
        .onKeyPress(.upArrow) {
            navigateToPreviousGroup()
            return .handled
        }
        .onKeyPress(.downArrow) {
            navigateToNextGroup()
            return .handled
        }
        .onKeyPress("1") {
            keepLeft()
            return .handled
        }
        .onKeyPress("2") {
            keepRight()
            return .handled
        }
        .onKeyPress("s") {
            skipGroup()
            return .handled
        }
        .onKeyPress(.space) {
            launchQuickLook()
            return .handled
        }
        .task {
            await viewModel.loadGroups()
        }
        .onChange(of: sidebarVisible) { _, newValue in
            columnVisibility = newValue ? .all : .detailOnly
        }
        .alert("Error", isPresented: $viewModel.showErrorAlert) {
            Button("OK") { viewModel.clearError() }
        } message: {
            if let error = viewModel.lastError {
                Text(error.localizedDescription)
            }
        }
    }

    // MARK: - Sidebar View

    @ViewBuilder
    private var browserSidebarView: some View {
        List(selection: Binding(
            get: { viewModel.selectedGroupId },
            set: { newValue in
                if let id = newValue {
                    viewModel.selectGroup(id)
                }
            }
        )) {
            // Categories section
            Section("Categories") {
                Button {
                    selectedCategory = .easy
                } label: {
                    HStack {
                        Image(systemName: "doc.on.doc.fill")
                            .foregroundColor(PDTokens.Colors.accent)
                        Text("Easy")
                        Spacer()
                        Text("\(easyCount)")
                            .foregroundColor(PDTokens.Colors.textSecondary)
                            .font(PDTokens.Typography.meta)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(selectedCategory == .easy ? PDTokens.Colors.surface : Color.clear)

                Button {
                    selectedCategory = .similar
                } label: {
                    HStack {
                        Image(systemName: "photo.on.rectangle.angled")
                            .foregroundColor(PDTokens.Colors.warningMuted)
                        Text("Similar")
                        Spacer()
                        Text("\(similarCount)")
                            .foregroundColor(PDTokens.Colors.textSecondary)
                            .font(PDTokens.Typography.meta)
                    }
                }
                .buttonStyle(.plain)
                .listRowBackground(selectedCategory == .similar ? PDTokens.Colors.surface : Color.clear)
            }

            // Groups section
            Section("Groups") {
                if viewModel.isLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                            .scaleEffect(0.8)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                } else if filteredGroups.isEmpty {
                    Text("No groups found")
                        .foregroundColor(PDTokens.Colors.textTertiary)
                        .font(PDTokens.Typography.body)
                        .listRowBackground(Color.clear)
                } else {
                    ForEach(filteredGroups) { group in
                        BrowserGroupRow(
                            group: group,
                            thumbnailProvider: { viewModel.thumbnail(for: $0) },
                            thumbnailUpdateToken: viewModel.thumbnailUpdateToken
                        )
                        .tag(group.id)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(PDTokens.Colors.surfaceAlt)
    }

    // MARK: - Detail View

    @ViewBuilder
    private var browserDetailView: some View {
        if let group = selectedGroup {
            VStack(spacing: 0) {
                // Header
                browserGroupHeader(group)

                Divider()
                    .background(PDTokens.Colors.divider)

                // Compare canvas
                browserCompareCanvasSection
                    .padding(PDTokens.Spacing.lg)

                Spacer()

                // Decision bar
                browserDecisionBar

                // Why link
                browserWhyRecommendationLink
                    .padding(.bottom, PDTokens.Spacing.md)
            }
            .background(PDTokens.Colors.background)
        } else {
            // Empty state
            VStack(spacing: PDTokens.Spacing.md) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 64))
                    .foregroundColor(PDTokens.Colors.textTertiary)

                Text("Select a Group")
                    .font(PDTokens.Typography.title)
                    .foregroundColor(PDTokens.Colors.textPrimary)

                Text("Select a duplicate group from the sidebar to review it.")
                    .font(PDTokens.Typography.body)
                    .foregroundColor(PDTokens.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PDTokens.Colors.background)
        }
    }

    // MARK: - Group Header

    @ViewBuilder
    private func browserGroupHeader(_ group: GroupInfo) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: PDTokens.Spacing.xs / 2) {
                Text("Group \(group.id)")
                    .font(PDTokens.Typography.section)
                    .foregroundColor(PDTokens.Colors.textPrimary)

                HStack(spacing: PDTokens.Spacing.sm) {
                    // Mode badge
                    Text(group.group.mode == .exact ? "Easy" : "Similar")
                        .font(PDTokens.Typography.meta)
                        .padding(.horizontal, PDTokens.Spacing.xs)
                        .padding(.vertical, 2)
                        .background(
                            group.group.mode == .exact
                                ? PDTokens.Colors.accent.opacity(0.2)
                                : PDTokens.Colors.warningMuted.opacity(0.2)
                        )
                        .clipShape(Capsule())

                    Text("\(group.photos.count) items")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textSecondary)

                    if group.isReviewed {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(PDTokens.Colors.successMuted)
                            Text("Reviewed")
                        }
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.successMuted)
                    }
                }
            }

            Spacer()

            // Progress indicator
            Text("\(viewModel.reviewedCount)/\(viewModel.totalGroups) reviewed")
                .font(PDTokens.Typography.meta)
                .foregroundColor(PDTokens.Colors.textTertiary)
        }
        .padding(PDTokens.Spacing.md)
        .background(PDTokens.Colors.surface)
    }

    // MARK: - Compare Canvas Section

    @ViewBuilder
    private var browserCompareCanvasSection: some View {
        CompareCanvas(
            leftImage: leftPhoto.flatMap { viewModel.thumbnail(for: $0.id) },
            rightImage: rightPhoto.flatMap { viewModel.thumbnail(for: $0.id) },
            recommendation: recommendationSide,
            metaLeft: leftMetadata,
            metaRight: rightMetadata
        )
        .frame(maxHeight: 500)
    }

    // MARK: - Decision Bar

    @ViewBuilder
    private var browserDecisionBar: some View {
        HStack(spacing: PDTokens.Spacing.md) {
            Spacer()

            // Keep Left button
            Button {
                keepLeft()
            } label: {
                HStack(spacing: PDTokens.Spacing.sm) {
                    Text("Keep Left")
                        .font(PDTokens.Typography.bodyMedium)

                    Text("1")
                        .font(PDTokens.Typography.meta)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, PDTokens.Spacing.lg)
                .padding(.vertical, PDTokens.Spacing.sm)
            }
            .pdPrimary()

            // Keep Right button
            Button {
                keepRight()
            } label: {
                HStack(spacing: PDTokens.Spacing.sm) {
                    Text("Keep Right")
                        .font(PDTokens.Typography.bodyMedium)

                    Text("2")
                        .font(PDTokens.Typography.meta)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.2))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, PDTokens.Spacing.lg)
                .padding(.vertical, PDTokens.Spacing.sm)
            }
            .pdSecondary()

            // Skip button
            Button {
                skipGroup()
            } label: {
                HStack(spacing: PDTokens.Spacing.sm) {
                    Text("Skip")
                        .font(PDTokens.Typography.bodyMedium)

                    Text("S")
                        .font(PDTokens.Typography.meta)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(PDTokens.Colors.divider)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(.horizontal, PDTokens.Spacing.lg)
                .padding(.vertical, PDTokens.Spacing.sm)
            }
            .pdTertiary()

            Spacer()

            // Clean button - behavior depends on Trust Mode
            Button {
                let result: DuplicatesViewModel.CleanupResult
                if appState?.journey.trustModeEnabled == true {
                    // Trust mode: clean all reviewed groups (or current if none reviewed)
                    result = viewModel.cleanAllReviewedGroups()
                } else {
                    // Normal mode: clean current group only
                    result = viewModel.cleanCurrentGroup()
                }
                // If all groups are cleaned, navigate to post-run summary
                if result.wasLastGroup {
                    appState?.journey.transition(to: .postRunSummary)
                }
            } label: {
                Group {
                    if appState?.journey.trustModeEnabled == true {
                        Text("Clean \(viewModel.reviewedCount) (\(viewModel.formattedDeletionSize))")
                    } else {
                        Text("Clean")
                    }
                }
                .font(PDTokens.Typography.bodyMedium)
                .padding(.horizontal, PDTokens.Spacing.lg)
                .padding(.vertical, PDTokens.Spacing.sm)
            }
            .pdPrimary()
            // Never disabled - always able to clean current selection
        }
        .padding(PDTokens.Spacing.md)
        .background(PDTokens.Colors.surface)
    }

    // MARK: - Why Recommendation Link

    @ViewBuilder
    private var browserWhyRecommendationLink: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                appState?.journey.inspectorVisible.toggle()
            }
        } label: {
            HStack(spacing: PDTokens.Spacing.xs) {
                Image(systemName: "questionmark.circle")
                Text("Why this recommendation?")
            }
            .font(PDTokens.Typography.body)
            .foregroundColor(PDTokens.Colors.accent)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var browserToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                appState?.journey.sidebarVisible.toggle()
            } label: {
                Image(systemName: "sidebar.left")
            }
            .keyboardShortcut("l", modifiers: .command)
            .help("Toggle Sidebar (Cmd+L)")
        }

        ToolbarItem(placement: .primaryAction) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    appState?.journey.inspectorVisible.toggle()
                }
            } label: {
                Image(systemName: inspectorVisible ? "info.circle.fill" : "info.circle")
            }
            .keyboardShortcut("i", modifiers: .command)
            .help("Toggle Inspector (Cmd+I)")
        }
    }

    // MARK: - Actions

    private func keepLeft() {
        guard let leftPhoto = leftPhoto else { return }
        viewModel.swapKeeper(to: leftPhoto.id)
        appState?.recordReview(acceptedRecommendation: recommendationSide == .left)
        viewModel.confirmGroup()
    }

    private func keepRight() {
        guard let rightPhoto = rightPhoto else { return }
        viewModel.swapKeeper(to: rightPhoto.id)
        appState?.recordReview(acceptedRecommendation: recommendationSide == .right)
        viewModel.confirmGroup()
    }

    private func skipGroup() {
        viewModel.skipGroup()
    }

    private func navigateToPreviousGroup() {
        viewModel.moveToPreviousGroup()
    }

    private func navigateToNextGroup() {
        viewModel.moveToNextGroup()
    }

    private func launchQuickLook() {
        guard let photo = leftPhoto, let asset = photo.asset else { return }

        // Get the photo path and launch Quick Look using qlmanage
        let resources = PHAssetResource.assetResources(for: asset)
        if let resource = resources.first {
            let filename = resource.originalFilename

            // Create a temp directory to export the photo for Quick Look
            let tempDir = FileManager.default.temporaryDirectory
            let tempURL = tempDir.appendingPathComponent(filename)

            // Request the resource data
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true

            PHAssetResourceManager.default().writeData(for: resource, toFile: tempURL, options: options) { error in
                if error == nil {
                    DispatchQueue.main.async {
                        let task = Process()
                        task.launchPath = "/usr/bin/qlmanage"
                        task.arguments = ["-p", tempURL.path]
                        try? task.run()
                    }
                }
            }
        }
    }
}

// MARK: - Browser Group Row

/// A row in the sidebar showing a group summary
private struct BrowserGroupRow: View {
    let group: GroupInfo
    let thumbnailProvider: (String) -> NSImage?
    let thumbnailUpdateToken: Int

    var body: some View {
        let _ = thumbnailUpdateToken

        HStack(spacing: PDTokens.Spacing.sm) {
            // Thumbnail
            groupThumbnailView
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.sm / 2))

            VStack(alignment: .leading, spacing: 2) {
                Text("Group \(group.id)")
                    .font(PDTokens.Typography.body)
                    .foregroundColor(PDTokens.Colors.textPrimary)

                HStack(spacing: 4) {
                    Text(group.group.mode == .exact ? "Easy" : "Similar")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(
                            group.group.mode == .exact
                                ? PDTokens.Colors.accent
                                : PDTokens.Colors.warningMuted
                        )

                    Text("\(group.photos.count)")
                        .font(PDTokens.Typography.meta)
                        .foregroundColor(PDTokens.Colors.textTertiary)

                    if group.isReviewed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10))
                            .foregroundColor(PDTokens.Colors.successMuted)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var groupThumbnailView: some View {
        if let firstPhoto = group.photos.first,
           let thumbnail = thumbnailProvider(firstPhoto.id) {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Rectangle()
                .fill(PDTokens.Colors.surfaceAlt)
                .overlay {
                    Image(systemName: "photo")
                        .font(.system(size: 14))
                        .foregroundColor(PDTokens.Colors.textTertiary)
                }
        }
    }
}

// Note: TrustDashboardView has been moved to TrustDashboardView.swift
// Note: PostRunSummaryView has been moved to PostRunSummaryView.swift

// MARK: - TrustOfferView

/// Trust Mode offer sheet - Invitation to enable Trust Mode.
/// Stage 4: Ask, don't push. Modal sheet presented when user shows engagement.
struct TrustOfferView: View {

    // MARK: - Environment

    @Environment(AppState.self) private var appState: AppState?
    @Environment(\.dismiss) private var dismiss

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            // Top spacing
            Spacer()
                .frame(height: PDTokens.Spacing.xl)

            // Icon
            trustOfferIcon

            Spacer()
                .frame(height: PDTokens.Spacing.lg)

            // Title
            trustOfferTitle

            Spacer()
                .frame(height: PDTokens.Spacing.md)

            // Body text
            trustOfferBodyText

            Spacer()
                .frame(height: PDTokens.Spacing.xl)

            // Safety bullets
            trustOfferSafetyBullets

            Spacer()

            // Action buttons
            trustOfferButtons

            Spacer()
                .frame(height: PDTokens.Spacing.xl)
        }
        .padding(.horizontal, PDTokens.Spacing.xl)
        .frame(width: 500, height: 400)
        .background(PDTokens.Colors.background)
    }

    // MARK: - Icon

    @ViewBuilder
    private var trustOfferIcon: some View {
        ZStack {
            Circle()
                .fill(PDTokens.Colors.accent.opacity(0.15))
                .frame(width: 80, height: 80)

            Image(systemName: "bolt.shield.fill")
                .font(.system(size: 36))
                .foregroundColor(PDTokens.Colors.accent)
        }
    }

    // MARK: - Title

    @ViewBuilder
    private var trustOfferTitle: some View {
        Text("Want to speed things up next time?")
            .font(PDTokens.Typography.title)
            .foregroundColor(PDTokens.Colors.textPrimary)
            .multilineTextAlignment(.center)
    }

    // MARK: - Body Text

    @ViewBuilder
    private var trustOfferBodyText: some View {
        VStack(spacing: PDTokens.Spacing.sm) {
            Text("Trust Mode can automatically remove exact duplicates and apply the same choices you've made.")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textSecondary)
                .multilineTextAlignment(.center)

            Text("You can review or undo at any time.")
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, PDTokens.Spacing.md)
    }

    // MARK: - Safety Bullets

    @ViewBuilder
    private var trustOfferSafetyBullets: some View {
        VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
            trustOfferSafetyRow("Removes exact duplicates")
            trustOfferSafetyRow("Keeps the best photo")
            trustOfferSafetyRow("Review or undo anytime")
        }
        .padding(PDTokens.Spacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PDTokens.Colors.surface)
        .clipShape(RoundedRectangle(cornerRadius: PDTokens.Radius.md))
    }

    @ViewBuilder
    private func trustOfferSafetyRow(_ text: String) -> some View {
        HStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18))
                .foregroundColor(PDTokens.Colors.successMuted)

            Text(text)
                .font(PDTokens.Typography.body)
                .foregroundColor(PDTokens.Colors.textPrimary)
        }
    }

    // MARK: - Action Buttons

    @ViewBuilder
    private var trustOfferButtons: some View {
        HStack(spacing: PDTokens.Spacing.md) {
            // Not Now button (secondary)
            Button {
                appState?.dismissTrustOffer()
                dismiss()
            } label: {
                Text("Not Now")
                    .font(PDTokens.Typography.bodyMedium)
                    .foregroundColor(PDTokens.Colors.textSecondary)
                    .padding(.horizontal, PDTokens.Spacing.lg)
                    .padding(.vertical, PDTokens.Spacing.sm)
            }
            .pdSecondary()

            // Enable Trust Mode button (primary)
            Button {
                appState?.acceptTrustMode()
                dismiss()
            } label: {
                Text("Enable Trust Mode")
                    .font(PDTokens.Typography.bodyMedium)
                    .foregroundColor(.white)
                    .padding(.horizontal, PDTokens.Spacing.lg)
                    .padding(.vertical, PDTokens.Spacing.sm)
            }
            .pdPrimary()
        }
    }
}

// MARK: - Previews

#Preview("Welcome") {
    WelcomeView()
        .environment(AppState())
}

#Preview("Scan Progress") {
    ScanProgressView()
        .environment(AppState())
}

#Preview("Results Summary") {
    ResultsSummaryView()
        .environment(AppState())
}

#Preview("Duplicate Browser") {
    DuplicateBrowserView()
        .environment(AppState())
}

// Note: Trust Dashboard and Post Run Summary previews are in their respective files

#Preview("Trust Offer") {
    TrustOfferView()
        .environment(AppState())
}
