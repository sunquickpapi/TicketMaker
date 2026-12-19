import UIKit
import SwiftUI
import Observation

@Observable
final class AppModel {
    /// One model for the app and its Shortcuts actions, so an import shows up straight away.
    static let shared = AppModel()

    /// Every booking the user has made (newest first once sorted for display).
    var bookings: [Booking] = []
    /// The booking open in the editor.
    var currentID: UUID
    var settings = AppSettings()

    var receipt = ""
    /// The receipt text the tickets were last filled from. When `receipt` differs
    /// (the user edited it or typed new text), the editor offers "Fill tickets" again.
    var filledReceipt = ""
    var receiptNeedsFill: Bool {
        let t = receipt.trimmingCharacters(in: .whitespacesAndNewlines)
        return !t.isEmpty && t != filledReceipt.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    var found = ""
    var status = ""

    // TMDB
    var tmdbKey: String = KeyStore.read()
    var poster: UIImage?                 // poster of the current booking's movie
    var matches: [TMDB.Movie] = []       // other TMDB results for "Wrong movie?"
    var tmdbBusy = false
    var tmdbMessage = ""
    var hasTMDBKey: Bool { !tmdbKey.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Set when a "How was it?" reminder is tapped; My Tickets opens that Movie night page.
    var openNight: UUID?
    /// Set when a movie-night anniversary reminder is tapped; Friends opens that friend.
    var openFriend: String?
    /// Photo, emoji and phone per friend (Friends → Edit).
    var friendProfiles: [String: FriendProfile] = FriendProfileStore.load()

    /// Films the user wants to see (Discover → Watchlist).
    var watchlist: [WatchItem] = WatchlistStore.load()

    @ObservationIgnored private var reminderTask: Task<Void, Never>?

    /// The booking being edited. Reading/writing it goes straight to `bookings`.
    var booking: Booking {
        get { bookings.first { $0.id == currentID } ?? bookings[0] }
        set {
            if let i = bookings.firstIndex(where: { $0.id == newValue.id }) { bookings[i] = newValue }
            else { bookings.insert(newValue, at: 0) }
            currentID = newValue.id
        }
    }

    /// Bookings shown in My Tickets: filled-in ones, soonest first.
    var savedBookings: [Booking] { bookings.filter { !$0.isDraft && $0.isSaved } }
    /// The booking in the editor has details but hasn't been saved to My Tickets yet.
    var bookingNeedsSave: Bool { !booking.isDraft && !booking.isSaved }
    var upcoming: [Booking] { savedBookings.filter { !$0.isPast }.sorted { $0.date < $1.date } }
    var watched: [Booking] { savedBookings.filter { $0.isPast }.sorted { $0.date > $1.date } }
    var hasSavedBooking: Bool { !savedBookings.isEmpty }

    /// What Home previews use: the current booking if filled in, else a sample.
    /// Sample details for the style previews on Create. "Use <style>" always starts a new
    /// ticket, so the preview shows the sample film in your default colour, language and name,
    /// never the details of the last booking you opened.
    var previewBooking: Booking {
        var s = Booking.sample
        let d = settings
        s.theme = d.defaultTheme
        s.lang = d.defaultLang
        s.heading = d.defaultLang.strings.heading
        s.admit = d.defaultLang.strings.admit
        s.host = d.hostName
        return s
    }
    var previewPoster: UIImage? { nil }

    // MARK: Storage

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("bookings.json")
    }
    private static let legacyKey = "booking.v2"   // single booking from earlier versions

    init() {
        var list: [Booking] = []
        if let data = try? Data(contentsOf: AppModel.fileURL),
           let saved = try? JSONDecoder().decode([Booking].self, from: data) {
            list = saved
        } else if let data = UserDefaults.standard.data(forKey: AppModel.legacyKey),
                  let old = try? JSONDecoder().decode(Booking.self, from: data) {
            list = [old]          // bring the old single booking across
        }
        list.removeAll { $0.isDraft }
        let loadedSettings = AppSettings.load()
        let fresh = loadedSettings.newBooking()
        if list.isEmpty { list = [fresh] }
        let current = list.sorted { $0.createdAt > $1.createdAt }.first?.id ?? fresh.id
        settings = loadedSettings
        bookings = list
        currentID = current
        poster = PosterStore.load(list.first { $0.id == current }?.tmdbID)
    }

    func save() {
        let keep = bookings.filter { !$0.isDraft || $0.id == currentID }
        if let data = try? JSONEncoder().encode(keep) {
            try? data.write(to: AppModel.fileURL, options: .atomic)
        }
        scheduleReminders(for: booking)
    }

    func saveSettings() {
        settings.save()
        Task {
            for b in savedBookings { await Reminders.schedule(b, settings: settings) }
            for w in watchlist { await ReleaseReminders.schedule(w, settings: settings) }
            await FriendReminders.schedule(friends, settings: settings)
        }
    }

    // MARK: Watchlist

    func isWatching(_ movieID: Int) -> Bool { watchlist.contains { $0.id == movieID } }

    /// Adds the film to the Watchlist (with a release-day reminder if it isn't out yet), or removes it.
    func toggleWatch(_ movie: TMDB.Movie) {
        if isWatching(movie.id) {
            removeWatch(movie.id)
        } else {
            let item = WatchItem(movie)
            watchlist.insert(item, at: 0)
            WatchlistStore.save(watchlist)
            let s = settings
            Task { await ReleaseReminders.schedule(item, settings: s) }
        }
    }

    func removeWatch(_ movieID: Int) {
        watchlist.removeAll { $0.id == movieID }
        WatchlistStore.save(watchlist)
        ReleaseReminders.cancel(movieID)
    }

    /// A saved booking for this film, if the user already planned it.
    func plannedBooking(for movieID: Int) -> Booking? {
        savedBookings.filter { $0.tmdbID == movieID }.min { abs($0.date.timeIntervalSinceNow) < abs($1.date.timeIntervalSinceNow) }
    }

    // MARK: Choosing / creating bookings

    /// Opens an existing booking in the editor.
    func select(_ id: UUID) {
        guard bookings.contains(where: { $0.id == id }) else { return }
        currentID = id
        poster = PosterStore.load(booking.tmdbID)
        resetEditorState()
    }

    /// Starts a new, empty booking (drops an untouched draft first).
    func startNew(style: TicketStyle? = nil) {
        bookings.removeAll { $0.isDraft || !$0.isSaved }   // leftovers that were never saved
        let b = settings.newBooking(style: style)
        bookings.insert(b, at: 0)
        currentID = b.id
        poster = nil
        resetEditorState()
        status = "New ticket. Paste, screenshot or scan your booking receipt."
    }

    /// Starts a new booking for a movie picked in Discover.
    @MainActor
    func startNew(from movie: TMDB.Movie) async {
        startNew()
        var b = booking
        b.title = movie.title
        booking = b
        await useMovie(movie)
        status = "Add your cinema and seats, or paste the receipt once you've booked."
    }

    /// Changes one saved booking in place (used by the Movie Diary for rating and note).
    func update(_ id: UUID, _ change: (inout Booking) -> Void) {
        guard let i = bookings.firstIndex(where: { $0.id == id }) else { return }
        change(&bookings[i])
    }

    func duplicate(_ id: UUID) {
        guard var copy = bookings.first(where: { $0.id == id }) else { return }
        copy.id = UUID()
        copy.createdAt = Date()
        copy.guests = [:]
        copy.hostSeat = ""
        copy.rating = 0
        copy.diaryNote = ""
        bookings.insert(copy, at: 0)
        save()
    }

    /// "Save to My Tickets": the booking appears in My Tickets and its reminders are set.
    func saveToMyTickets() {
        var b = booking
        b.isSaved = true
        booking = b
        status = "Saved to My Tickets."
    }

    func delete(_ id: UUID) {
        guard let b = bookings.first(where: { $0.id == id }) else { return }
        Reminders.cancel(b)
        bookings.removeAll { $0.id == id }
        for name in b.photos where !bookings.contains(where: { $0.photos.contains(name) }) { NightPhotos.delete(name) }
        if bookings.isEmpty { bookings = [settings.newBooking()] }
        if currentID == id {
            currentID = bookings[0].id
            poster = PosterStore.load(booking.tmdbID)
        }
        save()
    }

    private func resetEditorState() {
        receipt = ""
        filledReceipt = ""
        found = ""
        matches = []
        tmdbMessage = ""
        status = ""
    }

    private func scheduleReminders(for b: Booking) {
        guard settings.remindersOn else { return }
        reminderTask?.cancel()
        let s = settings
        reminderTask = Task {
            try? await Task.sleep(for: .seconds(1.5))   // wait until typing stops
            guard !Task.isCancelled else { return }
            await Reminders.schedule(b, settings: s)
            await FriendReminders.schedule(self.friends, settings: s)
        }
    }

    func reset() {
        let style = booking.style
        var b = Booking.sample
        b.id = booking.id
        b.style = style
        booking = b
        poster = nil
        matches = []
        tmdbMessage = ""
        receipt = ""
        found = ""
        status = "Sample restored."
    }

    /// Switches the ticket language, swapping the heading and strip text only if they
    /// still hold the default wording.
    func setLanguage(_ lang: TicketLang) {
        let old = booking.lang.strings, new = lang.strings
        if booking.heading == old.heading { booking.heading = new.heading }
        if booking.admit == old.admit { booking.admit = new.admit }
        booking.lang = lang
    }

    /// Reads `receipt` and fills the booking. Returns the names of key details the receipt lacked.
    @discardableResult
    /// Writes what a receipt gave into a booking (title, cinema, hall, seats, type, number, date and time).
    static func apply(_ p: ParsedReceipt, to b: inout Booking) {
        b.title = p.title ?? ""
        b.cinema = p.cinema ?? ""
        b.place = p.place ?? ""
        b.hall = p.hall ?? ""
        b.seats = p.seats.joined(separator: ", ")
        b.ticketType = p.ticketType ?? ""
        b.screen = p.screen ?? ""
        b.bookingNo = p.bookingNo ?? Booking.randomNumber()
        let cal = Calendar.current
        if var day = p.day {
            if let t = p.time { day.hour = t.hour; day.minute = t.minute; b.hasTime = true } else { b.hasTime = false }
            if let d = cal.date(from: day) { b.date = d }
        } else if let t = p.time {
            b.date = cal.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: b.date) ?? b.date
            b.hasTime = true
        }
    }

