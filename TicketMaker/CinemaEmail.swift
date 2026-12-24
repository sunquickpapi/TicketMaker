import Foundation

// MARK: - Booking emails that hold the details themselves
//
// GSC's email only has a link (see GSCTicket). TGV, Mega Cineplex and MBO write the booking in the
// email, each in its own layout. This turns such an email (HTML, or text copied from Mail) into
// "Label: value" lines that ReceiptParser already reads. Everything happens on the iPhone.
//
// Any other cinema is read too when its email labels the details (Movie, Cinema, Date, Time, Seats).
//
// The automation hands over every email that arrives, so this must be strict: it only answers when
// film, cinema, date, time and seats are all there. Newsletters, payment receipts, flights and
// concerts never become a ticket.

enum CinemaEmail {
    struct Found {
        let text: String        // "Movie: …\nCinema: …"
        let source: String      // "TGV email"
    }

    /// Any cinema's booking email.
    static func read(_ raw: String) -> Found? {
        let lines = plainLines(raw)
        return tgv(lines) ?? labelled(lines) ?? general(lines)
    }

    /// Only the layouts ReceiptParser can't read by itself, for text pasted into the editor.
    static func readSpecialLayout(_ raw: String) -> Found? {
        let lines = plainLines(raw)
        return tgv(lines) ?? labelled(lines)
    }

    // MARK: TGV — no labels, always in this order:
    // SHOW YOUR CODE AT ENTRY POINT · film · cinema · hall or experience · "4 Dec 2024, 10:00 PM" · "G11, G12"

    private static func tgv(_ lines: [String]) -> Found? {
        guard let start = lines.firstIndex(where: { $0.uppercased().contains("SHOW YOUR CODE") }),
              let when = lines[start...].firstIndex(where: {
                  Rx.groups("^\\d{1,2} [A-Za-z]{3,9} \\d{4},? \\d{1,2}:\\d{2} ?[AP]M$", in: $0) != nil
              }),
              when - start >= 3, when + 1 < lines.count, ReceiptParser.isSeatLine(lines[when + 1]) else { return nil }

        let about = Array(lines[(start + 1)..<when])        // film, cinema, then hall and/or experience
        var out = ["Movie: \(about[0])"]
        let cinema = nice(about[1])
        out.append("Cinema: " + (cinema.uppercased().hasPrefix("TGV") ? cinema : "TGV \(cinema)"))
        for extra in about.dropFirst(2).prefix(2) {
            if let m = Rx.groups("^(?:HALL|SCREEN)\\s*([A-Z0-9]{1,4})$", in: extra) {
                out.append("Hall: \(m[1])")
            } else {
                out.append("Experience: \(extra)")
            }
        }
        if let m = Rx.groups("^(.+\\d{4}),? (\\d{1,2}:\\d{2} ?[AP]M)$", in: lines[when]) {
            out += ["Date: \(m[1])", "Time: \(m[2])"]
        }
        out.append("Seats: \(lines[when + 1])")
        if let no = lines.lazy.compactMap({ Rx.groups("^Order No\\.?\\s*:?\\s*([A-Z0-9-]{4,})$", in: $0) }).first {
            out.append("Booking ID: \(no[1])")
        }
        return Found(text: out.joined(separator: "\n"), source: "TGV email")
    }

    // MARK: Mega Cineplex, MBO — labels, with the seats inside the tickets line:
    // "2 x Normal RM15.00 (C10, C11)" · "4 x Adult Standard (RM64.00 - F11, F10, F9, F8)"

    private static let labels: [String: String] = [
        "movie": "movie", "cinema": "cinema", "hall number": "hall", "hall": "hall", "date": "date", "time": "time",
        "tickets": "tickets", "booking #": "number", "confirmation id": "number",
        // Only to know where the one before ends.
        "reference #": "", "food and drink": "", "booking fee": "", "ticket vouchers used": "",
        "pickup comments": "", "total payment": ""
    ]

