import SwiftUI

// MARK: - Colour helper

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Ticket styles

enum TicketTheme: String, CaseIterable, Codable, Identifiable {
    case maroon, navy, noir, teal
    var id: String { rawValue }

    var label: String {
        switch self {
        case .maroon: "Classic maroon"
        case .navy: "Navy"
        case .noir: "Noir gold"
        case .teal: "Retro teal"
        }
    }
    var border: Color {
        switch self {
        case .maroon: Color(hex: 0x9C1D33)
        case .navy: Color(hex: 0x1D2B50)
        case .noir: Color(hex: 0x151515)
        case .teal: Color(hex: 0x0F6A68)
        }
    }
    var panel: Color {
        switch self {
        case .maroon: Color(hex: 0xF6E5C9)
        case .navy: Color(hex: 0xF4EAD6)
        case .noir: Color(hex: 0xEFCF7C)
        case .teal: Color(hex: 0xF5ECDA)
        }
    }
    var panel2: Color {
        switch self {
        case .maroon: Color(hex: 0xEAD2AD)
        case .navy: Color(hex: 0xE3D3B4)
        case .noir: Color(hex: 0xD9AE4F)
        case .teal: Color(hex: 0xE5D6B8)
        }
    }
    var ink: Color {
        switch self {
        case .maroon: Color(hex: 0x3B3838)
        case .navy: Color(hex: 0x1D2B50)
        case .noir: Color(hex: 0x151515)
        case .teal: Color(hex: 0x123F3E)
        }
    }
    var speck: Color {
        switch self {
        case .maroon: Color(hex: 0x785028, opacity: 0.10)
        case .navy: Color(hex: 0x28325A, opacity: 0.08)
        case .noir: Color(hex: 0x3C2800, opacity: 0.12)
        case .teal: Color(hex: 0x14463C, opacity: 0.08)
        }
    }
}

// MARK: - Ticket language

struct LangStrings {
    let heading, admit, seat, row, hall, seatsWord: String
    let invited, invitedTo, watch, nowShowing, invitedBy, hostWord, arrive: String
    let date, type, number, screen, showtime, confirmation, guestReceipt, vipPass, cinemaWord: String
    var localeID: String { heading == "MOVIE NIGHT" ? "en_US" : "ms_MY" }
    let days: [String]     // Sunday first
    let months: [String]
}

enum TicketLang: String, CaseIterable, Codable, Identifiable {
    case en, ms
    var id: String { rawValue }
    var label: String { self == .en ? "English" : "Bahasa Melayu" }

    var strings: LangStrings {
        switch self {
        case .en:
            LangStrings(heading: "MOVIE NIGHT", admit: "ADMIT ONE", seat: "Seat", row: "Row", hall: "Hall", seatsWord: "Seats",
                        invited: "You're invited", invitedTo: "You're invited to", watch: "You're invited to watch",
                        nowShowing: "Now showing", invitedBy: "Invited by", hostWord: "Host",
                        arrive: "Please arrive 15 minutes before showtime",
                        date: "Date", type: "Type", number: "Number", screen: "Screen", showtime: "Showtime",
                        confirmation: "Confirmation", guestReceipt: "Guest Receipt", vipPass: "VIP Movie Pass", cinemaWord: "Cinema",
                        days: ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"],
                        months: ["JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"])
        case .ms:
            LangStrings(heading: "MALAM WAYANG", admit: "MASUK SEORANG", seat: "Kerusi", row: "Baris", hall: "Dewan", seatsWord: "Kerusi",
                        invited: "Anda dijemput", invitedTo: "Anda dijemput ke", watch: "Jom tonton bersama",
                        nowShowing: "Sedang ditayangkan", invitedBy: "Dijemput oleh", hostWord: "Tuan rumah",
                        arrive: "Sila tiba 15 minit sebelum tayangan",
                        date: "Tarikh", type: "Jenis", number: "Nombor", screen: "Skrin", showtime: "Masa tayangan",
                        confirmation: "Pengesahan", guestReceipt: "Resit Tetamu", vipPass: "Pas Wayang VIP", cinemaWord: "Pawagam",
                        days: ["AHAD", "ISNIN", "SELASA", "RABU", "KHAMIS", "JUMAAT", "SABTU"],
                        months: ["JANUARI", "FEBRUARI", "MAC", "APRIL", "MEI", "JUN", "JULAI", "OGOS", "SEPTEMBER", "OKTOBER", "NOVEMBER", "DISEMBER"])
        }
    }
}

