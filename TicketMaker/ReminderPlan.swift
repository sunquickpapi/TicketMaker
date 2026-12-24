import Foundation

// MARK: - Which reminders should exist
//
// Works out every notification the app should have, from the bookings, Watchlist and friends as
// they are now. `Reminders.sync` then makes iOS match this list exactly, so a changed showtime,
// a renamed film or a deleted booking can't leave an old reminder behind.

struct PlannedReminder: Equatable {
    let id: String
    let at: Date
    let title: String
    let body: String
    var info: [String: String] = [:]     // what a tap opens
}

struct Anniversary {
    let friendID: String
    let name: String
    let first: Booking
}

enum ReminderPlan {
    /// iOS keeps at most 64 pending notifications per app; the soonest ones matter most.
    static let limit = 60

    static func make(bookings: [Booking], releases: [(id: Int, title: String, at: Date)],
                     anniversaries: [Anniversary], settings: AppSettings, now: Date = Date()) -> [PlannedReminder] {
        guard settings.remindersOn else { return [] }
        var out: [PlannedReminder] = []

        // One set per show, even when it has several bookings.
        var shows: [[Booking]] = []
        for b in bookings where !b.isDraft && b.isSaved {
            if let i = shows.firstIndex(where: { $0[0].sameShow(as: b) }) { shows[i].append(b) } else { shows.append([b]) }
        }
        for show in shows {
            let b = show[0]
            let title = b.title.isEmpty ? "Movie night" : b.title
            let open = ["night": b.id.uuidString]
            let body = detail(show)
            if settings.remindDayBefore {
                let day = dayBefore(b)
                out.append(PlannedReminder(id: "\(b.id.uuidString)-day", at: day.at, title: "🎬 \(title) is \(day.word)", body: body, info: open))
            }
            if settings.remindHourBefore, b.hasTime {
                out.append(PlannedReminder(id: "\(b.id.uuidString)-hour", at: b.date.addingTimeInterval(-3600),
                                           title: "🍿 \(title) starts in 1 hour", body: body, info: open))
            }
            if settings.remindRate, show.allSatisfy({ $0.rating == 0 }) {
                out.append(PlannedReminder(id: "\(b.id.uuidString)-rate", at: rateTime(b),
                                           title: "⭐ How was \(b.title.isEmpty ? "the movie" : b.title)?",
                                           body: "Rate it, add a note and a photo while it’s fresh.", info: open))
            }
        }
        if settings.remindRelease {
            for r in releases {
                out.append(PlannedReminder(id: "watch-\(r.id)", at: r.at, title: "🎟️ \(r.title) is out today",
                                           body: "It’s on your watchlist. Open Ticket Maker to plan a movie night."))
            }
        }
        if settings.remindAnniversary {
            let cal = Calendar.current
            for a in anniversaries {
                guard let year = cal.date(byAdding: .year, value: 1, to: a.first.date) else { continue }
                out.append(PlannedReminder(id: "anniv-\(a.friendID)", at: at(10, on: year),
                                           title: "🎞️ A year of movie nights with \(a.name)",
                                           body: "Your first together: \(a.first.title.isEmpty ? "a movie" : a.first.title), \(a.first.formatted("d MMM yyyy")).",
                                           info: ["friend": a.friendID]))
            }
        }
        return Array(out.filter { $0.at > now }.sorted { $0.at < $1.at }.prefix(limit))
    }

    // MARK: Times (never in the middle of the night)

    /// 24 hours before the show. For a morning or untimed show: 10 am the day before.
    /// An after-midnight show (2:30 am Friday) is really Thursday night: 10 am on Thursday, "late tonight".
    static func dayBefore(_ b: Booking) -> (at: Date, word: String) {
        let cal = Calendar.current
        let previous = cal.date(byAdding: .day, value: -1, to: b.date) ?? b.date
        let hour = cal.component(.hour, from: b.date)
        if b.hasTime && hour >= 9 { return (previous, "tomorrow") }
        return (at(10, on: previous), b.hasTime && hour < 5 ? "late tonight" : "tomorrow")
    }

    /// 30 minutes after the film ends; 10 am if that falls between midnight and 9 am, or if the show has no time.
    static func rateTime(_ b: Booking) -> Date {
        guard b.hasTime else { return at(10, on: b.endDate) }
        let t = b.endDate.addingTimeInterval(30 * 60)
        return Calendar.current.component(.hour, from: t) < 9 ? at(10, on: t) : t
    }

    private static func at(_ hour: Int, on day: Date) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
    }

    private static func detail(_ show: [Booking]) -> String {
        let b = show[0]
        var seen = Set<String>()
        let seats = show.flatMap(\.seatList).map(\.code).filter { !$0.isEmpty && seen.insert($0).inserted }
        return [b.hasTime ? b.formatted("h:mm a") : "", b.cinema, b.hall.isEmpty ? "" : "Hall \(b.hallNumber)",
                seats.isEmpty ? "" : (seats.count == 1 ? "Seat " : "Seats ") + seats.joined(separator: ", ")]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
