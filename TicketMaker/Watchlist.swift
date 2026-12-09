import Foundation
import UserNotifications

// MARK: - Watchlist
//
// Films the user wants to see, saved on this iPhone (watchlist.json in Application Support).
// Coming Soon films get a local reminder at 9 am on release day — no server needed.

struct WatchItem: Codable, Identifiable, Equatable {
    let id: Int                  // TMDB movie id
    let title: String
    let releaseDate: String?     // "2026-12-18"
    let posterPath: String?
    let overview: String?
    var addedAt = Date()

    init(_ m: TMDB.Movie) {
        id = m.id
        title = m.title
        releaseDate = m.releaseDate
        posterPath = m.posterPath
        overview = m.overview
    }

    /// Back to a TMDB movie, so the movie sheet and "Plan a movie night" work as in Discover.
    var movie: TMDB.Movie {
        TMDB.Movie(id: id, title: title, releaseDate: releaseDate, posterPath: posterPath, overview: overview)
    }

    /// Already released (or no date known).
    var isOut: Bool {
        guard let d = releaseDate, !d.isEmpty else { return true }
        return d <= ISO8601DateFormatter.dateOnly.string(from: Date())
    }
}

enum WatchlistStore {
    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("watchlist.json")
    }

    static func load() -> [WatchItem] {
        guard let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([WatchItem].self, from: data) else { return [] }
        return list
    }

    static func save(_ list: [WatchItem]) {
        if let data = try? JSONEncoder().encode(list) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

enum ReleaseReminders {
    private static func id(_ movieID: Int) -> String { "watch-\(movieID)" }

    /// The moment the reminder fires: 9 am on release day, or nil if that has passed.
    static func fireDate(_ item: WatchItem) -> Date? {
        guard let iso = item.releaseDate, let day = ISO8601DateFormatter.dateOnly.date(from: iso),
              let at = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day),
              at > Date() else { return nil }
        return at
    }

    /// Replaces this film's release-day reminder (or just removes it when reminders are off).
    static func schedule(_ item: WatchItem, settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id(item.id)])
        guard settings.remindersOn, settings.remindRelease, let at = fireDate(item) else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }

        let content = UNMutableNotificationContent()
        content.title = "🎟️ \(item.title) is out today"
        content.body = "It’s on your watchlist. Open Discover to plan a movie night."
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id(item.id), content: content, trigger: trigger))
    }

    static func cancel(_ movieID: Int) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id(movieID)])
    }
}