    private static func labelled(_ lines: [String]) -> Found? {
        var fields: [String: [String]] = [:]
        var current: String?
        for line in lines {
            var key = line, rest = ""
            if let colon = line.firstIndex(of: ":") {
                key = String(line[..<colon])
                rest = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            if let name = labels[key.trimmingCharacters(in: .whitespaces).lowercased()] {
                current = name.isEmpty || fields[name] != nil ? nil : name      // the first one counts
                if let c = current { fields[c] = rest.isEmpty ? [] : [rest] }
                continue
            }
            // MBO puts the ":" on its own line.
            if let c = current, line != ":" { fields[c, default: []].append(line) }
        }

        let ticketLines = (fields["tickets"] ?? []).filter { Rx.groups("^\\d{1,2} ?x ", in: $0) != nil }
        let seats = ticketLines.flatMap { line in
            Rx.all("\\(([^()]*)\\)", in: line).flatMap { m -> [String] in
                m[1].replacingOccurrences(of: "RM ?[\\d.,]+\\s*-?", with: "", options: .regularExpression)
                    .components(separatedBy: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter(ReceiptParser.isSeatLine)
            }
        }
        guard let movie = fields["movie"]?.first, let cinema = fields["cinema"]?.first,
              let date = fields["date"]?.first, let time = fields["time"]?.first,
              ReceiptParser.findDate(date, today: Date()) != nil, ReceiptParser.findTime(time, labelled: true) != nil,
              !seats.isEmpty else { return nil }

        // "Ghost Train (K)": the letter is the film's language, not part of its name.
        let title = movie.replacingOccurrences(of: "\\s*\\([A-Z]{1,2}\\)$", with: "", options: .regularExpression)
        let isMBO = lines.contains { $0.uppercased().contains("MBO CINEMAS") }
        let isMega = cinema.uppercased().contains("MEGA CINEPLEX")
        var out = ["Movie: \(title)", "Cinema: " + (isMBO && !cinema.uppercased().contains("MBO") ? "MBO \(cinema)" : cinema)]
        if let hall = fields["hall"]?.first { out.append("Hall: \(hall)") }
        out += ["Date: \(date)", "Time: \(time)", "Seats: \(seats.joined(separator: ", "))"]
        let types = ticketLines.compactMap { Rx.groups("^(\\d{1,2}) ?x (.+?)\\s+(?:RM ?\\d|\\()", in: $0) }
        if !types.isEmpty { out.append("Ticket Type: " + types.map { "\($0[2]) : \($0[1])" }.joined(separator: ", ")) }
        if let format = fields["movie"]?.dropFirst().first, format.count <= 12 { out.append("Experience: \(format)") }
        if let no = fields["number"]?.first { out.append("Booking ID: \(no)") }
        return Found(text: out.joined(separator: "\n"),
                     source: isMega ? "Mega Cineplex email" : isMBO ? "MBO email" : "cinema email")
    }

    // MARK: Any other cinema — "Label: value", or the value on the next line

    private static let generalLabels: [String: String] = {
        let names: [(String, [String])] = [
            ("movie", ["movie", "movie title", "movie name", "film", "film title", "film name", "tajuk", "tajuk filem", "filem"]),
            ("cinema", ["cinema", "cinema name", "cinema location", "location", "venue", "outlet", "branch", "theatre", "pawagam", "lokasi"]),
            ("hall", ["hall", "hall name", "hall no", "hall number", "screen", "screen no", "auditorium", "dewan", "cinema hall"]),
            ("date", ["date", "show date", "showdate", "movie date", "session date", "tarikh", "date & time", "date and time",
                      "show date & time", "session", "session time", "showtime", "show time", "screening"]),
            ("time", ["time", "movie time", "start time", "masa"]),
            ("seats", ["seat", "seats", "seat(s)", "seat no", "seat nos", "seat number", "seat numbers", "seats selected", "kerusi", "no kerusi", "tempat duduk"]),
            ("type", ["ticket type", "ticket types", "jenis tiket"]),
            ("number", ["booking id", "booking no", "booking number", "booking ref", "booking reference", "booking code", "booking #",
                        "order id", "order no", "order number", "confirmation id", "confirmation no", "confirmation number",
                        "confirmation code", "reference no", "reference number", "transaction id", "transaction no"]),
            ("", ["total", "total payment", "total amount", "amount", "subtotal", "booking fee", "payment method", "name", "email",
                  "tickets", "ticket", "quantity", "food and drink", "food & beverage", "f&b", "transaction date", "transaction time",
                  "purchase date", "booking date", "order date", "payment date"])
        ]
        return Dictionary(names.flatMap { field, labels in labels.map { ($0, field) } }, uniquingKeysWith: { a, _ in a })
    }()

    private static func general(_ lines: [String]) -> Found? {
        // It has to be about a cinema, not a flight, a train or a concert.
        let all = lines.joined(separator: " ")
        guard Rx.groups("\\b(?:cinemas?|cineplex(?:es)?|mmcineplexes|pawagam|gsc|tgv|mbo|lfs|imax)\\b", in: all) != nil else { return nil }

        var fields: [String: [String]] = [:]
        var current: String?
        for line in lines {
            var key = line, rest = ""
            if let colon = line.firstIndex(of: ":") {
                key = String(line[..<colon])
                rest = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            key = key.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .*•-"))
            if let name = generalLabels[key] {
                current = nil
                if name == "date", fields["date"] != nil, fields["time"] == nil {
                    current = "time"                                    // "Date" first, then "Showtime"
                } else if !name.isEmpty, fields[name] == nil {
                    current = name
                }
                if let c = current { fields[c] = rest.isEmpty ? [] : [rest] }
                continue
            }
            if let c = current, line != ":" { fields[c, default: []].append(line) }
        }

        guard let movie = fields["movie"]?.first, movie.count <= 120,
              let cinema = fields["cinema"]?.first, cinema.count <= 90,
              let when = fields["date"]?.first else { return nil }
        let whenLines = [when, fields["time"]?.first ?? "", fields["date"]?.dropFirst().first ?? ""].filter { !$0.isEmpty }
        guard let date = whenLines.first(where: { ReceiptParser.findDate($0, today: Date()) != nil }),
              let time = whenLines.reversed().first(where: { clock($0) != nil }), let t = clock(time) else { return nil }

        // "F10, F11", one per line, or "F10 (Adult)"
        var seats: [String] = []
        for (i, line) in (fields["seats"] ?? []).enumerated() {
            guard i == 0 || ReceiptParser.isSeatLine(line) || Rx.groups("^[A-Z]{1,2}-?\\d{1,3} ?\\(", in: line) != nil else { break }
            seats += ReceiptParser.seatCodes(in: Seat.expandRanges(line))
        }
        guard !seats.isEmpty else { return nil }

        var out = ["Movie: \(movie)", "Cinema: \(cinema)"]
        if let hall = fields["hall"]?.first, hall.count <= 30 { out.append("Hall: \(hall)") }
        out += ["Date: \(date)", String(format: "Time: %02d:%02d", t.hour, t.minute), "Seats: \(seats.joined(separator: ", "))"]
        if let type = fields["type"]?.first, type.count <= 40 { out.append("Ticket Type: \(type)") }
        if let no = fields["number"]?.first, no.count <= 30 { out.append("Booking ID: \(no)") }
        return Found(text: out.joined(separator: "\n"), source: "cinema email")
    }

    /// The time in a value; a dotted "21.30" only counts when it isn't part of a date.
    private static func clock(_ s: String) -> (hour: Int, minute: Int)? {
        ReceiptParser.findTime(s) ?? (ReceiptParser.findDate(s, today: Date()) == nil ? ReceiptParser.findTime(s, labelled: true) : nil)
    }

    // MARK: Text

    /// The visible lines of an email. Table cells end up on their own lines, as they do when copied from Mail.
    static func plainLines(_ raw: String) -> [String] {
        var t = raw
        if Rx.groups("<(?:html|body|table|div|td|br|p)\\b", in: t) != nil {
            for block in ["style", "script", "head", "title"] {
                t = t.replacingOccurrences(of: "<\(block)\\b[\\s\\S]*?</\(block)>", with: " ", options: [.regularExpression, .caseInsensitive])
            }
            t = t.replacingOccurrences(of: "[\\r\\n]+", with: " ", options: .regularExpression)
            t = t.replacingOccurrences(of: "</?(?:br|p|div|tr|td|th|table|tbody|h[1-6]|li|ul|center)\\b[^>]*>", with: "\n",
                                       options: [.regularExpression, .caseInsensitive])
            t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            for (entity, char) in [("&nbsp;", " "), ("&#160;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&apos;", "'"),
                                   ("&rsquo;", "’"), ("&ndash;", "–"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] {
                t = t.replacingOccurrences(of: entity, with: char)
            }
        }
        let lines = t.components(separatedBy: CharacterSet(charactersIn: "\n\r\t"))
            .map {
                $0.replacingOccurrences(of: "[\\s\\u00A0\\u200B\\uFEFF]+", with: " ", options: .regularExpression)
                    .replacingOccurrences(of: "^(?:> ?)+", with: "", options: .regularExpression)     // a forwarded email
                    .trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
        return withoutForwardingHeaders(lines)
    }

    /// A forwarded email starts with From / Date / Subject / To. That date is when the email was sent,
    /// so those lines are left out.
    private static func withoutForwardingHeaders(_ lines: [String]) -> [String] {
        var out: [String] = []
        var inHeader = false, valueNext = false
        for line in lines {
            if Rx.groups("forwarded message|original message", in: line) != nil { inHeader = true; valueNext = false; continue }
            if inHeader {
                if let m = Rx.groups("^(?:From|Date|Sent|Subject|To|Cc|Reply-To)\\s*:\\s*(.*)$", in: line) {
                    valueNext = m[1].isEmpty
                    continue
                }
                if valueNext || line.contains("@") { valueNext = false; continue }
                inHeader = false
            }
            out.append(line)
        }
        return out
    }

    /// "CENTRAL I-CITY" → "Central I-City"; short names and initials stay ("IOI", "KLCC").
    private static func nice(_ s: String) -> String {
        guard s == s.uppercased() else { return s }
        return s.split(separator: " ").map { word in
            let w = String(word)
            return w.count <= 3 || !w.contains(where: { "AEIOU".contains($0) }) ? w : w.capitalized
        }.joined(separator: " ")
    }
}
