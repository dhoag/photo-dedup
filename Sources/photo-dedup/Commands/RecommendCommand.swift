import ArgumentParser
import Foundation
import PhotoDedupCore

/// Prints keeper recommendations from stored embeddings. Saves and deletes nothing.
struct RecommendCommand: AsyncParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "recommend",
        abstract: "Show which similar photos would be kept, and why. Changes nothing."
    )

    @Option(name: .long, help: "Similarity threshold (0.0-1.0).")
    var threshold: Double = 0.95

    @Option(name: .long, help: "Path to an index database. Defaults to the app's index.")
    var database: String?

    @Option(name: .long, help: "Show at most this many groups.")
    var limit: Int?

    @Flag(name: .long, help: "Show only groups whose dates differ by more than a day.")
    var dateConflicts = false

    @MainActor
    mutating func run() async throws {
        let index = database.map(DatabaseManager.init(databasePath:)) ?? .shared
        try index.open()
        defer { index.close() }

        let currentIds = try await PhotoLibraryManager.shared.fetchAllPhotoIds()
        let photos = try index.fetchAllPhotos().filter { currentIds.contains($0.id) && $0.embedding != nil }
        let photosById = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) })

        var groups = SimilarityEngine.shared
            .findSimilarGroups(embeddings: photosById.compactMapValues(\.embedding), threshold: Float(threshold))
            .map { $0.compactMap { photosById[$0] } }
        if dateConflicts {
            groups = groups.filter { group in
                let dates = group.compactMap(\.createdAt)
                return (dates.max() ?? .distantPast).timeIntervalSince(dates.min() ?? .distantPast) > 86400
            }
        }
        groups = Array(groups.prefix(limit ?? groups.count))

        let recommender = KeeperRecommender()
        var multipleKeepers = 0
        for (number, group) in groups.enumerated() {
            let candidates = await recommender.candidates(for: group, areExactCopies: false)
            let recommendation = recommender.recommend(candidates, photos: group, areExactCopies: false)
            if recommendation.keepers.count > 1 { multipleKeepers += 1 }

            print("Group \(number + 1)")
            for candidate in candidates {
                print(describe(candidate, in: candidates, reason: recommendation.reason(for: candidate.id)))
            }
        }
        print("\(groups.count) groups, \(multipleKeepers) with more than one keeper. Nothing was changed.")
    }

    private func describe(_ photo: KeeperCandidate, in group: [KeeperCandidate], reason: String?) -> String {
        let bestMatch = group.filter { $0.id != photo.id }
            .compactMap { other in photo.signature.flatMap { mine in other.signature.map(mine.match) } }
            .max()
        let columns = [
            reason == nil ? "  -   " : "  KEEP",
            format(photo.date),
            "file:" + format(photo.fileDate ?? photo.digitizedDate),
            String(format: "%5.1fMP", Double(photo.pixelCount) / 1_000_000),
            "\(photo.fileSize)B",
            "match:" + (bestMatch.map { String(format: "%.4f", $0) } ?? "-"),
            "face:" + format(photo.faceQuality),
            "aesthetic:" + format(photo.aesthetics),
            photo.uniformTypeIdentifier ?? "-",
            reason.map { "<- \($0)" } ?? ""
        ]
        return columns.joined(separator: "  ")
    }

    private func format(_ date: Date?) -> String {
        guard let date else { return "none" }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    private func format(_ score: Double?) -> String {
        score.map { String(format: "%.2f", $0) } ?? "-"
    }
}
