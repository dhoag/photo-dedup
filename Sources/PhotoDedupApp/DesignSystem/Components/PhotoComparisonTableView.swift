import SwiftUI
import PhotoDedupCore

// MARK: - PhotoComparisonTableView

/// Displays a comparison table showing details for all photos in a duplicate group.
struct PhotoComparisonTableView: View {
    let comparison: PhotoComparisonResult
    let matchMode: DetectionMode

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            // Hash status indicator (prominent for understanding matches)
            hashStatusView

            // Individual photo detail cards
            ForEach(comparison.photos) { photo in
                photoDetailCard(photo)
            }
        }
    }

    // MARK: - Hash Status View

    @ViewBuilder
    private var hashStatusView: some View {
        HStack(spacing: DesignTokens.Spacing.xs) {
            Image(systemName: comparison.hashesMatch ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(comparison.hashesMatch ? DesignTokens.Colors.successMuted : DesignTokens.Colors.warningMuted)

            Text(comparison.hashesMatch ? "Hashes Match (Identical Data)" : "Hashes Differ (Different Data)")
                .font(DesignTokens.Typography.bodyMedium)
                .foregroundStyle(comparison.hashesMatch ? DesignTokens.Colors.successMuted : DesignTokens.Colors.warningMuted)
        }
        .padding(.vertical, DesignTokens.Spacing.xs)
    }

    // MARK: - Photo Detail Card

    @ViewBuilder
    private func photoDetailCard(_ photo: PhotoDetailInfo) -> some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
            // Photo header
            HStack {
                Text("Photo \(photo.photoNumber)")
                    .font(DesignTokens.Typography.bodyMedium)
                    .foregroundStyle(DesignTokens.Colors.textPrimary)

                if photo.isKeeper {
                    Text("Recommended")
                        .font(DesignTokens.Typography.meta)
                        .foregroundStyle(DesignTokens.Colors.successMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(DesignTokens.Colors.successMuted.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }

                Spacer()
            }

            // Detail rows
            detailRow(label: "Hash", value: formatHashDisplay(photo.hash), differs: !comparison.hashesMatch)
            detailRow(label: "Size", value: "\(photo.dimensions) (\(photo.megapixels))", differs: comparison.dimensionsDiffer)
            detailRow(label: "File", value: photo.fileSize, differs: comparison.fileSizesDiffer)
            detailRow(label: "Format", value: photo.format, differs: comparison.formatsDiffer)
            detailRow(label: "Date", value: photo.creationDate, differs: comparison.datesDiffer)

            // Data quality row (if any issues)
            if !photo.dataQualityIssues.isEmpty {
                detailRow(
                    label: "Quality",
                    value: photo.dataQualityIssues.joined(separator: ", "),
                    differs: true,
                    isWarning: true
                )
            } else if comparison.hasQualityIssues {
                // Show OK when other photos have issues
                detailRow(label: "Quality", value: "OK", differs: false)
            }
        }
        .padding(DesignTokens.Spacing.sm)
        .background(photo.isKeeper ? DesignTokens.Colors.successMuted.opacity(0.05) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
        .overlay(
            RoundedRectangle(cornerRadius: DesignTokens.Radius.sm)
                .stroke(DesignTokens.Colors.divider, lineWidth: 1)
        )
    }

    // MARK: - Detail Row

    @ViewBuilder
    private func detailRow(label: String, value: String, differs: Bool, isWarning: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(DesignTokens.Colors.textTertiary)
                .frame(width: 50, alignment: .leading)

            Text(value)
                .font(DesignTokens.Typography.meta)
                .foregroundStyle(valueColor(differs: differs, isWarning: isWarning))

            Spacer()
        }
    }

    // MARK: - Helpers

    private func formatHashDisplay(_ hash: String?) -> String {
        guard let hash = hash, hash.count >= 12 else {
            return hash ?? "Not computed"
        }
        let prefix = String(hash.prefix(6))
        let suffix = String(hash.suffix(6))
        return "\(prefix)...\(suffix)"
    }

    private func valueColor(differs: Bool, isWarning: Bool) -> Color {
        if isWarning {
            return DesignTokens.Colors.warningMuted
        }
        return differs ? DesignTokens.Colors.textSecondary : DesignTokens.Colors.textPrimary
    }
}

// MARK: - Preview

#Preview("PhotoComparisonTableView") {
    let mockPhotos = [
        PhotoDetailInfo(
            id: "1",
            photoNumber: 1,
            isKeeper: true,
            hash: "abc123def456abc123def456abc123def456abc123def456abc123def456abc1",
            dimensions: "4032 x 3024",
            megapixels: "12.2 MP",
            fileSize: "4.5 MB",
            format: "HEIC/JPEG",
            creationDate: "Jan 15, 2024",
            dataQualityIssues: []
        ),
        PhotoDetailInfo(
            id: "2",
            photoNumber: 2,
            isKeeper: false,
            hash: "xyz789xyz789xyz789xyz789xyz789xyz789xyz789xyz789xyz789xyz789xyz7",
            dimensions: "4032 x 3024",
            megapixels: "12.2 MP",
            fileSize: "2.1 MB",
            format: "HEIC/JPEG",
            creationDate: "Jan 15, 2024",
            dataQualityIssues: ["Thumbnail used"]
        )
    ]

    let comparison = PhotoComparisonResult(
        photos: mockPhotos,
        hashesMatch: false,
        dimensionsDiffer: false,
        fileSizesDiffer: true,
        formatsDiffer: false,
        datesDiffer: false,
        hasQualityIssues: true
    )

    PhotoComparisonTableView(comparison: comparison, matchMode: .full)
        .padding()
        .frame(width: 320)
        .background(DesignTokens.Colors.surface)
}
