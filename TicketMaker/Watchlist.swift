import Foundation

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
    /// The moment the reminder fires: 9 am on release day, or nil if that has passed.
    static func fireDate(_ item: WatchItem) -> Date? {
        guard let iso = item.releaseDate, let day = ISO8601DateFormatter.dateOnly.date(from: iso),
              let at = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day),
              at > Date() else { return nil }
        return at
    }
}