    // MARK: GSC e-ticket link

    /// Paste in the editor: fills the booking being edited from a GSC SelfPrint ticket link.
    @MainActor
    func fillFromGSCLink(_ url: URL) async throws -> [String] {
        receipt = try await GSCTicket.receiptText(from: url)
        return fillFromReceipt(source: "the GSC e-ticket")
    }

    /// Shortcuts: makes and saves a new booking from a GSC ticket link, leaving the one being edited alone.
    /// A ticket already in My Tickets (same booking number and day) isn't added twice.
    @MainActor
    func importGSCTicket(from url: URL) async throws -> (Booking, isNew: Bool) {
        let text = try await GSCTicket.receiptText(from: url)
        var p = ReceiptParser.parse(text)
        var seen = Set<String>()
        p.seats = p.seats.filter { seen.insert($0.uppercased()).inserted }
        guard p.title != nil || !p.seats.isEmpty else { throw GSCTicket.ImportError.noDetails }

        var b = settings.newBooking()
        Self.apply(p, to: &b)
        if let no = p.bookingNo,
           let old = savedBookings.first(where: { $0.bookingNo == no && Calendar.current.isDate($0.date, inSameDayAs: b.date) }) {
            return (old, false)
        }
        b.isSaved = true
        b.needsGuests = !p.seats.isEmpty   // ask "Who's coming?" the first time it's opened
        b.importedFrom = "GSC e-ticket"
        b.sourceLink = url.absoluteString
        bookings.append(b)
        save()

        // Poster, age rating, runtime and genres from TMDB (best effort).
        if hasTMDBKey, !b.title.isEmpty,
           let results = try? await TMDB.search(b.title, key: tmdbKey),
           let best = rankForShow(results, title: b.title, showDate: b.date).first,
           let d = try? await TMDB.details(best.id, key: tmdbKey) {
            update(b.id) { x in
                x.tmdbID = d.id
                x.title = d.title
                x.runtime = d.runtime
                x.certification = d.certification
                x.genres = d.genres.prefix(2).map(\.name).joined(separator: ", ")
                x.releaseYear = String((d.releaseDate ?? "").prefix(4))
                x.posterPath = d.posterPath
            }
            if let path = d.posterPath, let image = try? await TMDB.downloadPoster(path) {
                PosterStore.save(image, id: d.id)
            }
            save()
        }
        let saved = bookings.first { $0.id == b.id } ?? b
        let s = settings
        Task { await Reminders.schedule(saved, settings: s) }
        return (saved, true)
    }

