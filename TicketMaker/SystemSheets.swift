import SwiftUI
import EventKit
import EventKitUI
import VisionKit
import Photos

// MARK: - Camera scan of a paper receipt

struct DocumentScanner: UIViewControllerRepresentable {
    let onScan: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan, dismiss: dismiss) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (UIImage) -> Void
        let dismiss: DismissAction
        init(onScan: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onScan = onScan
            self.dismiss = dismiss
        }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            if scan.pageCount > 0 { onScan(scan.imageOfPage(at: 0)) }
            dismiss()
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { dismiss() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { dismiss() }
    }
}

// MARK: - Add to Calendar (system editor, no calendar permission needed on iOS 17+)

struct EventEditor: UIViewControllerRepresentable {
    let booking: Booking
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = booking.title.isEmpty ? "Movie night" : "Movie: \(booking.title)"
        event.startDate = booking.date
        event.endDate = booking.date.addingTimeInterval(booking.duration)   // runtime + trailers when known
        event.isAllDay = !booking.hasTime
        event.location = [booking.cinema, booking.place].filter { !$0.isEmpty }.joined(separator: ", ")
        let L = booking.lang.strings
        let seats = booking.seatList.map(\.code).filter { !$0.isEmpty }.joined(separator: ", ")
        event.notes = [
            booking.hall.isEmpty ? "" : "\(L.hall) \(booking.hallNumber)",
            seats.isEmpty ? "" : "\(L.seatsWord) \(seats)",
            booking.bookingNo.isEmpty ? "" : "Booking \(booking.bookingNo)"
        ].filter { !$0.isEmpty }.joined(separator: " · ")
        event.addAlarm(EKAlarm(relativeOffset: -60 * 60))

        let vc = EKEventEditViewController()
        vc.eventStore = store
        vc.event = event
        vc.editViewDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            dismiss()
        }
    }
}

// MARK: - Share sheet

struct ShareSet: Identifiable {
    let id = UUID()
    let items: [Any]
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: Self.pngFiles(items), applicationActivities: nil)
    }

    /// Images go out as .png files, not UIImage: iOS turns a UIImage into a JPEG when sharing,
    /// which fills the ticket's transparent corners with white.
    static func pngFiles(_ items: [Any]) -> [Any] {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Share-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let imageCount = items.filter { $0 is UIImage }.count
        var n = 0
        return items.map { item in
            guard let image = item as? UIImage, let data = image.pngData() else { return item }
            n += 1
            let url = folder.appendingPathComponent(imageCount == 1 ? "Ticket.png" : "Ticket \(n).png")
            return (try? data.write(to: url)) != nil ? url : image
        }
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

// MARK: - Save to Photos (waits for iOS to confirm)

enum PhotoSaver {
    enum Outcome { case saved(Int), denied, failed }

    /// Asks for "Add Photos Only" access the first time, then saves the images.
    /// Only reports `.saved` once Photos has actually stored them.
    static func save(_ images: [UIImage]) async -> Outcome {
        guard !images.isEmpty else { return .failed }
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        guard status == .authorized || status == .limited else { return .denied }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                // Saved as PNG data so the transparent corners stay transparent in Photos.
                for image in images {
                    if let png = image.pngData() {
                        PHAssetCreationRequest.forAsset().addResource(with: .photo, data: png, options: nil)
                    } else {
                        PHAssetChangeRequest.creationRequestForAsset(from: image)
                    }
                }
            }
            return .saved(images.count)
        } catch {
            return .failed
        }
    }
}
