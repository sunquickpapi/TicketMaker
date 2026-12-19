import UIKit
import SwiftUI
import PhotosUI
import UserNotifications

// MARK: - Photos from the night
//
// Up to 3 photos per show, kept as JPEGs in Application Support/NightPhotos. Each booking of the
// show lists the same file names in `photos`, so the page, the Diary and the Wall all see them.

nonisolated enum NightPhotos {
    static let maxCount = 3

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NightPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Shrinks a picked photo to 1600 px on its long side and saves it. Returns its file name.
    static func save(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let longSide = max(image.size.width, image.size.height)
        let scale = min(1, 1600 / max(longSide, 1))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = small.jpegData(compressionQuality: 0.82) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do { try jpeg.write(to: folder.appendingPathComponent(name), options: .atomic) } catch { return nil }
        return name
    }

    static func data(_ name: String) -> Data? {
        try? Data(contentsOf: folder.appendingPathComponent(name))
    }

    static func write(_ data: Data, name: String) {
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    static func load(_ name: String) -> UIImage? {
        UIImage(contentsOfFile: folder.appendingPathComponent(name).path)
    }

    static func delete(_ name: String) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
    }
}

extension AppModel {
    func addPhotos(_ names: [String], toShow id: UUID) {
        updateShow(id) { b in
            for n in names where !b.photos.contains(n) && b.photos.count < NightPhotos.maxCount { b.photos.append(n) }
        }
    }

    func removePhoto(_ name: String, fromShow id: UUID) {
        updateShow(id) { $0.photos.removeAll { $0 == name } }
        if !bookings.contains(where: { $0.photos.contains(name) }) { NightPhotos.delete(name) }
    }
}

struct NightPhotosRow: View {
    @Environment(AppModel.self) private var model
    let showID: UUID
    let photos: [String]

    @State private var picked: [PhotosPickerItem] = []
    @State private var adding = false
    @State private var viewing: PhotoRef?

    private struct PhotoRef: Identifiable { let id: String }

    var body: some View {
        HStack(spacing: 10) {
            ForEach(photos, id: \.self) { name in
                Button { viewing = PhotoRef(id: name) } label: { tile(NightPhotos.load(name)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo from the night")
            }
            if photos.count < NightPhotos.maxCount {
                PhotosPicker(selection: $picked, maxSelectionCount: NightPhotos.maxCount - photos.count,
                             matching: .images, photoLibrary: .shared()) {
                    VStack(spacing: 6) {
                        if adding { ProgressView() } else { Image(systemName: "plus").font(.title3.weight(.semibold)) }
                        Text(photos.isEmpty ? "Add photos" : "Add").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(Mono.text)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Mono.strongLine, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(adding)
            }
            // Keep tiles the same size whatever the count.
            ForEach(0..<max(0, NightPhotos.maxCount - photos.count - 1), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit)
            }
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task { await add(items) }
        }
        .fullScreenCover(item: $viewing) { ref in
            PhotoViewer(name: ref.id) { model.removePhoto(ref.id, fromShow: showID) }
        }
    }

    private func tile(_ image: UIImage?) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(uiImage: image).resizable().scaledToFill() } else { Mono.card }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Mono.hairline, lineWidth: 1))
    }

    private func add(_ items: [PhotosPickerItem]) async {
        adding = true
        var names: [String] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let name = await Task.detached(priority: .userInitiated) { NightPhotos.save(data) }.value
            if let name { names.append(name) }
        }
        model.addPhotos(names, toShow: showID)
        picked = []
        adding = false
    }
}

/// One photo full screen, with Share and Remove.
private struct PhotoViewer: View {
    let name: String
    var onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false
    @State private var share: ShareSet?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image = NightPhotos.load(name) {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { if let img = NightPhotos.load(name) { share = ShareSet(items: [img]) } } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .accessibilityLabel("Share photo")
                    Spacer()
                    Button(role: .destructive) { confirm = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel("Remove photo")
                }
            }
            .toolbarBackground(.black, for: .navigationBar, .bottomBar)
            .toolbarColorScheme(.dark, for: .navigationBar, .bottomBar)
            .confirmationDialog("Remove this photo?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Remove photo", role: .destructive) { onDelete(); dismiss() }
            } message: {
                Text("It’s removed from this movie night. The original stays in your Photos.")
            }
            .sheet(item: $share) { set in ActivityView(items: set.items).presentationDetents([.medium, .large]) }
        }
        .tint(.white)
    }
}

// MARK: - Admitted stamp (watched tickets)

/// A faint ink stamp across a ticket after the show: "ADMITTED · 18 DEC".
struct AdmittedStamp: View {
    let date: Date

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            VStack(spacing: w * 0.005) {
                Text("ADMITTED")
                    .font(.system(size: w * 0.075, weight: .black, design: .rounded))
                    .tracking(w * 0.006)
                Text(Self.day.string(from: date).uppercased())
                    .font(.system(size: w * 0.045, weight: .heavy, design: .monospaced))
            }
            .foregroundStyle(Color(red: 0.62, green: 0.08, blue: 0.12))
            .padding(.horizontal, w * 0.03).padding(.vertical, w * 0.015)
            .overlay(RoundedRectangle(cornerRadius: w * 0.02)
                .strokeBorder(Color(red: 0.62, green: 0.08, blue: 0.12), lineWidth: max(1, w * 0.008)))
            .opacity(0.72)
            .rotationEffect(.degrees(-12))
            .position(x: w * 0.58, y: g.size.height * 0.52)
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Admitted \(Self.day.string(from: date))")
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "d MMM yyyy"
        return f
    }()
}

// MARK: - "How was it?" notification

enum RateReminder {
    /// One reminder per show, so two bookings for the same show share it.
    static func id(_ b: Booking) -> String {
        let title = b.title.lowercased().filter { $0.isLetter || $0.isNumber }
        return "rate-\(title)-\(Int(b.date.timeIntervalSince1970 / 60))"
    }

    /// 30 minutes after the film ends (runtime + trailers); 11 am the next day if there's no time.
    static func time(_ b: Booking) -> Date {
        if b.hasTime { return b.date.addingTimeInterval(b.duration + 30 * 60) }
        let cal = Calendar.current
        let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: b.date)) ?? b.date
        return cal.date(bySettingHour: 11, minute: 0, second: 0, of: next) ?? next
    }

    static func content(_ b: Booking) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = "⭐ How was \(b.title.isEmpty ? "the movie" : b.title)?"
        c.body = "Rate it, add a note and a photo while it’s fresh."
        c.sound = .default
        c.userInfo = ["night": b.id.uuidString]
        return c
    }
}

/// Opens the Movie night page when a "How was it?" reminder is tapped, and shows
/// reminders as banners while the app is open.
nonisolated final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let text = response.notification.request.content.userInfo["night"] as? String, let id = UUID(uuidString: text) {
            Task { @MainActor in AppModel.shared.openNight = id }
        } else if let friend = response.notification.request.content.userInfo["friend"] as? String {
            Task { @MainActor in AppModel.shared.openFriend = friend }
        }
        completionHandler()
    }
}
