import PhotoDedupCore
import SwiftUI

/// Shows when a photo was probably taken, judged from similar photos.
struct EstimateDateButton: View {
    let photoId: String
    /// All photos of the group, in display order.
    let groupPhotos: [PhotoInfo]
    let viewModel: DuplicatesViewModel

    @State private var isShowingEstimates = false

    var body: some View {
        Button("Estimate Date") { isShowingEstimates = true }
            .help("Look for similar photos that suggest when this photo was taken")
            .sheet(isPresented: $isShowingEstimates) {
                DateEstimatesView(photoId: photoId, groupPhotos: groupPhotos, viewModel: viewModel)
            }
    }
}

struct DateEstimatesView: View {
    enum Phase {
        case loading
        case loaded([DateEstimate])
        case confirming(DateEstimate, from: [DateEstimate])
        case saving
        /// Keeps the old dates on screen so that the user can go back to them.
        case saved(Date, previous: [PhotoInfo])
        case failed(String)
    }

    let photoId: String
    let groupPhotos: [PhotoInfo]
    let viewModel: DuplicatesViewModel

    @State var phase = Phase.loading
    @State private var appliesToGroup = true
    @Environment(\.dismiss) private var dismiss

    private var photosToChange: [PhotoInfo] {
        appliesToGroup ? groupPhotos : groupPhotos.filter { $0.id == photoId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            Text("Possible Dates")
                .font(DesignTokens.Typography.section)
            content
        }
        .frame(width: 380, alignment: .leading)
        .padding(DesignTokens.Spacing.lg)
        .task {
            guard case .loading = phase else { return }
            do {
                phase = .loaded(try await viewModel.estimateDates(for: photoId))
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            progress("Looking for similar photos...")
            closeButton("Cancel")
        case .failed(let message):
            note(message)
            closeButton("Close")
        case .loaded(let estimates):
            if estimates.isEmpty {
                note("No similar photos with a usable date.")
            } else if estimates.allSatisfy({ $0.strength == .weak }) {
                note("No close matches. Treat these as hints.")
            }
            ForEach(estimates, id: \.bestMatchId) { estimate in
                DateEstimateRow(estimate: estimate, viewModel: viewModel) {
                    phase = .confirming(estimate, from: estimates)
                }
            }
            closeButton("Close")
        case .confirming(let estimate, let estimates):
            confirmation(of: estimate, from: estimates)
        case .saving:
            progress("Changing the date in Photos...")
        case .saved(let date, let previous):
            Text("Date set to \(format(date))").font(DesignTokens.Typography.bodyMedium)
            note("To go back, use Image > Adjust Date and Time in Photos. The old dates were:")
            dateList(previous)
            closeButton("Done")
        }
    }

    @ViewBuilder
    private func confirmation(of estimate: DateEstimate, from estimates: [DateEstimate]) -> some View {
        Text("Set the date to \(format(estimate.bestMatchDate))?")
            .font(DesignTokens.Typography.bodyMedium)
        if groupPhotos.count > 1 {
            Picker("Apply to", selection: $appliesToGroup) {
                Text("All \(groupPhotos.count) photos in this group").tag(true)
                Text("Only the recommended photo").tag(false)
            }
            .pickerStyle(.radioGroup)
        }
        note("Current dates:")
        dateList(photosToChange)
        note("This changes your Photos library, and iCloud Photos copies the change to your other devices. "
            + "The original files are not changed.")
        HStack {
            Spacer()
            Button("Back") { phase = .loaded(estimates) }
                .keyboardShortcut(.cancelAction)
            Button("Set Date") { save(estimate.bestMatchDate) }
        }
    }

    private func dateList(_ photos: [PhotoInfo]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(photos) { photo in
                    let number = (groupPhotos.firstIndex { $0.id == photo.id } ?? 0) + 1
                    note("Photo \(number): \(format(photo.photo.createdAt))")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: min(CGFloat(photos.count) * 20, 120))
    }

    private func closeButton(_ title: String) -> some View {
        HStack {
            Spacer()
            Button(title) { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private func progress(_ text: String) -> some View {
        HStack {
            ProgressView().controlSize(.small)
            note(text)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(DesignTokens.Typography.meta)
            .foregroundStyle(DesignTokens.Colors.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func save(_ date: Date) {
        let previous = photosToChange
        phase = .saving
        Task {
            do {
                try await viewModel.setDate(date, for: previous.map(\.id))
                phase = .saved(date, previous: previous)
            } catch {
                phase = .failed(error.localizedDescription)
            }
        }
    }

    private func format(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .shortened) ?? "not set"
    }
}

private struct DateEstimateRow: View {
    private static let thumbnailSize: CGFloat = 88

    let estimate: DateEstimate
    let viewModel: DuplicatesViewModel
    let onUseDate: () -> Void

    @State private var thumbnail: NSImage?

    var body: some View {
        HStack(alignment: .top, spacing: DesignTokens.Spacing.sm) {
            Group {
                if let thumbnail {
                    Image(nsImage: thumbnail).resizable().scaledToFill()
                } else {
                    DesignTokens.Colors.surfaceAlt
                }
            }
            .frame(width: Self.thumbnailSize, height: Self.thumbnailSize)
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sm))
            .accessibilityLabel("Best matching photo")

            VStack(alignment: .leading, spacing: 4) {
                Text(period)
                    .font(DesignTokens.Typography.bodyMedium)
                Text(strength)
                Text("This photo: \(estimate.bestMatchDate.formatted(date: .abbreviated, time: .omitted))")
                Text(support)
                Button("Use This Date", action: onUseDate)
                    .controlSize(.small)
            }
            .font(DesignTokens.Typography.meta)
        }
        .task { thumbnail = await viewModel.loadEstimateThumbnail(for: estimate.bestMatchId) }
    }

    private var strength: String {
        let label = estimate.strength.rawValue
        return estimate.isFromGroup ? label : "\(label), \(Int(estimate.similarity * 100))% similar"
    }

    private var support: String {
        let photos = estimate.photoCount == 1 ? "photo" : "photos"
        return estimate.isFromGroup
            ? "\(estimate.photoCount) \(photos) in this group"
            : "\(estimate.photoCount) similar \(photos)"
    }

    private var period: String {
        let month = Date.FormatStyle().month(.abbreviated).year()
        let (start, end) = (estimate.earliest.formatted(month), estimate.latest.formatted(month))
        return start == end ? start : "\(start) - \(end)"
    }
}
