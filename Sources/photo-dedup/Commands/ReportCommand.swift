import ArgumentParser
import Foundation
import PhotoDedupCore

/// Reports duplicate groups found during the last scan.
struct ReportCommand: AsyncParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "report",
        abstract: "Display duplicate groups found during the last scan."
    )

    // MARK: - Output Format

    /// Supported output formats for the report.
    enum OutputFormat: String, ExpressibleByArgument, CaseIterable {
        case table
        case json
        case csv
    }

    // MARK: - Arguments

    @Option(name: .long, help: "Output format: table, json, or csv (default: table).")
    var format: OutputFormat = .table

    @Option(name: .long, help: "Write output to a file instead of stdout.")
    var output: String?

    // MARK: - Run

    @MainActor
    mutating func run() async throws {
        let database = DatabaseManager.shared

        // Open database
        guard openDatabaseIfExists(database) else {
            printError("No scan results found. Run 'photo-dedup scan' first.")
            throw ExitCode.failure
        }

        do {
            // Fetch duplicate groups
            let groups = try database.fetchAllDuplicateGroups()

            // Fetch all photos for metadata lookup
            let photos = try database.fetchAllPhotos()
            let photoDict = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })

            // Generate report
            let report = generateReport(groups: groups, photos: photoDict)

            // Output the report
            try outputReport(report)

        } catch {
            printError("Failed to generate report: \(error.localizedDescription)")
            throw ExitCode.failure
        }
    }

    // MARK: - Database Access

    private func openDatabaseIfExists(_ database: DatabaseManager) -> Bool {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first!

        let dbPath = applicationSupport
            .appendingPathComponent("photo-dedup")
            .appendingPathComponent("index.db")

        guard FileManager.default.fileExists(atPath: dbPath.path) else {
            return false
        }

        do {
            try database.open()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Report Generation

    private func generateReport(groups: [DuplicateGroup], photos: [String: Photo]) -> ReportData {
        var reportGroups: [ReportGroup] = []

        for group in groups {
            var groupPhotos: [ReportPhoto] = []

            // Keepers first
            for photo in group.members.filter(\.isKeeper).compactMap({ photos[$0.photoId] }) {
                groupPhotos.append(ReportPhoto(
                    photoId: photo.id,
                    isKeeper: true,
                    resolution: formatResolution(photo),
                    fileSize: photo.fileSize ?? 0,
                    fileSizeFormatted: Formatting.formatBytes(photo.fileSize ?? 0),
                    date: photo.createdAt,
                    dateFormatted: formatDateShort(photo.createdAt)
                ))
            }

            // Then duplicates to delete
            for member in group.duplicatesToDelete {
                if let photo = photos[member.photoId] {
                    groupPhotos.append(ReportPhoto(
                        photoId: photo.id,
                        isKeeper: false,
                        resolution: formatResolution(photo),
                        fileSize: photo.fileSize ?? 0,
                        fileSizeFormatted: Formatting.formatBytes(photo.fileSize ?? 0),
                        date: photo.createdAt,
                        dateFormatted: formatDateShort(photo.createdAt)
                    ))
                }
            }

            // Determine a representative filename (use short ID as proxy)
            let filename = deriveFilename(from: group.keeper?.photoId ?? group.members.first?.photoId ?? "Unknown")

            reportGroups.append(ReportGroup(
                groupId: group.groupId,
                filename: filename,
                copyCount: group.members.count,
                photos: groupPhotos
            ))
        }

        // Calculate summary
        let totalDuplicates = groups.reduce(0) { $0 + $1.duplicatesToDelete.count }
        let estimatedSavings = groups.reduce(Int64(0)) { sum, group in
            sum + group.duplicatesToDelete.compactMap { photos[$0.photoId]?.fileSize }.reduce(0, +)
        }

        return ReportData(
            groups: reportGroups,
            summary: ReportSummary(
                totalGroups: groups.count,
                totalDuplicates: totalDuplicates,
                estimatedSavings: estimatedSavings,
                estimatedSavingsFormatted: Formatting.formatBytes(estimatedSavings)
            )
        )
    }

    // MARK: - Output

    private func outputReport(_ report: ReportData) throws {
        let content: String

        switch format {
        case .table:
            content = renderTableFormat(report)
        case .json:
            content = try renderJSONFormat(report)
        case .csv:
            content = renderCSVFormat(report)
        }

        if let outputPath = output {
            // Write to file
            let url = URL(fileURLWithPath: outputPath)
            try content.write(to: url, atomically: true, encoding: .utf8)
            print("Report written to: \(outputPath)")
        } else {
            // Print to stdout
            print(content)
        }
    }

    // MARK: - Table Format

    private func renderTableFormat(_ report: ReportData) -> String {
        var lines: [String] = []

        if report.groups.isEmpty {
            lines.append("No duplicate groups found.")
            lines.append("")
            lines.append("Run 'photo-dedup scan' to scan for duplicates.")
            return lines.joined(separator: "\n")
        }

        for (index, group) in report.groups.enumerated() {
            // Group header
            lines.append("Group \(index + 1): \(group.filename) (\(group.copyCount) copies)")

            // Photos in group
            for photo in group.photos {
                let marker = photo.isKeeper ? "\u{2605} Keep:  " : "\u{2717} Delete:"
                let line = "  \(marker) \(photo.resolution), \(photo.fileSizeFormatted), \(photo.dateFormatted)"
                lines.append(line)
            }

            lines.append("")
        }

        // Summary
        let summary = report.summary
        lines.append("Summary: \(summary.totalGroups) duplicate group\(summary.totalGroups == 1 ? "" : "s"), " +
                    "\(summary.totalDuplicates) photo\(summary.totalDuplicates == 1 ? "" : "s") to delete, " +
                    "~\(summary.estimatedSavingsFormatted) savings")

        return lines.joined(separator: "\n")
    }

    // MARK: - JSON Format

    private func renderJSONFormat(_ report: ReportData) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let data = try encoder.encode(report)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    // MARK: - CSV Format

    private func renderCSVFormat(_ report: ReportData) -> String {
        var lines: [String] = []

        // Header
        lines.append("group_id,group_filename,photo_id,is_keeper,resolution,file_size_bytes,date")

        // Data rows
        for group in report.groups {
            for photo in group.photos {
                let dateStr = photo.date.map { ISO8601DateFormatter().string(from: $0) } ?? ""
                let row = "\(group.groupId),\"\(group.filename)\",\"\(photo.photoId)\",\(photo.isKeeper),\"\(photo.resolution)\",\(photo.fileSize),\(dateStr)"
                lines.append(row)
            }
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Formatting Helpers

    private func formatResolution(_ photo: Photo) -> String {
        guard let pixelCount = photo.pixelCount, pixelCount > 0 else {
            return "Unknown"
        }

        // For common pixel counts, guess the dimensions
        let commonResolutions: [(Int, String)] = [
            (12_000_000, "4032x3024"),   // iPhone 12 MP
            (8_000_000, "3264x2448"),    // 8 MP
            (24_000_000, "6000x4000"),   // DSLR 24 MP
            (16_000_000, "4928x3264"),   // 16 MP
            (48_000_000, "8000x6000"),   // 48 MP
        ]

        // Try to find a close match
        for (count, resolution) in commonResolutions {
            let ratio = Double(pixelCount) / Double(count)
            if ratio > 0.9 && ratio < 1.1 {
                return resolution
            }
        }

        // Fallback: compute approximate dimensions
        let megapixels = Double(pixelCount) / 1_000_000
        return String(format: "%.1f MP", megapixels)
    }

    private func formatDateShort(_ date: Date?) -> String {
        guard let date = date else { return "Unknown" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func deriveFilename(from photoId: String) -> String {
        // Photo IDs are like "12345678-ABCD-1234-EFGH-123456789012/L0/001"
        // We'll create a readable name from the first part
        let parts = photoId.split(separator: "/")
        if let first = parts.first {
            let uuidPart = String(first).prefix(8)
            return "IMG_\(uuidPart).jpg"
        }
        return "Unknown.jpg"
    }

    private func printError(_ message: String) {
        fputs("Error: \(message)\n", stderr)
    }
}

// MARK: - Report Data Models

/// Data structure for the report.
struct ReportData: Codable {
    let groups: [ReportGroup]
    let summary: ReportSummary
}

/// A group of duplicate photos in the report.
struct ReportGroup: Codable {
    let groupId: Int64
    let filename: String
    let copyCount: Int
    let photos: [ReportPhoto]
}

/// A photo entry in the report.
struct ReportPhoto: Codable {
    let photoId: String
    let isKeeper: Bool
    let resolution: String
    let fileSize: Int64
    let fileSizeFormatted: String
    let date: Date?
    let dateFormatted: String
}

/// Summary statistics for the report.
struct ReportSummary: Codable {
    let totalGroups: Int
    let totalDuplicates: Int
    let estimatedSavings: Int64
    let estimatedSavingsFormatted: String
}
