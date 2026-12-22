# Lemon Squeezy Licensing Integration Plan

## Overview

Integrate Lemon Squeezy licensing to gate batch deletion (>20 photos) and Trust Mode behind a one-time purchase (~$24.99). Free users retain full access to scanning, browsing, recommendations, and manual single-group cleanup. The license unlocks speed and convenience, not core safety features.

## Current State Analysis

**Existing Architecture:**
- `JourneyStateManager` (`Sources/PhotoDedupApp/State/JourneyState.swift`) manages Trust Mode eligibility via UserDefaults
- `DuplicatesViewModel.deleteMarked()` (`Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift:675`) handles batch deletion
- Trust Mode is already an "earned" concept based on engagement metrics
- No licensing infrastructure exists

**Key Discoveries:**
- `totalMarkedForDeletion` computed property (line 254) already tracks photos marked for deletion
- `trustModeEnabled` flag exists in both `JourneyStateManager` and `DuplicatesViewModel`
- UserDefaults persistence pattern established in `JourneyStateManager.saveState()`

## Desired End State

After implementation:
1. Free users can batch delete up to 20 photos at a time
2. Attempting to batch delete >20 photos shows an upgrade prompt
3. Trust Mode requires a valid license to enable
4. License activation is a one-time operation (works offline forever after)
5. Contextual, respectful upgrade prompts appear only when users hit limits

**Verification:**
- Build succeeds: `swift build`
- App launches and functions normally without a license
- Batch delete of ≤20 photos works for free users
- Batch delete of >20 photos shows upgrade prompt
- License activation flow works end-to-end
- Trust Mode toggle requires license

## What We're NOT Doing

- Subscription billing (one-time purchase only)
- Periodic license re-validation (offline forever)
- Gating viewing, browsing, or recommendations
- Gating undo/recovery functionality
- Time-based trials
- Daily usage tracking (just batch size limits)

## Implementation Approach

1. Add Lemon Squeezy Swift package dependency
2. Create `LicenseManager` to handle activation and state persistence
3. Gate batch deletion in `DuplicatesViewModel`
4. Gate Trust Mode in `JourneyStateManager`
5. Add minimal UI for license activation and upgrade prompts

---

## Phase 1: Add Lemon Squeezy Swift Package

### Overview
Add the `swift-lemon-squeezy-license` package as a dependency.

### Changes Required:

#### 1. Package.swift
**File**: `Package.swift`
**Changes**: Add package dependency and link to PhotoDedupApp target

```swift
// In dependencies array, add:
.package(url: "https://github.com/kevinhermawan/swift-lemon-squeezy-license.git", from: "1.0.0"),

// In PhotoDedupApp target dependencies, add:
.product(name: "LemonSqueezyLicense", package: "swift-lemon-squeezy-license"),
```

### Success Criteria:

#### Automated Verification:
- [ ] Package resolves: `swift package resolve`
- [ ] Build succeeds: `swift build`

#### Manual Verification:
- [ ] None for this phase

**Implementation Note**: After completing this phase and automated verification passes, proceed to Phase 2.

---

## Phase 2: Create LicenseManager

### Overview
Create a singleton `LicenseManager` class to manage license state, activation, and validation.

### Changes Required:

#### 1. New File: LicenseManager.swift
**File**: `Sources/PhotoDedupApp/State/LicenseManager.swift`
**Changes**: Create new file with license management logic

