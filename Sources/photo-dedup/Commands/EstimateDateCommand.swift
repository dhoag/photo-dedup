import ArgumentParser
import Foundation
import PhotoDedupCore

/// Estimates photo dates from similar photos. Reads the index only.
struct EstimateDateCommand: AsyncParsableCommand {

    static let configuration = CommandConfiguration(
        commandName: "estimate-date",
        abstract: "Estimate when a photo was taken from similar photos. Changes nothing."
    )

    @Option(name: .long, help: "ID, or the start of the ID, of the photo to date.")
    var photo: String?

    @Option(name: .customLong("validate"), help: "Measure accuracy on this many random photos.")
    var sampleSize: Int?

    @Option(name: .long, help: "Path to an index database. Defaults to the app's index.")
    var database: String?

    func validate() throws {
        guard (photo == nil) != (sampleSize == nil) else {
            throw ValidationError("Give either --photo or --validate.")
        }
    }

    @MainActor
    mutating func run() async throws {
        let index = database.map(DatabaseManager.init(databasePath:)) ?? .shared
        try index.open()
        defer { index.close() }
        let library = try index.fetchAllPhotos()

        if let photo {
            try printEstimates(for: photo, library: library, index: index)
        } else if let sampleSize {
            measureAccuracy(sampleSize: sampleSize, library: library)
        }
    }

    private func printEstimates(for prefix: String, library: [Photo], index: DatabaseManager) throws {
        guard let target = library.first(where: { $0.id.hasPrefix(prefix) }), let embedding = target.embedding else {
            throw ValidationError("No indexed photo matches '\(prefix)'.")
        }
        let members = try index.fetchAllDuplicateGroups()
            .first { group in group.members.contains { $0.photoId == target.id } }?
            .members.map(\.photoId) ?? [target.id]
        let group = library.filter { members.contains($0.id) }

        for estimate in DateEstimator().estimate(embedding: embedding, group: group, library: library) {
            let period = "\(format(estimate.earliest)) to \(format(estimate.latest))"
            let match = "best \(format(estimate.bestMatchDate)) \(Int(estimate.similarity * 100))%"
            print("\(period)  \(estimate.strength.rawValue), \(match), \(estimate.photoCount) photos")
        }
    }

    /// Hides each photo's own day, as if its date were wrong, and checks the estimates.
    private func measureAccuracy(sampleSize: Int, library: [Photo]) {
        let targets = library.filter { $0.embedding != nil && $0.createdAt != nil }.shuffled().prefix(sampleSize)
        let year: TimeInterval = 365 * 86400
        var firstCorrect = 0
        var anyCorrect = 0

        for target in targets {
            let estimates = DateEstimator().estimate(embedding: target.embedding!, group: [target], library: library)
            let hits = estimates.map { abs($0.bestMatchDate.timeIntervalSince(target.createdAt!)) <= year }
            if hits.first == true { firstCorrect += 1 }
            if hits.contains(true) { anyCorrect += 1 }
        }

        let total = max(targets.count, 1)
        print("\(targets.count) photos, best match within 1 year of the photo's date:")
        print("  First estimate: \(firstCorrect * 100 / total)%")
        print("  Any estimate:   \(anyCorrect * 100 / total)%")
    }

    private func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
