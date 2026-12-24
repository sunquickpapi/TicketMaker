import Foundation

/// What could be read from a booking receipt. Anything missing stays nil.
struct ParsedReceipt {
    var title: String?
    var cinema: String?
    var place: String?
    var hall: String?
    var seats: [String] = []
    var ticketType: String?
    var bookingNo: String?
    var screen: String?
    var day: DateComponents?          // year, month, day
    var time: (hour: Int, minute: Int)?
    var afterMidnight = false
    var ticketCount: Int?             // "Adult-MBR : 2" → 2, used to double-check the seats

    var foundNames: [String] {
        var n: [String] = []
        if title != nil { n.append("movie title") }
        if day != nil { n.append("date") }
        if time != nil { n.append("showtime") }
        if cinema != nil { n.append("cinema") }
        if place != nil { n.append("location") }
        if hall != nil { n.append("hall") }
        if !seats.isEmpty { n.append("seats") }
        if ticketType != nil { n.append("ticket type") }
        if bookingNo != nil { n.append("booking number") }
        if screen != nil { n.append("screen type") }
        return n
    }
}

/// Reads receipts such as GSC / TGV / MBO booking confirmations, pasted as text
/// or produced by on-device text recognition. Handles three layouts:
///   "Label: value"   ·   label line, value on the next line   ·   two labels side by side
enum ReceiptParser {

    private static let labels: [(key: String, pattern: String)] = [
        ("title", "^(movie|film|title|tajuk|movie title|movie name)$"),
        ("cinema", "^(cinema|cinemas|cinema name|location|venue|pawagam|panggung|outlet)$"),
        ("date", "^(date|show ?date|movie date|tarikh)$"),
        ("time", "^(time|show ?time|movie time|masa|session)$"),
        ("hall", "^(hall|hall name|dewan|screen|auditorium|theatre|house)$"),
        ("ttype", "^(ticket ?types?|jenis tiket|tickets?)$"),
        ("seats", "^(seats?|seat\\(s\\)|seat no\\.?|seat numbers?|kerusi|tempat duduk)$"),
        ("ticket", "^(booking ?(id|no\\.?|number|ref(erence)?|code)?|reference( no\\.?)?|ref( no\\.?)?|order ?(id|no\\.?)|transaction ?(id|no\\.?)|confirmation( id| no\\.?| number| code)?)$"),
        ("screen", "^(experience|format|class|hall type)$")
    ]

    static let columnSplit = "\\t+|\\s{2,}|\\s*\\|\\s*"