```swift
import Foundation
import LemonSqueezyLicense

/// Configuration for Lemon Squeezy integration.
/// IMPORTANT: Replace these values with your actual Lemon Squeezy IDs after setup.
enum LemonSqueezyConfig {
    /// Your Lemon Squeezy store ID (found in store settings)
    static let storeId: Int = 0 // TODO: Replace with actual store ID

    /// Your product ID for Photo Dedup license
    static let productId: Int = 0 // TODO: Replace with actual product ID

    /// Maximum photos allowed in a single batch delete for free users
    static let freeTierBatchLimit: Int = 20
}

/// Represents the current license state.
enum LicenseStatus: Codable, Equatable {
    case unlicensed
    case licensed(key: String, instanceId: String)

    var isLicensed: Bool {
        if case .licensed = self { return true }
        return false
    }
}

/// Manages Photo Dedup licensing via Lemon Squeezy.
/// License is permanent once activated (one-time purchase, works offline forever).
@MainActor
@Observable
final class LicenseManager {

    // MARK: - Singleton

    static let shared = LicenseManager()

    // MARK: - State

    /// Current license status
    private(set) var status: LicenseStatus = .unlicensed

    /// Whether a license operation is in progress
    private(set) var isProcessing: Bool = false

    /// Last error from license operations
    private(set) var lastError: String?

    /// Whether to show the upgrade prompt sheet
    var showUpgradePrompt: Bool = false

    /// Context message for the upgrade prompt
    var upgradePromptMessage: String = ""

    // MARK: - Computed Properties

    /// Whether the user has a valid license
    var isLicensed: Bool {
        status.isLicensed
    }

    /// Maximum batch size allowed (20 for free, unlimited for licensed)
    var maxBatchSize: Int? {
        isLicensed ? nil : LemonSqueezyConfig.freeTierBatchLimit
    }

    // MARK: - Persistence Keys

    private enum UserDefaultsKeys {
        static let licenseStatus = "license.status"
    }

    // MARK: - Lemon Squeezy Client

    @ObservationIgnored
    private let client = LemonSqueezyLicense()

    // MARK: - Initialization

    private init() {
        loadState()
    }

    // MARK: - License Operations

    /// Activates a license key.
    /// - Parameter key: The license key from Lemon Squeezy
    /// - Returns: Whether activation succeeded
    @discardableResult
    func activate(key: String) async -> Bool {
        isProcessing = true
        lastError = nil

        defer { isProcessing = false }

        do {
            // Generate a unique instance name for this machine
            let instanceName = Self.generateInstanceName()

            // Activate with Lemon Squeezy
            let response = try await client.activate(key: key, instanceName: instanceName)

            // Verify the response belongs to our product
            guard response.meta.storeId == LemonSqueezyConfig.storeId,
                  response.meta.productId == LemonSqueezyConfig.productId else {
                lastError = "This license key is not valid for Photo Dedup."
                return false
            }

            // Check if activation was successful
            guard response.activated, let instanceId = response.instance?.id else {
                lastError = response.error ?? "Activation failed. Please check your license key."
                return false
            }

            // Store the license permanently
            status = .licensed(key: key, instanceId: instanceId)
            saveState()

            return true

        } catch let error as LemonSqueezyLicenseError {
            switch error {
            case .badServerResponse:
                lastError = "Unable to connect to license server. Please check your internet connection."
            case .serverError(_, let message):
                lastError = message ?? "License activation failed. Please try again."
            }
            return false
        } catch {
            lastError = "An unexpected error occurred: \(error.localizedDescription)"
            return false
        }
    }

    /// Deactivates the current license.
    /// - Returns: Whether deactivation succeeded
    @discardableResult
    func deactivate() async -> Bool {
        guard case let .licensed(key, instanceId) = status else {
            return false
        }

        isProcessing = true
        lastError = nil

        defer { isProcessing = false }

        do {
            _ = try await client.deactivate(key: key, instanceId: instanceId)
            status = .unlicensed
            saveState()
            return true
        } catch {
            // Even if deactivation fails on server, clear local state
            // User can re-activate if needed
            status = .unlicensed
            saveState()
            return true
        }
    }

    /// Shows the upgrade prompt with a contextual message.
    /// - Parameter context: Why the upgrade is being suggested
    func promptUpgrade(context: UpgradeContext) {
        upgradePromptMessage = context.message
        showUpgradePrompt = true
    }

    /// Checks if a batch size exceeds the free tier limit.
    /// - Parameter count: Number of photos in the batch
    /// - Returns: Whether the batch exceeds the limit
    func exceedsFreeTierLimit(_ count: Int) -> Bool {
        guard let limit = maxBatchSize else { return false }
        return count > limit
    }

    // MARK: - Persistence

    private func saveState() {
        let defaults = UserDefaults.standard

        if let data = try? JSONEncoder().encode(status) {
            defaults.set(data, forKey: UserDefaultsKeys.licenseStatus)
        }
    }

    private func loadState() {
        let defaults = UserDefaults.standard

        if let data = defaults.data(forKey: UserDefaultsKeys.licenseStatus),
           let loadedStatus = try? JSONDecoder().decode(LicenseStatus.self, from: data) {
            status = loadedStatus
        }
    }

    /// Resets license state (for testing).
    func resetState() {
        status = .unlicensed
        lastError = nil
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.licenseStatus)
    }

    // MARK: - Helpers

    /// Generates a unique instance name for this machine.
    private static func generateInstanceName() -> String {
        // Use hardware UUID if available, otherwise generate one
        if let uuid = getMachineUUID() {
            return "PhotoDedup-\(uuid.prefix(8))"
        }
        return "PhotoDedup-\(UUID().uuidString.prefix(8))"
    }

    /// Gets the hardware UUID of this Mac.
    private static func getMachineUUID() -> String? {
        let platformExpert = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("IOPlatformExpertDevice")
        )

        defer { IOObjectRelease(platformExpert) }

        guard platformExpert != 0,
              let serialNumberAsCFString = IORegistryEntryCreateCFProperty(
                  platformExpert,
                  kIOPlatformUUIDKey as CFString,
                  kCFAllocatorDefault,
                  0
              )?.takeUnretainedValue() as? String else {
            return nil
        }

        return serialNumberAsCFString
    }
}

// MARK: - Upgrade Context

/// Context for upgrade prompts - provides appropriate messaging.
enum UpgradeContext {
    case batchLimitExceeded(count: Int)
    case trustModeRequiresLicense

    var message: String {
        switch self {
        case .batchLimitExceeded(let count):
            return "You have \(count) photos marked for cleanup. The free version supports batches of up to \(LemonSqueezyConfig.freeTierBatchLimit) photos.\n\nUnlock the full version for unlimited batch cleanup and Trust Mode."
        case .trustModeRequiresLicense:
            return "Trust Mode automatically applies your preferences to speed up cleanup.\n\nUnlock the full version to enable Trust Mode and unlimited batch cleanup."
        }
    }
}
```

