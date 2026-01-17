import SwiftUI
import Photos
import PhotoDedupCore

// MARK: - ContentView

/// Main content view for the Photo Dedup application.
///
/// Uses a NavigationSplitView with:
/// - Sidebar: Navigation items (Home, Duplicates)
/// - Detail: The selected view content
struct ContentView: View {

    // MARK: - State

    /// The app view model containing all application state.
    @State private var viewModel = AppViewModel()

    /// The scan view model for managing scan operations.
    @State private var scanViewModel = ScanViewModel()

    /// The duplicates view model for the browser.
    @State private var duplicatesViewModel = DuplicatesViewModel()

    /// The currently selected navigation item.
    @State private var selectedItem: NavigationItem? = .home

    // MARK: - Body

    var body: some View {
        NavigationSplitView {
            SidebarView(
                selection: $selectedItem,
                viewModel: viewModel
            )
        } detail: {
            detailView
        }
        .navigationSplitViewStyle(.balanced)
        .task {
            await viewModel.refreshData()
            configureScanViewModel()
        }
        .alert(
            "Error",
            isPresented: $viewModel.showErrorAlert
        ) {
            Button("OK") {
                viewModel.clearError()
            }
        } message: {
            if let error = viewModel.lastError {
                Text(error.localizedDescription)
            }
        }
    }

    // MARK: - Detail View

    /// Returns the appropriate detail view for the selected navigation item.
    @ViewBuilder
    private var detailView: some View {
        switch selectedItem {
        case .home:
            HomeView(viewModel: viewModel, scanViewModel: scanViewModel)
        case .duplicates:
            DuplicatesBrowserView(viewModel: duplicatesViewModel)
                .navigationTitle("Duplicates")
        case .none:
            Text("Select an item from the sidebar")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Configuration

    /// Configures the scan view model's callbacks.
    private func configureScanViewModel() {
        scanViewModel.onScanComplete = { result in
            // Update the app view model with the scan result
            viewModel.updateScanResult(result)

            // Reload duplicates in the browser
            Task {
                await duplicatesViewModel.loadGroups()
            }
        }
    }
}

// MARK: - Preview

#Preview {
    ContentView()
        .frame(width: 800, height: 600)
}
