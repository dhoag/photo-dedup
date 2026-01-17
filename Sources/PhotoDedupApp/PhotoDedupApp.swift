import SwiftUI
import PhotoDedupCore

// MARK: - PhotoDedupApp

/// Main entry point for the Photo Dedup macOS application.
///
/// This application helps users find and remove duplicate photos from their
/// macOS Photos library using exact hash matching and visual similarity detection.
@main
struct PhotoDedupApp: App {

    // MARK: - Body

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(
                    minWidth: 800,
                    minHeight: 600
                )
        }
        .windowStyle(.automatic)
        .windowResizability(.contentMinSize)
        .commands {
            // Add app-specific commands
            CommandGroup(replacing: .appInfo) {
                Button("About Photo Dedup") {
                    NSApplication.shared.orderFrontStandardAboutPanel(
                        options: [
                            .applicationName: "Photo Dedup",
                            .applicationVersion: PhotoDedupCore.version,
                            .credits: NSAttributedString(
                                string: "Find and remove duplicate photos from your library."
                            )
                        ]
                    )
                }
            }
        }
        .defaultSize(width: 1000, height: 700)
    }
}