#### 2. Add IOKit import for hardware UUID
**File**: `Sources/PhotoDedupApp/State/LicenseManager.swift`
**Changes**: Add import at top of file

```swift
import IOKit
```

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] No compiler warnings in LicenseManager.swift

#### Manual Verification:
- [ ] `LicenseManager.shared` is accessible from other files

**Implementation Note**: After completing this phase and automated verification passes, proceed to Phase 3.

---

## Phase 3: Gate Batch Deletion

### Overview
Modify `DuplicatesViewModel` to check license status before allowing batch deletion of >20 photos.

### Changes Required:

#### 1. DuplicatesViewModel.swift
**File**: `Sources/PhotoDedupApp/ViewModels/DuplicatesViewModel.swift`
**Changes**: Add license check to `deleteMarked()` method

Add property to access license manager (after line 211):
```swift
    /// License manager for checking batch limits.
    @ObservationIgnored
    private let licenseManager = LicenseManager.shared
```

Add computed property for batch limit status (after `formattedDeletionSize`, around line 266):
```swift
    /// Whether the current batch exceeds the free tier limit.
    var exceedsBatchLimit: Bool {
        licenseManager.exceedsFreeTierLimit(totalMarkedForDeletion)
    }

    /// Whether batch deletion is allowed (licensed or under limit).
    var canBatchDelete: Bool {
        licenseManager.isLicensed || !exceedsBatchLimit
    }

    /// Number of photos over the free tier limit.
    var photosOverLimit: Int {
        guard let limit = licenseManager.maxBatchSize else { return 0 }
        return max(0, totalMarkedForDeletion - limit)
    }
```