// MARK: - Ticket styles (layouts)

enum TicketStyle: String, CaseIterable, Codable, Identifiable {
    case classic, admitOne, express, vipPass, festival
    var id: String { rawValue }

    var name: String {
        switch self {
        case .classic: "Classic"
        case .admitOne: "Admit One"
        case .express: "Express"
        case .vipPass: "VIP Movie Pass"
        case .festival: "Film Festival"
        }
    }
    var blurb: String {
        switch self {
        case .classic: "Maroon border, slab type and a tear-off stub."
        case .admitOne: "Black and white with a carnival-style title."
        case .express: "Pixel lettering between blue bands, like a train ticket."
        case .vipPass: "Pink stripes and script, like a boarding pass."
        case .festival: "Tall kraft card with artwork on top."
        }
    }
    /// Size the layout is designed at (points). Rendering scales from this.
    var designSize: CGSize {
        switch self {
        case .classic: CGSize(width: 950, height: 456)
        case .admitOne: CGSize(width: 1000, height: 346)
        case .express: CGSize(width: 1000, height: 500)
        case .vipPass: CGSize(width: 1000, height: 424)
        case .festival: CGSize(width: 420, height: 1180)
        }
    }
    var isPortrait: Bool { designSize.height > designSize.width }
    /// Whether the Look colour changes this style.
    var usesTheme: Bool { self == .classic }   // the others use palettes (TicketPalettes.swift)
}

// MARK: - Booking

struct Seat: Hashable {
    var row: String
    var seat: String
    var code: String { row + seat }

    /// "F10-F13" or "F10 to F13" → "F10, F11, F12, F13" (same row, at most 12 seats).
    static func expandRanges(_ text: String) -> String {
        var out = text
        for m in Rx.all("\\b([A-Z]{1,2})(\\d{1,3})\\s*(?:-|–|—|to)\\s*([A-Z]{1,2})(\\d{1,3})\\b", in: text) {
            guard m[1].uppercased() == m[3].uppercased(), let a = Int(m[2]), let b = Int(m[4]), a < b, b - a < 12 else { continue }
            out = out.replacingOccurrences(of: m[0], with: (a...b).map { m[1] + String($0) }.joined(separator: ", "))
        }
        return out
    }
}

struct Booking: Codable, Equatable, Identifiable {
    var id = UUID()
    var createdAt = Date()
    /// Guest name per seat code, e.g. ["F10": "Naufal", "F11": "Aisyah"].
    var guests: [String: String] = [:]
    var title = ""
    var date = Date()
    var hasTime = true
    var cinema = ""
    var place = ""
    var hall = ""
    var seats = ""
    var ticketType = ""
    var screen = ""
    var bookingNo = Booking.randomNumber()
    var heading = TicketLang.en.strings.heading
    var admit = TicketLang.en.strings.admit
    var theme: TicketTheme = .maroon
    var lang: TicketLang = .en
    var style: TicketStyle = .classic
    /// Who is inviting ("Invited by …"). When the host also has a seat, `hostSeat` is that seat's code.
    var host = ""
    var hostSeat = ""

    // From TMDB once a movie is matched (all optional)
    var tmdbID: Int?
    var posterPath: String?
    var runtime: Int?            // minutes
    var certification = ""       // e.g. "P13" or "PG-13"
    var genres = ""              // e.g. "Action, Adventure"
    var releaseYear = ""
    var usePoster = true         // Film Festival: show the poster instead of the artwork

    // Movie Diary (filled in after the show)
    var rating = 0               // 0 = not rated yet, 1–5 stars
    var diaryNote = ""

    /// Shown in My Tickets only after the user taps "Save to My Tickets" in the editor.
    var isSaved = false

    /// Imported in the background (Shortcuts), so "Who's coming?" hasn't been asked yet.
    var needsGuests = false

    /// Where the details came from when the booking was made automatically ("" = typed, pasted or scanned).
    var importedFrom = ""
    var sourceLink = ""          // e.g. the GSC SelfPrint ticket page

    /// Photos from the night (file names in Application Support/NightPhotos), shared by the show's bookings.
    var photos: [String] = []

