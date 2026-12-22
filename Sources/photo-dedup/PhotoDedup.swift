import ArgumentParser
import PhotoDedupCore

@main
struct PhotoDedup: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "photo-dedup",
        abstract: "Find and remove duplicate photos from your Mac Photos library.",
        version: PhotoDedupCore.version,
        subcommands: [ScanCommand.self, StatusCommand.self, ReportCommand.self, ReviewCommand.self, RecommendCommand.self, EstimateDateCommand.self, CleanCommand.self]
    )
}