Modify `deleteMarked()` to check license (replace lines 675-743):
```swift
    /// Deletes all marked photos from eligible groups.
    /// - Normal mode: Only deletes from confirmed groups (in reviewedGroupIds)
    /// - Trust mode: Deletes from all groups (skipped groups already have markedForDeletion = false)
    /// - Free tier: Limited to 20 photos per batch
    func deleteMarked() async {
        guard totalMarkedForDeletion > 0 else { return }

        // Check license for batch limits
        if licenseManager.exceedsFreeTierLimit(totalMarkedForDeletion) {
            licenseManager.promptUpgrade(context: .batchLimitExceeded(count: totalMarkedForDeletion))
            return
        }

        isDeletingInProgress = true

        // Get IDs of groups eligible for deletion
        let eligibleGroupIds = Set(groupsEligibleForDeletion.map { $0.id })

        do {
            // Collect photos to delete only from eligible groups
            var assetsToDelete: [PHAsset] = []
            var deletionEntries: [DeletionLogEntry] = []

            for group in groups where eligibleGroupIds.contains(group.id) {
                for photo in group.photosToDelete {
                    if let asset = photo.asset {
                        assetsToDelete.append(asset)
                        deletionEntries.append(DeletionLogEntry(
                            photoId: photo.id,
                            groupId: group.id
                        ))
                    }
                }
            }

            // Delete from Photos library
            try await photoLibrary.deletePhotos(assetsToDelete)

            // Log deletions
            try database.saveDeletionLogEntries(deletionEntries)

            // Clean up database: remove deleted photos from groups and remove empty groups
            let deletedPhotoIds = deletionEntries.map { $0.photoId }
            try database.deleteGroupMembers(photoIds: deletedPhotoIds)
            try database.cleanupSingleMemberGroups()

            // Rebuild groups array to ensure SwiftUI detects changes
            let deletedPhotoIdSet = Set(deletedPhotoIds)
            var updatedGroups: [GroupInfo] = []

            for group in groups {
                // Filter out deleted photos
                let remainingPhotos = group.photos.filter { !deletedPhotoIdSet.contains($0.id) }

                // Only keep groups with at least 2 photos
                if remainingPhotos.count >= 2 {
                    var updatedGroup = group
                    updatedGroup.photos = remainingPhotos
                    updatedGroups.append(updatedGroup)
                } else {
                    // Remove this group from reviewed set
                    reviewedGroupIds.remove(group.id)
                }
            }

            // Assign new array to trigger observation
            groups = updatedGroups

            // Update selection if needed
            if let id = selectedGroupId, !groups.contains(where: { $0.id == id }) {
                selectedGroupId = groups.first?.id
            }

        } catch {
            handleError(error)
        }

        isDeletingInProgress = false
    }
```

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] No compiler errors in DuplicatesViewModel.swift

#### Manual Verification:
- [ ] Mark 15 photos for deletion, batch delete works (under limit)
- [ ] Mark 25 photos for deletion, upgrade prompt appears (over limit)
- [ ] After activating license, batch delete of 25+ photos works

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation before proceeding to Phase 4.

---

## Phase 4: Gate Trust Mode

### Overview
Modify `JourneyStateManager` to require a license for Trust Mode activation.

### Changes Required:

#### 1. JourneyStateManager.swift
**File**: `Sources/PhotoDedupApp/State/JourneyState.swift`
**Changes**: Add license check for Trust Mode

Add property to access license manager (after line 199, in UI State section):
```swift
    /// License manager reference for Trust Mode gating.
    @ObservationIgnored
    private let licenseManager = LicenseManager.shared
```

