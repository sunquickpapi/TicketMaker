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

    func defaultPalette(for style: TicketStyle) -> Int { stylePalettes[style.rawValue] ?? 0 }

    /// A fresh, empty booking with these defaults applied.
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

    static func status() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// "Added to My Tickets", straight away. Tapping it opens that movie night.
    static func announceImport(_ b: Booking, when: String, isNew: Bool) async {
        let content = UNMutableNotificationContent()
        content.title = isNew ? "🎟️ \(b.displayTitle) added" : "\(b.displayTitle) is already in My Tickets"
        let place = [when, b.cinema].filter { !$0.isEmpty }.joined(separator: " · ")
        content.body = isNew && b.needsGuests && !b.isPast ? place + ". Tap to add who’s coming." : place + "."
        if isNew, b.sameFilmAs != nil {
            content.body = place + ". You already have this film. Tap to say if it’s the same session."
        }
        content.sound = .default
        content.userInfo = ["night": b.id.uuidString]
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "import-\(b.id.uuidString)", content: content, trigger: nil))
    }

    /// Makes the pending notifications match `plan`: old ones go, new and changed ones are added.
    static func sync(_ plan: [PlannedReminder]) async {
        let center = UNUserNotificationCenter.current()
        let wanted = Set(plan.map(\.id))
        let stale = await center.pendingNotificationRequests().map(\.identifier).filter { !wanted.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: stale)
        for p in plan {
            if Task.isCancelled { return }
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = p.body
            content.sound = .default
            content.userInfo = p.info
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: p.at)
            try? await center.add(UNNotificationRequest(identifier: p.id, content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}
