import UIKit
import SwiftUI
import Contacts
import ContactsUI
import UserNotifications

// MARK: - Friend profiles
//
// Optional extras per friend, saved on this iPhone (friends.json): a photo picked from
// Contacts, an emoji and a phone number for WhatsApp. Friends themselves still come from
// the guest names on tickets; a profile is keyed by the lower-cased name.

struct FriendProfile: Codable, Equatable {
    var emoji = ""
    var photo = ""       // file name in NightPhotos
    var phone = ""       // digits with country code, e.g. 60123456789
}

enum FriendProfileStore {
    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("friends.json")
    }

    static func load() -> [String: FriendProfile] {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode([String: FriendProfile].self, from: data) else { return [:] }
        return saved
    }

    static func save(_ profiles: [String: FriendProfile]) {
        if let data = try? JSONEncoder().encode(profiles) { try? data.write(to: fileURL, options: .atomic) }
    }

    /// "012-345 6789" → "60123456789" (Malaysian numbers without a country code get 60).
    static func whatsAppNumber(_ raw: String) -> String {
        var digits = raw.filter(\.isNumber)
        if raw.trimmingCharacters(in: .whitespaces).hasPrefix("+") { return digits }
        if digits.hasPrefix("00") { digits.removeFirst(2); return digits }
        if digits.hasPrefix("0") { return "6" + digits }
        return digits
    }
}

extension AppModel {
    func profile(_ friendID: String) -> FriendProfile { friendProfiles[friendID] ?? FriendProfile() }

    func setProfile(_ friendID: String, _ p: FriendProfile) {
        let old = friendProfiles[friendID]
        if let oldPhoto = old?.photo, !oldPhoto.isEmpty, oldPhoto != p.photo { NightPhotos.delete(oldPhoto) }
        friendProfiles[friendID] = p == FriendProfile() ? nil : p
        FriendProfileStore.save(friendProfiles)
    }

    /// A new booking with this friend waiting to go into a seat in "Who's coming?".
    @MainActor
    func planNight(with name: String, movie: TMDB.Movie? = nil) async {
        if let movie { await startNew(from: movie) } else { startNew() }
        update(currentID) { $0.invitees = [name] }
        status = movie == nil
            ? "Movie night with \(name). Paste, screenshot or scan your booking receipt."
            : "Movie night with \(name). Add the cinema and seats, or paste the receipt once you’ve booked."
    }
}

// MARK: - Together stats

struct TogetherStats {
    let nights: Int
    let minutes: Int
    let genre: String
    let cinema: String
    let averageRating: Double?
    let first: Booking?