Add computed property (after `inspectorVisible`, around line 200):
```swift
    /// Whether Trust Mode can be enabled (requires license).
    var canEnableTrustMode: Bool {
        licenseManager.isLicensed
    }
```

Modify `enableTrustMode()` to check license (replace lines 384-388):
```swift
    /// Enables Trust Mode (requires license).
    /// - Returns: Whether Trust Mode was enabled
    @discardableResult
    func enableTrustMode() -> Bool {
        guard licenseManager.isLicensed else {
            licenseManager.promptUpgrade(context: .trustModeRequiresLicense)
            return false
        }

        trustModeEnabled = true
        showTrustOfferSheet = false
        saveState()
        return true
    }
```

Modify `shouldOfferTrustMode()` to still show offer but indicate license requirement (keep the existing logic, this allows showing the feature even to free users):
```swift
    // The existing shouldOfferTrustMode() logic remains unchanged.
    // Free users can see the Trust Mode offer to learn about the feature,
    // but enabling it will require a license (handled in enableTrustMode).
```

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] No compiler errors in JourneyState.swift

#### Manual Verification:
- [ ] Without license: Trust Mode offer appears, enabling shows upgrade prompt
- [ ] With license: Trust Mode enables successfully

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation before proceeding to Phase 5.

---

## Phase 5: License Activation UI

### Overview
Add UI components for license activation and upgrade prompts.

### Changes Required:

#### 1. New File: LicenseViews.swift
**File**: `Sources/PhotoDedupApp/Views/Components/LicenseViews.swift`
**Changes**: Create views for license activation and upgrade prompts

