import Foundation
import Photos
import PhotoDedupCore

// MARK: - Navigation Items

/// Represents the main navigation sections in the app.
enum NavigationItem: String, CaseIterable, Identifiable {
    case home
    case duplicates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home:
            return "Home"
        case .duplicates:
            return "Duplicates"
        }
    }

    var systemImage: String {
        switch self {
        case .home:
            return "house.fill"
        case .duplicates:
            return "photo.on.rectangle.angled"
        }
    }
}

// MARK: - AppViewModel

/// Main view model for the Photo Dedup application.
///
/// This class manages:
/// - Photo library authorization state
/// - Connection to PhotoDedupCore components
/// - Duplicate detection results and scan progress
/// - UI state for navigation and display
@MainActor
@Observable
final class AppViewModel {

    // MARK: - Authorization State

    /// Current authorization status for Photos library access.
    private(set) var authorizationStatus: PHAuthorizationStatus = .notDetermined

    /// Whether the app has full or limited access to the Photos library.
    var isAuthorized: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    // MARK: - Photo Library State

    /// Total number of photos in the library.
    private(set) var photoCount: Int = 0

    // MARK: - Scan State

    /// Result from the most recent scan, if any.
    private(set) var lastScanResult: ScanResult?

    /// All duplicate groups found during scanning.
    private(set) var duplicateGroups: [DuplicateGroup] = []

    /// Whether a scan is currently in progress.
    private(set) var isScanning: Bool = false

    /// Current scan progress, if a scan is in progress.
    private(set) var scanProgress: ScanProgress?

    // MARK: - Error Handling

    /// The most recent error, if any.
    private(set) var lastError: Error?

    /// Whether to show an error alert.
    var showErrorAlert: Bool = false

    // MARK: - Core Components

    /// Photo library manager for accessing Photos.app.
    private let photoLibrary: PhotoLibraryManager

    /// Database manager for persisting scan results.
    private let database: DatabaseManager

    // MARK: - Initialization

    /// Creates an AppViewModel with the specified dependencies.
    /// - Parameters:
    ///   - photoLibrary: The photo library manager (defaults to shared instance).
    ///   - database: The database manager (defaults to shared instance).
    init(
        photoLibrary: PhotoLibraryManager = .shared,
        database: DatabaseManager = .shared
    ) {
        self.photoLibrary = photoLibrary
        self.database = database

        // Initialize with current authorization status
        self.authorizationStatus = photoLibrary.authorizationStatus
    }

    // MARK: - Authorization

    /// Checks the current authorization status for Photos library access.
    func checkAuthorization() async {
        authorizationStatus = photoLibrary.authorizationStatus

        // If authorized, update photo count
        if isAuthorized {
            photoCount = photoLibrary.fetchPhotoCount()
        }
    }

    /// Requests authorization to access the Photos library.
    ///
    /// If authorization is granted, this also updates the photo count.
    func requestAuthorization() async {
        do {
            try await photoLibrary.requestAuthorization()
            authorizationStatus = photoLibrary.authorizationStatus

            if isAuthorized {
                photoCount = photoLibrary.fetchPhotoCount()
            }
        } catch {
            handleError(error)
        }
    }

    // MARK: - Data Loading

    /// Loads the most recent scan result from the database.
    ///
    /// This reads stored scan metadata to display previous results.
    func loadLastScanResult() {
        // Note: ScanResult is not currently persisted in the database.
        // This is a placeholder for future implementation.
        // For now, lastScanResult remains nil until a scan is performed.
    }

    /// Loads all duplicate groups from the database.
    ///
    /// This populates the duplicateGroups array with previously detected duplicates.
    func loadDuplicateGroups() {
        do {
            // Ensure database is open
            if !database.isOpen {
                try database.open()
            }

            duplicateGroups = try database.fetchAllDuplicateGroups()
        } catch {
            // If database doesn't exist yet, that's fine - just no groups
            duplicateGroups = []
        }
    }

    /// Refreshes all data from the database and photo library.
    func refreshData() async {
        await checkAuthorization()
        loadDuplicateGroups()
        loadLastScanResult()
    }

    // MARK: - Computed Properties

    /// Number of duplicate groups found.
    var duplicateGroupCount: Int {
        duplicateGroups.count
    }

    /// Total number of duplicate photos (excluding keepers).
    var duplicatePhotoCount: Int {
        duplicateGroups.reduce(0) { total, group in
            total + group.duplicatesToDelete.count
        }
    }

    /// Formatted string for photo count display.
    var photoCountFormatted: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: photoCount)) ?? "\(photoCount)"
    }

    // MARK: - Scan Updates

    /// Updates the view model with a completed scan result.
    ///
    /// This method should be called when a scan completes to update
    /// the last scan result and reload duplicate groups from the database.
    ///
    /// - Parameter result: The scan result from DuplicateFinder.
    func updateScanResult(_ result: ScanResult) {
        lastScanResult = result
        loadDuplicateGroups()
    }

    // MARK: - Error Handling

    /// Records an error and prepares to show an alert.
    private func handleError(_ error: Error) {
        lastError = error
        showErrorAlert = true
    }

    /// Clears the current error state.
    func clearError() {
        lastError = nil
        showErrorAlert = false
    }
}
