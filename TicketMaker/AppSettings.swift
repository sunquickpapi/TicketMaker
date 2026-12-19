import Foundation
import UserNotifications

/// App-wide defaults, used when a new booking starts.
struct AppSettings: Codable, Equatable {
    var hostName = ""
    var myEmoji = ""                 // shown instead of your initials in Settings
    var stylePalettes: [String: Int] = [:]   // default colour per style (Admit One, Express, VIP)
    var defaultStyle: TicketStyle = .classic
    var defaultLang: TicketLang = .en
    var defaultTheme: TicketTheme = .maroon
    var remindDayBefore = true
    var remindHourBefore = true
    var remindersOn = false          // turned on once the user allows notifications
    var remindRelease = true         // Watchlist: remind on a Coming Soon film's release day
    var remindRate = true            // "How was it?" 30 minutes after the film ends
    var remindAnniversary = true     // a year after your first movie night with a friend

    private static let key = "settings.v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: key),
              let s = try? JSONDecoder().decode(AppSettings.self, from: data) else { return AppSettings() }
        return s
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: AppSettings.key) }
    }

    /// A fresh, empty booking with these defaults applied.
    func defaultPalette(for style: TicketStyle) -> Int { stylePalettes[style.rawValue] ?? 0 }

    func newBooking(style: TicketStyle? = nil) -> Booking {
        var b = Booking()
        b.style = style ?? defaultStyle
        b.lang = defaultLang
        b.theme = defaultTheme
        b.palette = defaultPalette(for: b.style)
        b.heading = defaultLang.strings.heading
        b.admit = defaultLang.strings.admit
        b.host = hostName
        b.ticketType = "Adult"
        let cal = Calendar.current
        let weekend = cal.nextDate(after: Date(), matching: DateComponents(weekday: 7), matchingPolicy: .nextTime) ?? Date()
        b.date = cal.date(bySettingHour: 20, minute: 30, second: 0, of: weekend) ?? weekend
        return b
    }
}

extension AppSettings {
    /// Reads saved settings field by field, so settings saved by an older version
    /// (without a newer field) still load instead of resetting to defaults.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? fallback }
        hostName = v(.hostName, hostName)
        defaultStyle = v(.defaultStyle, defaultStyle)
        defaultLang = v(.defaultLang, defaultLang)
        defaultTheme = v(.defaultTheme, defaultTheme)
        remindDayBefore = v(.remindDayBefore, remindDayBefore)
        remindHourBefore = v(.remindHourBefore, remindHourBefore)
        remindersOn = v(.remindersOn, remindersOn)
        remindRelease = v(.remindRelease, remindRelease)
        remindRate = v(.remindRate, remindRate)
        remindAnniversary = v(.remindAnniversary, remindAnniversary)
        myEmoji = v(.myEmoji, myEmoji)
        stylePalettes = v(.stylePalettes, stylePalettes)
    }
}

// MARK: - Local reminders (no server, no paid account)

enum Reminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Replaces any reminders for this booking with fresh ones.
    static func schedule(_ b: Booking, settings: AppSettings) async {
        let center = UNUserNotificationCenter.current()
        let ids = ["\(b.id.uuidString)-day", "\(b.id.uuidString)-hour"]
        center.removePendingNotificationRequests(withIdentifiers: ids + [RateReminder.id(b)])
        guard settings.remindersOn, !b.isDraft, b.isSaved, RateReminder.time(b) > Date() else { return }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }

        let title = b.title.isEmpty ? "Movie night" : b.title
        let seats = b.seatList.map(\.code).filter { !$0.isEmpty }.joined(separator: ", ")
        let detail = [b.hasTime ? b.formatted("h:mm a") : "", b.cinema, b.hall.isEmpty ? "" : "Hall \(b.hallNumber)",
                      seats.isEmpty ? "" : "Seats \(seats)"].filter { !$0.isEmpty }.joined(separator: " · ")

        var plan: [(id: String, at: Date, title: String)] = []
        if settings.remindDayBefore { plan.append((ids[0], b.date.addingTimeInterval(-24 * 3600), "🎬 \(title) is tomorrow")) }
        if settings.remindHourBefore && b.hasTime { plan.append((ids[1], b.date.addingTimeInterval(-3600), "🍿 \(title) starts in 1 hour")) }

        if settings.remindRate && RateReminder.time(b) > Date() {
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: RateReminder.time(b))
            try? await center.add(UNNotificationRequest(identifier: RateReminder.id(b), content: RateReminder.content(b),
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }

        for p in plan where p.at > Date() {
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = detail
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: p.at)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: p.id, content: content, trigger: trigger))
        }
    }

    static func cancel(_ b: Booking) {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: ["\(b.id.uuidString)-day", "\(b.id.uuidString)-hour", RateReminder.id(b)])
    }
}