```swift
import SwiftUI

// MARK: - Upgrade Prompt Sheet

/// Sheet shown when user attempts a licensed feature without a license.
struct UpgradePromptSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var licenseManager: LicenseManager

    @State private var licenseKey: String = ""
    @State private var showActivation: Bool = false

    var body: some View {
        VStack(spacing: PDTokens.Spacing.xl) {
            // Header
            VStack(spacing: PDTokens.Spacing.sm) {
                Image(systemName: "sparkles")
                    .font(.system(size: 48))
                    .foregroundStyle(PDTokens.Colors.accent)

                Text("Unlock Full Version")
                    .font(PDTokens.Typography.title)
                    .foregroundStyle(PDTokens.Colors.textPrimary)
            }

            // Context message
            Text(licenseManager.upgradePromptMessage)
                .font(PDTokens.Typography.body)
                .foregroundStyle(PDTokens.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)

            // Benefits
            VStack(alignment: .leading, spacing: PDTokens.Spacing.sm) {
                BenefitRow(icon: "bolt.fill", text: "Unlimited batch cleanup")
                BenefitRow(icon: "checkmark.seal.fill", text: "Trust Mode automation")
                BenefitRow(icon: "infinity", text: "One-time purchase, yours forever")
            }
            .padding(.vertical, PDTokens.Spacing.md)

            // Actions
            if showActivation {
                // License key entry
                VStack(spacing: PDTokens.Spacing.md) {
                    TextField("Enter license key", text: $licenseKey)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 300)

                    if let error = licenseManager.lastError {
                        Text(error)
                            .font(PDTokens.Typography.caption)
                            .foregroundStyle(.red)
                    }

                    HStack(spacing: PDTokens.Spacing.md) {
                        Button("Cancel") {
                            showActivation = false
                            licenseKey = ""
                            licenseManager.lastError = nil
                        }
                        .buttonStyle(.bordered)

                        Button("Activate") {
                            Task {
                                if await licenseManager.activate(key: licenseKey) {
                                    dismiss()
                                }
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(licenseKey.isEmpty || licenseManager.isProcessing)
                    }
                }
            } else {
                // Purchase options
                VStack(spacing: PDTokens.Spacing.md) {
                    Button {
                        // Open Lemon Squeezy purchase page
                        if let url = URL(string: "https://your-store.lemonsqueezy.com/buy/photo-dedup") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        HStack {
                            Text("Purchase License")
                            Text("$24.99")
                                .foregroundStyle(PDTokens.Colors.textSecondary)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button("I have a license key") {
                        showActivation = true
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PDTokens.Colors.accent)

                    Button("Maybe Later") {
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PDTokens.Colors.textSecondary)
                }
            }
        }
        .padding(PDTokens.Spacing.xl)
        .frame(width: 500)
    }
}

// MARK: - Benefit Row

private struct BenefitRow: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: PDTokens.Spacing.sm) {
            Image(systemName: icon)
                .foregroundStyle(PDTokens.Colors.accent)
                .frame(width: 24)

            Text(text)
                .font(PDTokens.Typography.body)
                .foregroundStyle(PDTokens.Colors.textPrimary)
        }
    }
}

// MARK: - License Status View

/// Small status indicator for settings/menu showing license state.
struct LicenseStatusView: View {
    @Bindable var licenseManager: LicenseManager

    var body: some View {
        HStack(spacing: PDTokens.Spacing.sm) {
            Circle()
                .fill(licenseManager.isLicensed ? Color.green : PDTokens.Colors.textSecondary)
                .frame(width: 8, height: 8)

            Text(licenseManager.isLicensed ? "Licensed" : "Free Version")
                .font(PDTokens.Typography.caption)
                .foregroundStyle(PDTokens.Colors.textSecondary)
        }
    }
}

// MARK: - License Settings View

/// Full license management view for settings.
struct LicenseSettingsView: View {
    @Bindable var licenseManager: LicenseManager

    @State private var licenseKey: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: PDTokens.Spacing.lg) {
            Text("License")
                .font(PDTokens.Typography.heading)
                .foregroundStyle(PDTokens.Colors.textPrimary)

            if licenseManager.isLicensed {
                // Licensed state
                HStack {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text("Full Version Activated")
                        .foregroundStyle(PDTokens.Colors.textPrimary)
                }

                Button("Deactivate License") {
                    Task {
                        await licenseManager.deactivate()
                    }
                }
                .buttonStyle(.bordered)
                .disabled(licenseManager.isProcessing)
            } else {
                // Unlicensed state
                Text("Enter your license key to unlock the full version.")
                    .font(PDTokens.Typography.body)
                    .foregroundStyle(PDTokens.Colors.textSecondary)

                HStack {
                    TextField("License key", text: $licenseKey)
                        .textFieldStyle(.roundedBorder)

                    Button("Activate") {
                        Task {
                            await licenseManager.activate(key: licenseKey)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(licenseKey.isEmpty || licenseManager.isProcessing)
                }

                if let error = licenseManager.lastError {
                    Text(error)
                        .font(PDTokens.Typography.caption)
                        .foregroundStyle(.red)
                }

                Divider()

                Button("Purchase License") {
                    if let url = URL(string: "https://your-store.lemonsqueezy.com/buy/photo-dedup") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.link)
            }
        }
        .padding()
    }
}

// MARK: - Preview

#Preview("Upgrade Prompt") {
    UpgradePromptSheet(licenseManager: .shared)
}

#Preview("License Settings") {
    LicenseSettingsView(licenseManager: .shared)
}
```

#### 2. Wire up upgrade prompt in RootView
**File**: `Sources/PhotoDedupApp/Views/RootView.swift`
**Changes**: Add sheet modifier for upgrade prompts

Add to RootView body, after existing modifiers:
```swift
.sheet(isPresented: $licenseManager.showUpgradePrompt) {
    UpgradePromptSheet(licenseManager: licenseManager)
}
```