    func fillFromReceipt(source: String = "the receipt") -> [String] {
        let text = receipt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            found = "Paste or scan a receipt first."
            return []
        }
        filledReceipt = receipt
        var p = ReceiptParser.parse(text)
        var seenSeats = Set<String>()
        p.seats = p.seats.filter { seenSeats.insert($0.uppercased()).inserted }   // "F10, F10" → "F10"
        let got = p.foundNames
        guard !got.isEmpty else {
            found = "Couldn’t find any booking details in that. Check it’s the receipt, or type the details below."
            return []
        }

        var b = booking   // keeps style, language, heading and strip text
        if (p.title ?? "") != b.title { b.clearMovie(); poster = nil; matches = [] }
        Self.apply(p, to: &b)
        booking = b

        var missing: [String] = []
        if p.title == nil { missing.append("movie title") }
        if p.day == nil { missing.append("date") }
        if p.time == nil { missing.append("showtime") }
        if p.seats.isEmpty { missing.append("seats") }

        var msg = "Filled from \(source): \(got.joined(separator: ", "))."
        let n = p.seats.count
        if n > 0 { msg += " \(n) ticket\(n == 1 ? "" : "s"), one per seat." }
        if p.afterMidnight { msg += " It’s an after-midnight show, so the tickets use the actual calendar date." }
        if !missing.isEmpty {
            msg += " Please add the \(missing.joined(separator: " and ")) — \(missing.count > 1 ? "they’re" : "it’s") not on the receipt."
        }
        // Cross-check: "Adult-MBR : 2" but only one seat read usually means OCR misread a seat.
        if let count = p.ticketCount, count > n, n > 0 {
            msg += " The receipt says \(count) tickets but only \(n) seat\(n == 1 ? " was" : "s were") read — please check Seats."
            missing.append("seats")   // jumps to the Seats field
        }
        found = msg
        status = missing.contains("movie title") ? "Type the movie title below." : "Tickets updated."
        return missing
    }

    // MARK: TMDB

    func saveKey(_ key: String) {
        KeyStore.save(key)
        tmdbKey = KeyStore.read()
    }

    /// Searches TMDB for the booking's title and applies the best match automatically
    /// (poster, rating, runtime). Other results stay in `matches` so the user can switch.
    @MainActor
    func findMovie(_ query: String? = nil) async {
        let title = (query ?? booking.title).trimmingCharacters(in: .whitespaces)
        guard hasTMDBKey, !title.isEmpty else { return }
        tmdbBusy = true
        tmdbMessage = "Looking up “\(title)” on TMDB…"
        defer { tmdbBusy = false }
        do {
            let results = try await TMDB.search(title, key: tmdbKey)
            let ranked = Array(rankForShow(results, title: title).prefix(6))
            guard let best = ranked.first else {
                matches = []
                tmdbMessage = TMDB.Failure.notFound.localizedDescription
                return
            }
            await useMovie(best)
            matches = Array(ranked.dropFirst())   // alternatives for "Change movie"
        } catch {
            matches = []
            tmdbMessage = error.localizedDescription
        }
    }

    /// Best first: same title as the receipt, released close to the show date (the one in cinemas),
    /// then TMDB's own order (popularity).
    private func rankForShow(_ list: [TMDB.Movie], title: String, showDate: Date? = nil) -> [TMDB.Movie] {
        let showYear = Calendar.current.component(.year, from: showDate ?? booking.date)
        func norm(_ s: String) -> String {
            s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        }
        let wanted = norm(title)
        func score(_ m: TMDB.Movie) -> Int {
            var sc = 0
            if norm(m.title) != wanted { sc += 4 }
            if m.posterPath == nil { sc += 2 }
            guard let y = Int(m.year) else { return sc + 3 }
            let gap = showYear - y
            sc += (0...1).contains(gap) ? 0 : (gap == 2 || gap == -1) ? 1 : 2
            return sc
        }
        return list.enumerated().sorted { a, b in
            let sa = score(a.element), sb = score(b.element)
            return sa != sb ? sa < sb : a.offset < b.offset
        }.map(\.element)
    }

    /// Uses a TMDB movie for this booking: official title, runtime, rating, genres and poster.
    @MainActor
    func useMovie(_ movie: TMDB.Movie) async {
        tmdbBusy = true
        tmdbMessage = "Getting details for \(movie.title)…"
        defer { tmdbBusy = false }
        do {
            let d = try await TMDB.details(movie.id, key: tmdbKey)
            var b = booking
            b.tmdbID = d.id
            b.title = d.title
            b.runtime = d.runtime
            b.certification = d.certification
            b.genres = d.genres.prefix(2).map(\.name).joined(separator: ", ")
            b.releaseYear = String((d.releaseDate ?? "").prefix(4))
            b.posterPath = d.posterPath
            booking = b
            matches.removeAll { $0.id == movie.id }
            tmdbMessage = ""
            if let path = d.posterPath {
                let image = try await TMDB.downloadPoster(path)
                PosterStore.save(image, id: d.id)
                poster = image
            } else {
                poster = nil
            }
            status = "Matched \(d.title) on TMDB."
        } catch {
            tmdbMessage = error.localizedDescription
        }
    }

    func forgetMovie() {
        booking.clearMovie()
        poster = nil
        matches = []
        tmdbMessage = ""
    }

    @MainActor
    func renderAll() -> [UIImage] {
        let seats = booking.seatList
        return seats.enumerated().compactMap { i, seat in
            TicketView.render(booking, seat: seat, number: booking.ticketNumber(i, of: seats.count), poster: poster)
        }
    }
}