    init(_ f: Friend) {
        let films = f.watched
        nights = films.count
        minutes = films.compactMap(\.runtime).reduce(0, +)
        func top(_ values: [String]) -> String {
            var counts: [String: Int] = [:]
            for v in values where !v.isEmpty { counts[v, default: 0] += 1 }
            return counts.max { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }?.key ?? ""
        }
        genre = top(films.flatMap { $0.genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } })
        cinema = top(films.map { $0.cinema.trimmingCharacters(in: .whitespaces) })
        let rated = films.map(\.rating).filter { $0 > 0 }
        averageRating = rated.isEmpty ? nil : Double(rated.reduce(0, +)) / Double(rated.count)
        first = films.last
    }

    var timeText: String {
        guard minutes > 0 else { return "" }
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

// MARK: - Avatar

struct FriendAvatar: View {
    @Environment(AppModel.self) private var model
    let friend: Friend
    var size: CGFloat = 44

    var body: some View {
        let p = model.profile(friend.id)
        Group {
            if !p.photo.isEmpty, let img = NightPhotos.load(p.photo) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(Mono.hairline, lineWidth: 1))
            } else if !p.emoji.isEmpty {
                Text(p.emoji)
                    .font(.system(size: size * 0.52))
                    .frame(width: size, height: size)
                    .background(Mono.card, in: Circle())
                    .overlay(Circle().strokeBorder(Mono.hairline, lineWidth: 1))
            } else {
                Monogram(initials: friend.initials, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Edit sheet (photo from Contacts, emoji, phone)

struct FriendEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friend: Friend

    @State private var p = FriendProfile()
    @State private var pickingContact = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        preview
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    Button { pickingContact = true } label: {
                        Label(p.photo.isEmpty ? "Choose from Contacts" : "Choose another contact", systemImage: "person.crop.circle")
                    }
                    if !p.photo.isEmpty {
                        Button(role: .destructive) { p.photo = "" } label: { Label("Remove photo", systemImage: "trash") }
                    }
                } header: {
                    Text("Photo")
                } footer: {
                    Text("Takes the contact’s photo and phone number. Ticket Maker only sees the contact you pick.")
                }
                Section {
                    TextField("e.g. 💚", text: $p.emoji)
                        .onChange(of: p.emoji) { _, v in if v.count > 1 { p.emoji = String(v.suffix(1)) } }
                } header: {
                    Text("Emoji")
                } footer: {
                    Text("Shown instead of the initial when there’s no photo.")
                }
                Section {
                    TextField("Phone number", text: $p.phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                } header: {
                    Text("WhatsApp")
                } footer: {
                    Text("Adds an “Invite on WhatsApp” button. Numbers starting with 0 are treated as Malaysian (+60).")
                }
            }
            .navigationTitle(friend.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        var saved = p
                        saved.emoji = saved.emoji.trimmingCharacters(in: .whitespaces)
                        saved.phone = saved.phone.trimmingCharacters(in: .whitespaces)
                        model.setProfile(friend.id, saved)
                        dismiss()
                    }
                    .bold()
                }
            }
            .background(ContactPicker(isPresented: $pickingContact) { use($0) })
            .onAppear { p = model.profile(friend.id) }
        }
    }

    private var preview: some View {
        Group {
            if !p.photo.isEmpty, let img = NightPhotos.load(p.photo) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: 88, height: 88).clipShape(Circle())
            } else if !p.emoji.isEmpty {
                Text(p.emoji).font(.system(size: 46))
                    .frame(width: 88, height: 88).background(Mono.card, in: Circle())
            } else {
                Monogram(initials: friend.initials, size: 88)
            }
        }
    }

    private func use(_ contact: CNContact) {
        // Only read keys the picker actually returned (reading any other one crashes).
        let full = contact.isKeyAvailable(CNContactImageDataKey) ? contact.imageData : nil
        let thumb = contact.isKeyAvailable(CNContactThumbnailImageDataKey) ? contact.thumbnailImageData : nil
        if let data = full ?? thumb, let name = NightPhotos.save(data) {
            p.photo = name
        }
        if contact.isKeyAvailable(CNContactPhoneNumbersKey),
           let number = (contact.phoneNumbers.first { $0.label == CNLabelPhoneNumberMobile } ?? contact.phoneNumbers.first)?.value.stringValue {
            p.phone = number
        }
    }
}

/// Presents the system contact picker (no Contacts permission needed).
struct ContactPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    var onPick: (CNContact) -> Void

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        context.coordinator.parent = self
        guard isPresented, host.presentedViewController == nil else { return }
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        DispatchQueue.main.async { host.present(picker, animated: true) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var parent: ContactPicker
        init(parent: ContactPicker) { self.parent = parent }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            parent.onPick(contact)
            parent.isPresented = false
        }

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
            parent.isPresented = false
        }
    }
}

// MARK: - Movie-night anniversary reminder

enum FriendReminders {
    static let prefix = "anniv-"

    /// One reminder per friend, a year after your first movie night together, at 10 am.
    static func schedule(_ friends: [Friend], settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard settings.remindersOn, settings.remindAnniversary else { return }
        let cal = Calendar.current
        for f in friends {
            guard let first = f.watched.last,
                  let year = cal.date(byAdding: .year, value: 1, to: first.date),
                  let at = cal.date(bySettingHour: 10, minute: 0, second: 0, of: year), at > Date() else { continue }
            let c = UNMutableNotificationContent()
            c.title = "🎞️ A year of movie nights with \(f.name)"
            c.body = "Your first together: \(first.displayTitle), \(first.formatted("d MMM yyyy"))."
            c.sound = .default
            c.userInfo = ["friend": f.id]
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            try? await center.add(UNNotificationRequest(identifier: prefix + f.id.filter { $0.isLetter || $0.isNumber },
                                                        content: c,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}