    static func labelOf(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "[:：]$", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }
        for (key, p) in labels where Rx.groups(p, in: s) != nil { return key }
        return fuzzyLabel(s)
    }

    /// Label words as they should read, used to catch OCR misreads such as
    /// "licket lype" (Ticket Type), "Seats(s)" (Seat(s)) or "Cinerna" (Cinema).
    private static let canonicalLabels: [(key: String, words: [String])] = [
        ("title", ["movie", "film", "movietitle", "moviename", "tajuk"]),
        ("cinema", ["cinema", "cinemas", "cinemaname", "location", "venue", "pawagam", "panggung", "outlet"]),
        ("date", ["date", "showdate", "moviedate", "tarikh"]),
        ("time", ["time", "showtime", "movietime", "session", "masa"]),
        ("hall", ["hall", "hallname", "dewan", "screen", "auditorium", "theatre"]),
        ("ttype", ["tickettype", "tickettypes", "tickets", "jenistiket"]),
        ("seats", ["seat", "seats", "seatss", "seatno", "seatnumber", "seatnumbers", "kerusi", "tempatduduk"]),
        ("ticket", ["bookingid", "bookingno", "bookingnumber", "bookingref", "bookingreference", "bookingcode",
                    "confirmationid", "confirmationno", "confirmationnumber", "confirmationcode",
                    "referenceno", "orderid", "orderno", "transactionid"]),
        ("screen", ["experience", "format", "halltype"])
    ]

    /// Letters only, lower-case, then the closest canonical label within a small edit distance
    /// (0 for words up to 4 letters, 1 up to 8, 2 beyond). Lines longer than a label are ignored.
    static func fuzzyLabel(_ raw: String) -> String? {
        let s = raw.lowercased().filter(\.isLetter)
        guard (4...20).contains(s.count), raw.filter(\.isNumber).isEmpty else { return nil }
        let allowed = s.count <= 4 ? 0 : s.count <= 8 ? 1 : 2
        var best: (key: String, d: Int)?
        for (key, words) in canonicalLabels {
            for w in words where abs(w.count - s.count) <= allowed {
                let d = editDistance(s, w)
                if d <= allowed, d < (best?.d ?? .max) { best = (key, d) }
            }
        }
        return best?.key
    }

    static func editDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var prev = Array(0...b.count)
        for i in 1...a.count {
            var cur = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[b.count]
    }

    static func parse(_ raw: String, today: Date = Date()) -> ParsedReceipt {
        let lines = raw.replacingOccurrences(of: "\r", with: "")
            .components(separatedBy: "\n")
            .map { fixDigitConfusions($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }

        // 1. Collect label → value
        var v: [String: String] = [:]
        var firstLabel: Int?          // index of the first labelled line; the title sits above it
        var i = 0
        while i < lines.count {
            let line = lines[i]
            if let kv = Rx.groups("^([^:：]{2,28})[:：]\\s*(.+)$", in: line), let k = labelOf(kv[1]), v[k] == nil {
                if firstLabel == nil { firstLabel = i }
                v[k] = kv[2].trimmingCharacters(in: .whitespaces)
                i += 1; continue
            }
            let parts = Rx.split(line, by: columnSplit)
            let keys = parts.map(labelOf)
            if !keys.isEmpty, keys.allSatisfy({ $0 != nil }), i + 1 < lines.count {
                if firstLabel == nil { firstLabel = i }
                let next = lines[i + 1]
                if keys.count == 1 {
                    if v[keys[0]!] == nil { v[keys[0]!] = next }
                } else {
                    let vals = Rx.split(next, by: columnSplit)
                    for (j, k) in keys.enumerated() where v[k!] == nil {
                        v[k!] = vals.count == keys.count ? vals[j] : next
                    }
                }
                i += 2; continue
            }
            let words = line.split(separator: " ").map(String.init)
            if words.count == 2, words.allSatisfy({ labelOf($0) != nil }), i + 1 < lines.count {
                if firstLabel == nil { firstLabel = i }
                for w in words { let k = labelOf(w)!; if v[k] == nil { v[k] = lines[i + 1] } }
                i += 2; continue
            }
            i += 1
        }

        let all = lines.joined(separator: "\n")
        var out = ParsedReceipt()

        // 2. Time first: it can carry the real date of an after-midnight show, e.g. "2:30AM (Fri 18 Dec)"
        // A labelled value may be written loosely ("9.30", "9 PM"); elsewhere only a clear time counts,
        // so a price (22.50) or a date (18.12.2026) is never taken for the showtime.
        out.time = v["time"].flatMap { findTime($0, labelled: true) }
            ?? v["date"].flatMap { findTime($0) }
            ?? findTime(all)
        var day: DateComponents?
        if let t = v["time"], let p = Rx.groups("\\(([^)]+)\\)", in: t) {
            day = findDate(p[1], today: today)
            if day != nil { out.afterMidnight = true }
        }
        if day == nil { day = findDate(v["date"] ?? "", today: today) ?? findDate(all, today: today) }
        out.day = day

        // 3. Cinema: "Penang - Queensbay Mall" → place Penang, cinema Queensbay Mall
        if let c = v["cinema"] {
            let p = Rx.split(c, by: "\\s+[-–—]\\s+")
            if p.count == 2 {
                // "Mega Cineplex - Riverfront Sungai Petani" has the cinema first, then the place.
                let brandFirst = Rx.groups("\\b(cineplex|cinemas?|gsc|tgv|mbo|lfs|mmcineplexes)\\b", in: p[0]) != nil
                out.place = brandFirst ? p[1] : p[0]
                out.cinema = brandFirst ? p[0] : p[1]
            } else { out.cinema = c }
        }
        // Title: labelled, or (GSC style) the unlabelled line(s) above the first label.
        var title = v["title"] ?? ""
        if title.isEmpty, let first = firstLabel, first > 0 {
            title = lines[0..<first].filter(isTitleCandidate).prefix(2).joined(separator: " ")
        }
        let split = splitTitleTags(title)
        if !split.title.isEmpty { out.title = split.title }
        if !split.tags.isEmpty { out.screen = split.tags.joined(separator: " / ") }

        // 4. Hall
        let hallSrc = v["hall"] ?? Rx.groups("\\b(?:hall|dewan|screen|auditorium)\\s*[#:]?\\s*\\w{1,4}\\b", in: all)?[0]
        if let h = hallSrc, !h.isEmpty {
            if let m = Rx.groups("(?:hall|dewan|screen|auditorium|theatre)?\\s*[#:]?\\s*([A-Za-z0-9]{1,5})\\s*$", in: h) {
                out.hall = m[1].uppercased()
            } else {
                out.hall = h.uppercased()
            }
        }

        // 5. Seats — OCR-tolerant: "F1O, Fl1" → F10, F11
        var seats = seatCodes(in: Seat.expandRanges(v["seats"] ?? ""))
        if seats.isEmpty {
            // No Seats label found: take a line made only of seat codes, e.g. "FIO,F1l".
            for line in lines where isSeatLine(line) {
                seats = seatCodes(in: line)
                if !seats.isEmpty { break }
            }
        }
        out.seats = seats

        // 6. Ticket type: "Adult-MBR : 2" → "Adult"
        if let t = v["ttype"] {
            let first = Rx.split(t, by: ":|\\s[x×]\\s").first ?? ""
            let name = (Rx.split(first, by: "[-–(]").first ?? "").trimmingCharacters(in: .whitespaces)
            if !name.isEmpty, Int(name) == nil { out.ticketType = name.capitalized }
            // Number of tickets: every "… : 2" / "x 2" on the line, summed (e.g. Adult : 2, Child : 1)
            let counts = Rx.all("(?::|\\bx|×)\\s*([0-9OoIl]{1,2})\\b", in: t).compactMap { Int(digitsOnly($0[1])) }
            if !counts.isEmpty { out.ticketCount = counts.reduce(0, +) }
        }

        // 7. Booking number, screen type
        if let t = v["ticket"], let m = Rx.groups("[A-Za-z0-9-]{4,}", in: t) { out.bookingNo = m[0].uppercased() }
        if let s = v["screen"], !s.isEmpty { out.screen = s }   // an explicit label wins over title tags
        return out
    }

    // MARK: - OCR clean-up

    /// Text recognition sometimes reads 0 as O and 1 as l/I. Inside numbers that is never right,
    /// so fix letters that sit right after a digit (or a time separator): "F1O" → "F10", "2:3O" → "2:30".
    /// A letter *before* a digit is left alone, because cinema rows really can be O or I (seat O10).
    static func fixDigitConfusions(_ s: String) -> String {
        var t = s
        for _ in 0..<2 {   // twice, so "1OO" becomes "100"
            // Only O/o here — D and Q stay, so "2D", "4DX" and "17Dec" are untouched.
            t = t.replacingOccurrences(of: "(?<=[0-9])[Oo]|(?<=[0-9][:.])[Oo]", with: "0", options: .regularExpression)
            t = t.replacingOccurrences(of: "(?<=[0-9])[Il|](?![a-z])", with: "1", options: .regularExpression)
        }
        return t
    }

    /// Maps look-alike letters to digits, for parts that must be a number.
    static func digitsOnly(_ s: String) -> String {
        let map: [Character: Character] = ["O": "0", "o": "0", "Q": "0", "D": "0", "I": "1", "l": "1", "|": "1", "i": "1",
                                           "S": "5", "s": "5", "B": "8", "Z": "2", "z": "2"]
        return String(s.map { map[$0] ?? $0 })
    }

    /// True when a whole line is just seat codes separated by , ; / & or spaces.
    static func isSeatLine(_ line: String) -> Bool {
        let token = "(?-i:[A-Z]{1,2})\\s*-?\\s*(?:[0-9][0-9OoQDIl|SZB]{0,2}|[OoIl][0-9OoIl]{1,2})"
        return Rx.groups("^\\s*" + token + "(?:\\s*[,;/&]\\s*" + token + "|\\s+" + token + ")*\\s*$", in: line) != nil
    }

    /// Seat codes such as "F10,F11", "F-10 F11" or OCR'd "F1O, Fl1".
    /// The row (letters) is kept as read; the seat number part has look-alike letters turned into digits.
    static func seatCodes(in text: String) -> [String] {
        // Row = 1–2 CAPITAL letters (a lowercase l/o next to it is a misread digit, as in "Fl1").
        Rx.all("\\b((?-i:[A-Z]{1,2}))\\s*-?\\s*([0-9][0-9OoQDIl|SZB]{0,2}|[OoIl][0-9OoIl]{1,2})\\b", in: text).compactMap { m in
            let number = digitsOnly(m[2])
            guard !number.isEmpty, number.allSatisfy(\.isNumber) else { return nil }
            return m[1].uppercased() + number
        }
    }

    // MARK: - Title

    /// Skips lines above the first label that aren't the movie name:
    /// age ratings ("13", "P13", "18SG"), bare numbers, dates/times and app chrome.
    static func isTitleCandidate(_ line: String) -> Bool {
        let l = line.trimmingCharacters(in: .whitespaces)
        guard l.count >= 2 else { return false }
        if Rx.groups("^[\\d\\s.,:/-]+$", in: l) != nil { return false }
        if Rx.groups("^(U|P|PG|PG-?13|NC-?16|M18|R21|18SG|18SX|18PL|18|16|13|TBC|TBA)\\d*$", in: l) != nil { return false }
        if Rx.groups("\\b(confirmation|booking|e-?ticket|receipt|transaction|thank you|qr code|scan this|ticket details)\\b", in: l) != nil { return false }
        if l.count < 30, findTime(l) != nil || findDate(l, today: Date()) != nil { return false }
        return true
    }

    /// "(Atmos) (Infinity Vision) Avengers: Doomsday" → title "Avengers: Doomsday", tags ["Atmos", "Infinity Vision"].
    /// Also takes known format tags off the end, e.g. "Wicked (IMAX 2D)".
    static func splitTitleTags(_ raw: String) -> (title: String, tags: [String]) {
        var title = raw.trimmingCharacters(in: .whitespaces)
        var tags: [String] = []
        if let m = Rx.groups("^((?:\\s*[\\(\\[][^\\)\\]]{1,30}[\\)\\]])+)\\s*(.+)$", in: title) {
            tags += Rx.all("[\\(\\[]([^\\)\\]]+)[\\)\\]]", in: m[1]).map { $0[1].trimmingCharacters(in: .whitespaces) }
            title = m[2]
        }
        let formats = "2D|3D|IMAX|ATMOS|DOLBY|DOLBY ATMOS|4DX|SCREENX|ONYX|MX4D|D-BOX|INFINITY VISION|BEANIE|INDULGE|PREMIERE|DELUXE|GOLD CLASS|FAMILY FRIENDLY|PLAY\\+|LUXE|FLEXOUND"
        while let m = Rx.groups("^(.+?)\\s*[\\(\\[]((?:\\s*(?:" + formats + ")\\s*)+)[\\)\\]]$", in: title) {
            tags.append(m[2].trimmingCharacters(in: .whitespaces))
            title = m[1]
        }
        return (title.trimmingCharacters(in: .whitespaces), tags.filter { !$0.isEmpty })
    }

    // MARK: - Dates and times

    private static let months: [String: Int] = [
        "jan": 1, "feb": 2, "mar": 3, "mac": 3, "apr": 4, "may": 5, "mei": 5, "jun": 6, "jul": 7,
        "aug": 8, "ogo": 8, "sep": 9, "oct": 10, "okt": 10, "nov": 11, "dec": 12, "dis": 12
    ]

    private static let monthNames = ["january", "february", "march", "april", "may", "june", "july", "august",
                                     "september", "october", "november", "december", "januari", "februari", "mac",
                                     "mei", "jun", "julai", "ogos", "oktober", "disember"]

    /// "Dec", "Sept", "Disember" → month number. Other words that start alike ("Junior", "Marvel") are not months.
    private static func month(_ word: String) -> Int? {
        let w = word.lowercased()
        guard w.count >= 3, monthNames.contains(where: { $0.hasPrefix(w) }) else { return nil }
        return months[String(w.prefix(3))]
    }

    /// Only dates that exist: no 45/19, no 31 February.
    private static func real(_ y: Int?, _ m: Int?, _ d: Int?) -> DateComponents? {
        guard let y, let m, let d else { return nil }
        let c = DateComponents(year: y, month: m, day: d)
        var probe = c
        probe.calendar = Calendar(identifier: .gregorian)
        return probe.isValidDate ? c : nil
    }

    /// A date written without a year is taken as the next time that date comes round.
    static func inferYear(month: Int, day: Int, today: Date) -> DateComponents {
        let cal = Calendar.current
        let start = cal.startOfDay(for: today)
        var y = cal.component(.year, from: today)
        if let d = cal.date(from: DateComponents(year: y, month: month, day: day)),
           start.timeIntervalSince(d) > 60 * 86_400 { y += 1 }
        return DateComponents(year: y, month: month, day: day)
    }

    static func findDate(_ t: String, today: Date) -> DateComponents? {
        guard !t.isEmpty else { return nil }
        for m in Rx.all("\\b(\\d{4})-(\\d{1,2})-(\\d{1,2})\\b", in: t) {
            if let c = real(Int(m[1]), Int(m[2]), Int(m[3])) { return c }
        }
        for m in Rx.all("\\b(\\d{1,2})[/.-](\\d{1,2})[/.-](\\d{4}|\\d{2})\\b", in: t) {
            guard var y = Int(m[3]) else { continue }
            if y < 100 { y += 2000 }
            if let c = real(y, Int(m[2]), Int(m[1])) { return c }
        }
        // "18 Dec 2026", "18Dec2026", "18-Dec-26", "18th December"
        for m in Rx.all("(?<!\\d)(\\d{1,2})(?:st|nd|rd|th)?[\\s-]*([A-Za-z]{3,9})\\.?,?(?:[\\s-]*(\\d{4})|-(\\d{2})(?!\\d))?", in: t) {
            guard let mo = month(m[2]), let d = Int(m[1]) else { continue }
            let y = Int(m[3]) ?? Int(m[4]).map { $0 + 2000 }
            let c = y == nil ? inferYear(month: mo, day: d, today: today) : DateComponents(year: y, month: mo, day: d)
            if let ok = real(c.year, c.month, c.day) { return ok }
        }
        for m in Rx.all("\\b([A-Za-z]{3,9})\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b,?(?:\\s+(\\d{4}))?", in: t) {
            guard let mo = month(m[1]), let d = Int(m[2]) else { continue }
            let c = Int(m[3]).map { DateComponents(year: $0, month: mo, day: d) } ?? inferYear(month: mo, day: d, today: today)
            if let ok = real(c.year, c.month, c.day) { return ok }
        }
        return nil
    }

    /// The first clear time in the text: "9:30 PM", "9.30pm", "21:30", "9 PM". A dotted time without am/pm
    /// ("21.30") is only trusted when the line is labelled, or when it isn't part of a price or a date.
    static func findTime(_ t: String, labelled: Bool = false) -> (hour: Int, minute: Int)? {
        let patterns = ["(?<![\\d.:/])(\\d{1,2})[:.](\\d{2})\\s*([ap])\\.?\\s?m\\b",
                        "(?<![\\d.:/])(\\d{1,2})()\\s*([ap])\\.?m\\b",
                        "(?<![\\d.:/])(\\d{1,2}):(\\d{2})(?![\\d/])()",
                        labelled ? "(?<![\\d.:/])(\\d{1,2})\\.(\\d{2})(?![\\d./])()"
                                 : "(?<![\\d.:/])(?<!rm)(?<!rm )(?<!\\$)(\\d{1,2})\\.(\\d{2})(?![\\d./])()"]
        for p in patterns {
            for m in Rx.all(p, in: t) {
                guard var h = Int(m[1]) else { continue }
                let mi = Int(m[2]) ?? 0
                guard mi < 60 else { continue }
                let ap = m[3].lowercased()
                if !ap.isEmpty && !(1...12).contains(h) && h > 23 { continue }
                if ap == "p", h < 12 { h += 12 }
                if ap == "a", h == 12 { h = 0 }
                if h < 24 { return (h, mi) }
            }
        }
        return nil
    }
}