Add property at top of RootView:
```swift
@State private var licenseManager = LicenseManager.shared
```

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`
- [ ] No compiler errors in LicenseViews.swift or RootView.swift

#### Manual Verification:
- [ ] Upgrade prompt sheet appears when triggered
- [ ] License key entry and activation flow works
- [ ] "Purchase License" button opens URL
- [ ] "Maybe Later" dismisses the sheet

**Implementation Note**: After completing this phase and all automated verification passes, pause here for manual confirmation before proceeding to Phase 6.

---

## Phase 6: Lemon Squeezy Account Setup

### Overview
Set up Lemon Squeezy account, create product, and configure the app with real IDs.

### Steps Required:

#### 1. Create Lemon Squeezy Account
1. Go to [lemonsqueezy.com](https://lemonsqueezy.com) and create an account
2. Complete store setup (name, payment info, etc.)
3. Note your **Store ID** from Settings → Store

#### 2. Create Product
1. Go to Products → New Product
2. Configure:
   - **Name**: Photo Dedup - Full Version
   - **Price**: $24.99 (one-time)
   - **Type**: License key
3. In License Key settings:
   - **Activation limit**: 3 (allows user to activate on multiple Macs)
   - **License key length**: Default (leave as-is)
4. Save and note your **Product ID**

#### 3. Update LicenseManager Configuration
**File**: `Sources/PhotoDedupApp/State/LicenseManager.swift`
**Changes**: Replace placeholder IDs

```swift
enum LemonSqueezyConfig {
    /// Your Lemon Squeezy store ID
    static let storeId: Int = YOUR_STORE_ID  // Replace with actual ID

    /// Your product ID for Photo Dedup license
    static let productId: Int = YOUR_PRODUCT_ID  // Replace with actual ID

    /// Maximum photos allowed in a single batch delete for free users
    static let freeTierBatchLimit: Int = 20
}
```

#### 4. Update Purchase URL
**File**: `Sources/PhotoDedupApp/Views/Components/LicenseViews.swift`
**Changes**: Replace placeholder URL

```swift
// Replace this:
if let url = URL(string: "https://your-store.lemonsqueezy.com/buy/photo-dedup") {

// With your actual checkout URL from Lemon Squeezy:
if let url = URL(string: "https://YOUR_STORE.lemonsqueezy.com/checkout/buy/YOUR_PRODUCT_ID") {
```

#### 5. Test End-to-End
1. Use Lemon Squeezy's test mode to create a test purchase
2. Get the test license key from your Lemon Squeezy dashboard
3. Test activation in the app
4. Verify batch delete and Trust Mode unlock

### Success Criteria:

#### Automated Verification:
- [ ] Build succeeds: `swift build`

#### Manual Verification:
- [ ] Lemon Squeezy account created and configured
- [ ] Product created with license key enabled
- [ ] Test license key activates successfully in app
- [ ] Batch delete of >20 photos works after activation
- [ ] Trust Mode enables after activation

**Implementation Note**: This phase requires Lemon Squeezy account setup which is a manual process.

---

## Testing Strategy

### Unit Tests:
- `LicenseManager` state persistence
- `exceedsFreeTierLimit()` logic
- `LicenseStatus` encoding/decoding

### Integration Tests:
- License activation flow (requires test API key)
- Batch deletion gating

### Manual Testing Steps:
1. Fresh install - verify free tier works (scan, browse, batch ≤20)
2. Mark >20 photos, attempt batch delete - verify upgrade prompt
3. Enter invalid license key - verify error message
4. Enter valid license key - verify activation succeeds
5. Batch delete >20 photos - verify works after activation
6. Enable Trust Mode - verify works after activation
7. Quit and relaunch - verify license persists
8. Deactivate license - verify reverts to free tier

---

## Performance Considerations

- License check is synchronous (local UserDefaults read) - no performance impact
- Hardware UUID retrieval is a one-time operation during activation
- No network calls during normal operation (offline forever model)

---

## References

- Lemon Squeezy License API: https://docs.lemonsqueezy.com/guides/tutorials/license-keys
- Swift Package: https://github.com/kevinhermawan/swift-lemon-squeezy-license
- UX Research: `thoughts/shared/research/UX.md`
- Trust Mode Journey: `thoughts/shared/UX/journey.md`
