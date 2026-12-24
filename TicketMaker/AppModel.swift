import UIKit
import SwiftUI
import Observation
import UserNotifications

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

    /// The folder automatic backups go to, and how the last one went.
    var autoBackup = AutoBackup.State.load()
    @ObservationIgnored var backingUp = false

    // TMDB
    /// The user's own key, if they added one; it wins over the key that comes with the app.
    var ownTMDBKey: String = KeyStore.read()
    var tmdbKey: String { ownTMDBKey.isEmpty ? BundledKey.value : ownTMDBKey }
    var poster: UIImage?                 // poster of the current booking's movie
    var matches: [TMDB.Movie] = []       // other TMDB results for "Wrong movie?"
    var tmdbBusy = false
    var tmdbMessage = ""
    var hasTMDBKey: Bool { !tmdbKey.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Set when a "How was it?" reminder is tapped; My Tickets opens that Movie night page.
    var openNight: UUID?
    /// Shown once when something from the Share button couldn't be added.
    var shareProblem = ""
    @ObservationIgnored private var importingShared = false
    /// Set by Home's "Diary" link: My Tickets opens on the Diary.
    var openDiary = false
    /// Set when a movie-night anniversary reminder is tapped; Friends opens that friend.
    var openFriend: String?
    /// Photo, emoji and phone per friend (Friends → Edit).
    var friendProfiles: [String: FriendProfile] = FriendProfileStore.load()

    /// Films the user wants to see (Discover → Watchlist).
    var watchlist: [WatchItem] = WatchlistStore.load()

    /// Goes up when a poster arrives, so lists showing a placeholder pick it up.
    var posterRevision = 0

    @ObservationIgnored private var reminderTask: Task<Void, Never>?
    @ObservationIgnored private var healing = false
    /// The saved files couldn't be read yet (iPhone not unlocked since a restart). Nothing is
    /// written until they could, so an empty list never replaces the user's tickets.
    @ObservationIgnored private(set) var storageLocked = false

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

    private static let legacyKey = "booking.v2"   // single booking from earlier versions

    init() {
        var list: [Booking] = []
        var locked = false
        switch BookingStore.load() {
        case .bookings(let saved): list = saved
        case .locked: locked = true
        case .none:
            if let data = UserDefaults.standard.data(forKey: AppModel.legacyKey),
               let old = try? JSONDecoder().decode(Booking.self, from: data) { list = [old] }   // bring the old single booking across
        }
        list.removeAll { $0.isDraft }
        let loadedSettings = AppSettings.load()
        let fresh = loadedSettings.newBooking()
        if list.isEmpty { list = [fresh] }
        let current = list.sorted { $0.createdAt > $1.createdAt }.first?.id ?? fresh.id
        settings = loadedSettings
        bookings = list
        currentID = current
        storageLocked = locked
        poster = PosterStore.load(list.first { $0.id == current }?.tmdbID)
    }

    /// Reads everything again if it couldn't be read at launch. True once the files are available.
    @discardableResult
    func unlockStorage() -> Bool {
        guard storageLocked else { return true }
        let saved: [Booking]
        switch BookingStore.load() {
        case .locked: return false
        case .bookings(let list): saved = list
        case .none: saved = []
        }
        storageLocked = false
        settings = AppSettings.load()
        watchlist = WatchlistStore.load()
        friendProfiles = FriendProfileStore.load()
        ownTMDBKey = KeyStore.read()
        let mine = bookings.filter { !$0.isDraft }          // anything started in the meantime
        bookings = mine + saved.filter { b in !b.isDraft && !mine.contains { $0.id == b.id } }
        if bookings.isEmpty { bookings = [settings.newBooking()] }
        if !bookings.contains(where: { $0.id == currentID }) { currentID = bookings[0].id }
        return true
    }

    func save() {
        guard unlockStorage() else { return }
        BookingStore.save(bookings.filter { !$0.isDraft || $0.id == currentID })
        syncReminders()
    }

    func saveSettings() {
        guard unlockStorage() else { return }
        settings.save()
        syncReminders()
    }

    // MARK: Reminders

    /// Every reminder that should exist right now (see ReminderPlan).
    private var reminderPlan: [PlannedReminder] {
        ReminderPlan.make(
            bookings: savedBookings.sorted { $0.createdAt < $1.createdAt },
            releases: watchlist.compactMap { w in ReleaseReminders.fireDate(w).map { (id: w.id, title: w.title, at: $0) } },
            anniversaries: friends.compactMap { f in f.watched.last.map { Anniversary(friendID: f.id, name: f.name, first: $0) } },
            settings: settings)
    }

    /// Updates the reminders shortly after a change (once typing stops).
    private func syncReminders() {
        reminderTask?.cancel()
        reminderTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await Reminders.sync(self.reminderPlan)
        }
    }

    /// Asks for notifications the first time a booking is saved, when it's clear what they're for.
    @MainActor
    func offerReminders() async {
        guard !settings.remindersOn, await Reminders.status() == .notDetermined else { return }
        guard await Reminders.requestPermission() else { return }
        settings.remindersOn = true
        saveSettings()
    }

    // MARK: Watchlist

    func isWatching(_ movieID: Int) -> Bool { watchlist.contains { $0.id == movieID } }

    /// Adds the film to the Watchlist (with a release-day reminder if it isn't out yet), or removes it.
    func toggleWatch(_ movie: TMDB.Movie) {
        if isWatching(movie.id) {
            removeWatch(movie.id)
        } else {
            watchlist.insert(WatchItem(movie), at: 0)
            WatchlistStore.save(watchlist)
            syncReminders()
        }
    }

    func removeWatch(_ movieID: Int) {
        watchlist.removeAll { $0.id == movieID }
        WatchlistStore.save(watchlist)
        syncReminders()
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

    /// Starts a new, unsaved booking with the same film, cinema and look. Seats, names, rating, note and
    /// photos belong to the original, so they aren't copied. Returns the copy, ready for the editor.
    func duplicate(_ id: UUID) -> UUID? {
        guard var copy = bookings.first(where: { $0.id == id }) else { return nil }
        copy.id = UUID()
        copy.createdAt = Date()
        copy.seats = ""
        copy.guests = [:]
        copy.hostSeat = ""
        copy.invitees = []
        copy.rating = 0
        copy.diaryNote = ""
        copy.photos = []
        copy.bookingNo = Booking.randomNumber()
        copy.importedFrom = ""
        copy.sourceLink = ""
        copy.needsGuests = false
        copy.isSaved = false
        bookings.removeAll { $0.isDraft || !$0.isSaved }
        bookings.insert(copy, at: 0)
        select(copy.id)
        status = "Copy of \(copy.displayTitle). Change the date and add the seats, then save it."
        return copy.id
    }

    /// "Save to My Tickets": the booking appears in My Tickets and its reminders are set.
    func saveToMyTickets() {
        var b = booking
        b.isSaved = true
        booking = b
        status = "Saved to My Tickets."
        Task { await offerReminders() }
    }

    func delete(_ id: UUID) {
        guard let b = bookings.first(where: { $0.id == id }) else { return }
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

    /// Fills an unsaved ticket with the sample details; the look (style, colour, language) stays.
    func reset() {
        let old = booking
        guard !old.isSaved else { return }      // never over a ticket that's in My Tickets
        var b = Booking.sample
        b.id = old.id
        b.style = old.style; b.theme = old.theme; b.palette = old.palette
        b.lang = old.lang; b.heading = old.lang.strings.heading; b.admit = old.lang.strings.admit
        b.host = settings.hostName
        booking = b
        poster = nil
        resetEditorState()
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
    /// A ticket already in My Tickets isn't added twice.
    @MainActor
    func importGSCTicket(from url: URL) async throws -> (Booking, isNew: Bool) {
        guard unlockStorage() else { throw GSCTicket.ImportError.locked }
        return try await importTicket(try await GSCTicket.receiptText(from: url), source: "GSC e-ticket", link: url)
    }

    /// Shortcuts: the same for any other cinema's email, which holds the details itself.
    @MainActor
    func importEmail(_ found: CinemaEmail.Found) async throws -> (Booking, isNew: Bool) {
        guard unlockStorage() else { throw GSCTicket.ImportError.locked }
        return try await importTicket(found.text, source: found.source, link: nil)
    }

    /// Adds what the Share button left (see SharedInbox) and opens the newest of them.
    @MainActor
    func importShared() async {
        guard !importingShared, unlockStorage() else { return }
        importingShared = true
        defer { importingShared = false }
        var newest: UUID?
        for item in SharedInbox.waiting() {
            do {
                let added: (Booking, isNew: Bool)
                if let url = URL(string: item.link), !item.link.isEmpty {
                    added = try await importGSCTicket(from: url)
                } else {
                    added = try await importEmail(CinemaEmail.Found(text: item.text, source: item.source))
                }
                SharedInbox.remove(item)
                newest = added.0.id
            } catch GSCTicket.ImportError.download where item.tries < 5 {
                // Probably offline: try again next time, and say so once.
                var again = item
                again.tries += 1
                try? SharedInbox.save(again)
                if item.tries == 0 { shareProblem = "Couldn’t open the GSC ticket page. Ticket Maker will try again the next time you open it." }
            } catch {
                SharedInbox.remove(item)
                shareProblem = error.localizedDescription
            }
        }
        if let newest { openNight = newest }
    }

    @MainActor
    private func importTicket(_ text: String, source: String, link: URL?) async throws -> (Booking, isNew: Bool) {
        var p = ReceiptParser.parse(text)
        var seen = Set<String>()
        p.seats = p.seats.filter { seen.insert($0.uppercased()).inserted }
        guard p.title != nil || !p.seats.isEmpty else { throw GSCTicket.ImportError.noDetails }

        var b = settings.newBooking()
        Self.apply(p, to: &b)
        if let old = savedBookings.first(where: { Self.isSameTicket($0, b, link: link) }) { return (old, false) }
        b.isSaved = true
        b.needsGuests = !p.seats.isEmpty   // ask "Who's coming?" the first time it's opened
        b.importedFrom = source
        b.sourceLink = link?.absoluteString ?? ""
        b.movieLookupPending = !b.title.isEmpty
        bookings.append(b)
        save()

        await lookUpMovie(for: b.id)       // poster, age rating, runtime and genres (best effort)
        save()
        // The app may be suspended as soon as the shortcut ends, so set the reminders now.
        reminderTask?.cancel()
        await Reminders.sync(reminderPlan)
        return (bookings.first { $0.id == b.id } ?? b, true)
    }

    /// The same e-ticket: same link, same booking number, day and cinema (numbers repeat between cinemas), or same seats at the same show.
    private static func isSameTicket(_ old: Booking, _ new: Booking, link: URL?) -> Bool {
        if !old.sourceLink.isEmpty && old.sourceLink == link?.absoluteString { return true }
        guard old.cinema.lowercased() == new.cinema.lowercased() else { return false }
        if old.bookingNo == new.bookingNo && Calendar.current.isDate(old.date, inSameDayAs: new.date) { return true }
        // A receipt without a number: the same seats at the same time can't be sold twice.
        let seats = Set(new.seatList.map { $0.code.uppercased() }.filter { !$0.isEmpty })
        return !seats.isEmpty && old.hasTime && new.hasTime && abs(old.date.timeIntervalSince(new.date)) < 60
            && Set(old.seatList.map { $0.code.uppercased() }) == seats
    }

    /// Reads `receipt` and fills the booking. Returns the names of key details the receipt lacked.
    @discardableResult
    func fillFromReceipt(source: String = "the receipt") -> [String] {
        let text = receipt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            found = "Paste or scan a receipt first."
            return []
        }
        filledReceipt = receipt
        // Text copied from a TGV, Mega Cineplex or MBO email has its own layout.
        var p = ReceiptParser.parse(CinemaEmail.readSpecialLayout(text)?.text ?? text)
        var seenSeats = Set<String>()
        p.seats = p.seats.filter { seenSeats.insert($0.uppercased()).inserted }   // "F10, F10" → "F10"
        let got = p.foundNames
        guard !got.isEmpty else {
            found = "Couldn’t find any booking details in that. Check it’s the receipt, or type the details below."
            return []
        }

        var b = booking   // keeps style, language, heading and strip text
        // A film already matched (e.g. picked in Discover) stays when the receipt names the same film, or no film.
        func norm(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        if b.tmdbID != nil, p.title == nil || norm(p.title ?? "") == norm(b.title) {
            p.title = b.title
        } else if (p.title ?? "") != b.title {
            b.clearMovie(); poster = nil; matches = []
        }
        Self.apply(p, to: &b)
        b.forgetOldSeats()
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
        ownTMDBKey = KeyStore.read()
    }

    /// Searches TMDB for the booking's title and applies the best match automatically
    /// (poster, rating, runtime). Other results stay in `matches` so the user can switch.
    @MainActor
    func findMovie(_ query: String? = nil) async {
        let id = currentID       // the user may open another booking while this runs
        let title = (query ?? booking.title).trimmingCharacters(in: .whitespaces)
        guard hasTMDBKey, !title.isEmpty else { return }
        tmdbBusy = true
        tmdbMessage = "Looking up “\(title)” on TMDB…"
        defer { tmdbBusy = false }
        do {
            let results = try await TMDB.search(title, key: tmdbKey)
            let date = bookings.first { $0.id == id }?.date ?? Date()
            let ranked = Array(rankForShow(results, title: title, showDate: date).prefix(6))
            guard let best = ranked.first else {
                if currentID == id {
                    matches = []
                    tmdbMessage = TMDB.Failure.notFound.localizedDescription
                }
                return
            }
            await useMovie(best, for: id)
            if currentID == id { matches = Array(ranked.dropFirst()) }   // alternatives for "Change movie"
        } catch {
            guard currentID == id else { return }
            matches = []
            tmdbMessage = error.localizedDescription
        }
    }

    private static func apply(_ d: TMDB.Details, to b: inout Booking) {
        b.tmdbID = d.id
        b.title = d.title
        b.runtime = d.runtime.flatMap { $0 > 0 ? $0 : nil }     // TMDB uses 0 for "not known yet"
        b.certification = d.certification
        b.genres = d.genres.prefix(2).map(\.name).joined(separator: ", ")
        b.releaseYear = String((d.releaseDate ?? "").prefix(4))
        b.posterPath = d.posterPath
        b.movieLookupPending = false
    }

    /// Downloads a poster that isn't on the phone yet. False if it couldn't be fetched.
    @MainActor @discardableResult
    private func fetchPoster(_ path: String?, id: Int) async -> Bool {
        guard let path, !path.isEmpty, !PosterStore.has(id) else { return true }
        guard let image = try? await TMDB.downloadPoster(path) else { return false }
        PosterStore.save(image, id: id)
        posterRevision += 1
        return true
    }

    /// Finds the film for one saved booking in the background. Stays pending if TMDB can't be reached.
    @MainActor
    private func lookUpMovie(for id: UUID) async {
        guard hasTMDBKey, let b = bookings.first(where: { $0.id == id }), !b.title.isEmpty,
              let results = try? await TMDB.search(b.title, key: tmdbKey) else { return }
        guard let best = rankForShow(results, title: b.title, showDate: b.date).first else {
            update(id) { $0.movieLookupPending = false }      // TMDB doesn't have it
            return
        }
        guard let d = try? await TMDB.details(best.id, key: tmdbKey) else { return }
        await fetchPoster(d.posterPath, id: d.id)
        update(id) { Self.apply(d, to: &$0) }
    }

    /// Fetches what's missing: posters (after restoring a backup, or when offline before) and
    /// films for bookings imported while TMDB couldn't be reached.
    @MainActor
    func fetchMissingMovieInfo() async {
        guard !healing, unlockStorage() else { return }
        healing = true
        defer { healing = false }
        var tried = Set<Int>()
        for b in savedBookings {
            if let id = b.tmdbID, tried.insert(id).inserted { await fetchPoster(b.posterPath, id: id) }
        }
        for b in savedBookings where b.movieLookupPending { await lookUpMovie(for: b.id) }
        if poster == nil { poster = PosterStore.load(booking.tmdbID) }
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

    /// Uses a TMDB movie for a booking (the open one by default): official title, runtime, rating, genres and poster.
    @MainActor
    func useMovie(_ movie: TMDB.Movie, for bookingID: UUID? = nil) async {
        let id = bookingID ?? currentID
        tmdbBusy = true
        if currentID == id { tmdbMessage = "Getting details for \(movie.title)…" }
        defer { tmdbBusy = false }
        do {
            let d = try await TMDB.details(movie.id, key: tmdbKey)
            let gotPoster = await fetchPoster(d.posterPath, id: d.id)
            update(id) { Self.apply(d, to: &$0) }
            guard currentID == id else { return }
            poster = PosterStore.load(d.id)
            matches.removeAll { $0.id == movie.id }
            tmdbMessage = gotPoster ? "" : "Couldn’t download the poster. It’s tried again next time you open the app."
            status = "Matched \(d.title) on TMDB."
        } catch {
            if currentID == id { tmdbMessage = error.localizedDescription }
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