    /// Friends to put in a seat when "Who's coming?" opens (from "Plan a movie night" on a friend's page).
    var invitees: [String] = []

    /// Colour option for every style but Classic (0 = the style's original colours).
    var palette = 0

    /// Imported while TMDB couldn't be reached: look the film up again later.
    var movieLookupPending = false

    /// Imported while another session of the same film was saved: that booking's id, until the user has said
    /// whether it's the same session (see SameTicket).
    var sameFilmAs: UUID?
    /// Booking IDs and ticket links of receipts that were joined into this one.
    var joinedNumbers: [String] = []
    var joinedLinks: [String] = []

    /// Calendar length: runtime + 15 min of trailers, or 2½ hours if unknown.
    var duration: TimeInterval {
        let minutes = runtime.flatMap { $0 > 0 ? $0 : nil } ?? 135      // older bookings may hold TMDB's 0 = unknown
        return TimeInterval((minutes + 15) * 60)
    }

    var runtimeText: String {
        guard let r = runtime, r > 0 else { return "" }
        return r >= 60 ? "\(r / 60)h \(r % 60)m" : "\(r)m"
    }

    /// A booking nobody has filled in yet (not listed in My Tickets).
    var isDraft: Bool {
        title.trimmingCharacters(in: .whitespaces).isEmpty && seats.trimmingCharacters(in: .whitespaces).isEmpty
            && cinema.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func guest(for seat: Seat) -> String {
        (guests[seat.code] ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// "ADMIT ONE" normally; "ADMIT AISYAH" when the seat has a guest name.
    func admitText(for seat: Seat) -> String {
        let name = guest(for: seat)
        guard !name.isEmpty else { return admit }
        let word = admit.split(separator: " ").first.map(String.init) ?? (lang == .en ? "ADMIT" : "MASUK")
        return "\(word) \(name.uppercased())"
    }

    /// The invitation line for one ticket: "Invited by Naufal" on guests' tickets,
    /// "Host · Naufal" on the host's own ticket, nothing if no host is set.
    func invitedLine(for seat: Seat) -> String {
        let h = host.trimmingCharacters(in: .whitespaces)
        guard !h.isEmpty else { return "" }
        if !hostSeat.isEmpty && seat.code == hostSeat { return "\(lang.strings.hostWord) · \(h)" }
        return "\(lang.strings.invitedBy) \(h)"
    }

    /// When the film is over: runtime + trailers, or the end of the day when the show has no time.
    var endDate: Date {
        if hasTime { return date.addingTimeInterval(duration) }
        let cal = Calendar.current
        return cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: date)) ?? date
    }

    /// The film is over, so the booking belongs in the Diary.
    var isPast: Bool { endDate <= Date() }

    /// "Tonight", "Tomorrow", "In 3 days", "Showing now", "Watched".
    var countdown: String {
        if isPast { return "Watched" }
        if hasTime && date <= Date() { return "Showing now" }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day ?? 0
        switch days {
        case ..<1: return cal.component(.hour, from: date) >= 17 || !hasTime ? "Tonight" : "Today"
        case 1: return "Tomorrow"
        default: return "In \(days) days"
        }
    }

    mutating func clearMovie() {
        tmdbID = nil; posterPath = nil; runtime = nil
        certification = ""; genres = ""; releaseYear = ""
    }

    /// Same film, same show time, same cinema and hall — e.g. two receipts for one movie night.
    func sameShow(as other: Booking) -> Bool {
        func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).lowercased() }
        return !norm(title).isEmpty && norm(title) == norm(other.title)
            && norm(cinema) == norm(other.cinema) && norm(hall) == norm(other.hall)
            && hasTime == other.hasTime
            && (hasTime ? abs(date.timeIntervalSince(other.date)) < 60
                        : Calendar.current.isDate(date, inSameDayAs: other.date))
    }

    /// Drops names for seats that aren't on the booking any more.
    mutating func forgetOldSeats() {
        let codes = Set(seatList.map(\.code))
        guests = guests.filter { codes.contains($0.key) }
        if !codes.contains(hostSeat) { hostSeat = "" }
    }

    static func randomNumber() -> String { String(UInt64.random(in: 1_000_000_000...9_999_999_999)) }

    static var sample: Booking {
        var b = Booking()
        b.title = "The Last Monsoon"
        let cal = Calendar.current
        let nextWeek = cal.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        b.date = cal.date(bySettingHour: 21, minute: 30, second: 0, of: nextWeek) ?? nextWeek
        b.cinema = "Central i-City"
        b.place = "Shah Alam"
        b.hall = "5"
        b.seats = "F11, F12"
        b.ticketType = "Adult"
        return b
    }

    /// "F10, F11" → [Seat(F,10), Seat(F,11)]. A seat listed twice ("F10, F10", often an OCR
    /// double read) counts once. Always returns at least one entry.
    var seatList: [Seat] {
        let spaced = Seat.expandRanges(seats).replacingOccurrences(of: "\\s+(?=[A-Za-z]{1,2}\\s*\\d)", with: ",", options: .regularExpression)
        let parts = spaced.components(separatedBy: CharacterSet(charactersIn: ",;/&\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let list = parts.map { part -> Seat in
            if let m = Rx.groups("^([A-Za-z]{1,2})\\s*-?\\s*(\\d{1,3})$", in: part) {
                return Seat(row: m[1].uppercased(), seat: m[2])
            }
            return Seat(row: "", seat: part.uppercased())
        }
        var seen = Set<String>()
        let unique = list.filter { seen.insert($0.code).inserted }
        return unique.isEmpty ? [Seat(row: "", seat: "")] : unique
    }

    func ticketNumber(_ index: Int, of count: Int) -> String {
        let base = bookingNo.trimmingCharacters(in: .whitespaces)
        guard count > 1 else { return base }
        // Long numbers (our random ones) count up per ticket; a receipt's short
        // confirmation ID stays the same with a suffix: 00795-1, 00795-2.
        if base.count >= 8, base.count <= 18, let v = UInt64(base) {
            let s = String(v + UInt64(index))
            return String(repeating: "0", count: max(0, base.count - s.count)) + s
        }
        return "\(base)-\(index + 1)"
    }

    var hallNumber: String {
        hall.replacingOccurrences(of: "^(hall|dewan)\\s*", with: "", options: [.regularExpression, .caseInsensitive])
    }

    // MARK: Text used on the ticket

    var dateParts: (text: String, ordinal: String)? {
        let c = Calendar.current.dateComponents([.weekday, .day, .month], from: date)
        guard let wd = c.weekday, let d = c.day, let m = c.month else { return nil }
        let L = lang.strings
        if lang == .ms { return ("\(L.days[wd - 1]), \(d) \(L.months[m - 1])", "") }
        return ("\(L.days[wd - 1]), \(L.months[m - 1]) \(d)", Booking.ordinal(d))
    }

    var timeText: String {
        guard hasTime else { return "" }
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let h = c.hour ?? 0, m = String(format: "%02d", c.minute ?? 0)
        let h12 = h % 12 == 0 ? 12 : h % 12
        if lang == .ms {
            let part = h < 12 ? "PAGI" : h < 14 ? "T/HARI" : h < 19 ? "PTG" : "MLM"
            return "\(h12).\(m) \(part)"
        }
        return "\(h12):\(m) \(h < 12 ? "AM" : "PM")"
    }

    static func ordinal(_ n: Int) -> String {
        let v = n % 100
        if (11...13).contains(v) { return "TH" }
        switch n % 10 { case 1: return "ST"; case 2: return "ND"; case 3: return "RD"; default: return "TH" }
    }

    /// "Queensbay Mall" → "Queensbay Cinema" for the brand line on Express / VIP styles.
    var cinemaBrand: String {
        let c = cinema.trimmingCharacters(in: .whitespaces)
        if c.isEmpty { return lang.strings.cinemaWord }
        if c.range(of: "cinema|pawagam|gsc|tgv|mbo", options: [.regularExpression, .caseInsensitive]) != nil { return c }
        let base = c.replacingOccurrences(of: "\\s*(mall|shopping centre|shopping center|city)$", with: "", options: [.regularExpression, .caseInsensitive])
        let name = base.isEmpty ? c : base
        return lang == .en ? "\(name) Cinema" : "Pawagam \(name)"
    }

    /// Formats the show date/time with a pattern, in the ticket language.
    func formatted(_ pattern: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: lang.strings.localeID)
        f.dateFormat = pattern
        return f.string(from: date)
    }

    var placeLine: String { [cinema, place].filter { !$0.isEmpty }.joined(separator: ", ") }

    var infoLine: String {
        let L = lang.strings
        return [cinema, hall.isEmpty ? "" : "\(L.hall) \(hallNumber)", ticketType, screen, certification]
            .filter { !$0.isEmpty }
            .joined(separator: "  ·  ")
            .uppercased()
    }

    var message: String {
        let L = lang.strings
        var lines = [lang == .en ? "🎬 Movie night: \(title)" : "🎬 Jom tengok wayang: \(title)"]
        let extra = [certification, runtimeText, genres].filter { !$0.isEmpty }.joined(separator: " · ")
        if !extra.isEmpty { lines.append(extra) }
        let f = DateFormatter()
        f.locale = Locale(identifier: lang == .en ? "en_MY" : "ms_MY")
        f.dateFormat = "EEEE, d MMMM yyyy"
        lines.append(f.string(from: date) + (hasTime ? " · \(timeText)" : ""))
        let place = [cinema, self.place].filter { !$0.isEmpty }.joined(separator: ", ")
        if !place.isEmpty { lines.append(place) }
        let codes = seatList.map(\.code).filter { !$0.isEmpty }.joined(separator: ", ")
        let seatLine = [hall.isEmpty ? "" : "\(L.hall) \(hallNumber)", codes.isEmpty ? "" : "\(L.seatsWord) \(codes)"]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        if !seatLine.isEmpty { lines.append(seatLine) }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Tolerant decoding
// New fields get their defaults when reading a booking saved by an older version,
// so updates never wipe the user's tickets.

extension Booking {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func v<T: Decodable>(_ k: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? fallback }
        title = v(.title, title); date = v(.date, date); hasTime = v(.hasTime, hasTime)
        cinema = v(.cinema, cinema); place = v(.place, place); hall = v(.hall, hall)
        seats = v(.seats, seats); ticketType = v(.ticketType, ticketType); screen = v(.screen, screen)
        bookingNo = v(.bookingNo, bookingNo); heading = v(.heading, heading); admit = v(.admit, admit)
        theme = v(.theme, theme); lang = v(.lang, lang); style = v(.style, style); host = v(.host, host)
        id = v(.id, id); createdAt = v(.createdAt, createdAt); guests = v(.guests, guests)
        hostSeat = v(.hostSeat, hostSeat)
        tmdbID = v(.tmdbID, tmdbID); posterPath = v(.posterPath, posterPath); runtime = v(.runtime, runtime)
        certification = v(.certification, certification); genres = v(.genres, genres)
        releaseYear = v(.releaseYear, releaseYear); usePoster = v(.usePoster, usePoster)
        rating = v(.rating, rating); diaryNote = v(.diaryNote, diaryNote)
        isSaved = v(.isSaved, true)   // bookings from before the Save button were already in My Tickets
        needsGuests = v(.needsGuests, false)
        importedFrom = v(.importedFrom, ""); sourceLink = v(.sourceLink, "")
        photos = v(.photos, [String]()); invitees = v(.invitees, [String]())
        palette = v(.palette, 0)
        movieLookupPending = v(.movieLookupPending, false)
        sameFilmAs = v(.sameFilmAs, nil)
        joinedNumbers = v(.joinedNumbers, [String]()); joinedLinks = v(.joinedLinks, [String]())
    }
}

// MARK: - Small regex helper (NSRegularExpression, case-insensitive)

enum Rx {
    private static var cache: [String: NSRegularExpression] = [:]

    private static func re(_ p: String) -> NSRegularExpression? {
        if let r = cache[p] { return r }
        let r = try? NSRegularExpression(pattern: p, options: [.caseInsensitive])
        cache[p] = r
        return r
    }

    /// First match: [whole, group1, group2, …]; missing groups are "".
    static func groups(_ pattern: String, in s: String) -> [String]? {
        guard let r = re(pattern) else { return nil }
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            let range = m.range(at: i)
            return range.location == NSNotFound ? "" : ns.substring(with: range)
        }
    }

    /// Every match, each as [whole, group1, …].
    static func all(_ pattern: String, in s: String) -> [[String]] {
        guard let r = re(pattern) else { return [] }
        let ns = s as NSString
        return r.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let range = m.range(at: i)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
        }
    }

    static func split(_ s: String, by pattern: String) -> [String] {
        s.replacingOccurrences(of: pattern, with: "\u{1F}", options: .regularExpression)
            .components(separatedBy: "\u{1F}")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
