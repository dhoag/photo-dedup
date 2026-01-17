import SwiftUI

// MARK: - SidebarView

/// Sidebar navigation view for the Photo Dedup application.
///
/// Displays a list of navigation items with icons and optional badges.
/// The Duplicates item shows a badge with the count of duplicate groups.
struct SidebarView: View {

    // MARK: - Properties

    /// The currently selected navigation item.
    @Binding var selection: NavigationItem?

    /// The app view model for accessing duplicate count.
    var viewModel: AppViewModel

    // MARK: - Body

    var body: some View {
        List(selection: $selection) {
            ForEach(NavigationItem.allCases) { item in
                NavigationLink(value: item) {
                    Label {
                        Text(item.title)
                    } icon: {
                        Image(systemName: item.systemImage)
                    }
                    .badge(badgeValue(for: item) ?? 0)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Photo Dedup")
    }

    // MARK: - Private Methods

    /// Returns the badge value for a navigation item.
    /// - Parameter item: The navigation item to get the badge for.
    /// - Returns: The badge count, or nil if no badge should be shown.
    private func badgeValue(for item: NavigationItem) -> Int? {
        switch item {
        case .home:
            return nil
        case .duplicates:
            let count = viewModel.duplicateGroupCount
            return count > 0 ? count : nil
        }
    }
}

// MARK: - Preview

#Preview {
    SidebarView(
        selection: .constant(.home),
        viewModel: AppViewModel()
    )
    .frame(width: 200)
}
