import Foundation

// MARK: - Is this ticket already here?
//
// One check for every way a ticket gets in: the email automation, the Share button, and Save to
// My Tickets in the editor.
//   • The same booking ID is never added twice.
//   • The same film with another booking ID is asked about: same session, or a separate one?

/// "You already have this film": what the app asks, in the editor or after a background import.
struct SessionQuestion: Equatable, Identifiable {
    let newID: UUID
    let oldID: UUID
    let message: String
    var id: UUID { newID }

    init(new: Booking, old: Booking) {
        newID = new.id
        oldID = old.id
        message = """
        You already have \(old.displayTitle):
        \(Self.line(old))

        The new ticket is:
        \(Self.line(new))

        “Same session” joins them into one movie night, using the new ticket’s time and place.
        """
    }

    private static func line(_ b: Booking) -> String {
        let seats = b.seatList.map(\.code).filter { !$0.isEmpty }.joined(separator: ", ")
        return [b.formatted(b.hasTime ? "EEE d MMM yyyy, h:mm a" : "EEE d MMM yyyy"), b.cinema, seats]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

extension Booking {
    private static func plain(_ s: String) -> String {
        s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    /// The same film: matched on TMDB, or the same title apart from capitals and punctuation.
    func sameFilm(as other: Booking) -> Bool {
        if let a = tmdbID, let b = other.tmdbID { return a == b }
        let t = Self.plain(title)
        return !t.isEmpty && t == Self.plain(other.title)
    }

    /// The same purchase: same ticket link, same booking ID, or (without an ID) the same seats at the same show.
    func isSameTicket(as new: Booking, link: String = "") -> Bool {
        let newLink = link.isEmpty ? new.sourceLink : link
        if !newLink.isEmpty, sourceLink == newLink || joinedLinks.contains(newLink) { return true }

        let sameCinema = Self.plain(cinema) == Self.plain(new.cinema)
        let number = Self.plain(new.bookingNo)
        if !number.isEmpty, ([bookingNo] + joinedNumbers).contains(where: { Self.plain($0) == number }) {
            // Two cinemas can use the same number by chance: another film at another cinema is another ticket.
            if sameCinema || sameFilm(as: new) { return true }
        }

        func codes(_ b: Booking) -> Set<String> { Set(b.seatList.map { $0.code.uppercased() }.filter { !$0.isEmpty }) }
        let seats = codes(new)
        return sameCinema && !seats.isEmpty && hasTime && new.hasTime
            && abs(date.timeIntervalSince(new.date)) < 60 && codes(self) == seats
    }

    /// The app makes up a 10-digit number when a receipt has none.
    fileprivate var numberLooksMadeUp: Bool { bookingNo.count == 10 && bookingNo.allSatisfy(\.isNumber) }
}

extension AppModel {
    /// The saved ticket this one repeats, if any.
    func savedTicket(sameAs b: Booking, link: String = "") -> Booking? {
        savedBookings.first { $0.id != b.id && $0.isSameTicket(as: b, link: link) }
    }

    /// Another saved session of the same film, closest in time. Nil when this ticket is for a show
    /// that's already there (those are grouped into one movie night by themselves).
    func otherSession(of b: Booking) -> Booking? {
        let others = savedBookings.filter { $0.id != b.id && $0.sameFilm(as: b) }
        guard !others.contains(where: { $0.sameShow(as: b) }) else { return nil }
        return others.min { abs($0.date.timeIntervalSince(b.date)) < abs($1.date.timeIntervalSince(b.date)) }
    }

    /// Imported in the background: remember to ask when the app is open.
    func askAboutSession(_ id: UUID) {
        guard let b = bookings.first(where: { $0.id == id }) else { return }
        let other = otherSession(of: b)?.id
        if b.sameFilmAs != other { update(id) { $0.sameFilmAs = other } }
    }

    /// The next question waiting for an answer.
    var sessionQuestion: SessionQuestion? {
        for b in savedBookings {
            guard let id = b.sameFilmAs, let old = savedBookings.first(where: { $0.id == id }) else { continue }
            return SessionQuestion(new: b, old: old)
        }
        return nil
    }

    /// "Separate session": both stay.
    func keepSeparate(_ q: SessionQuestion) {
        update(q.newID) { $0.sameFilmAs = nil }
        save()
    }

    /// "Same session": the new ticket joins the movie night that's already there. That one keeps its names,
    /// notes, photos and look; the time and place come from the new ticket, and the seats are put together.
    func joinSessions(_ q: SessionQuestion) {
        guard let new = bookings.first(where: { $0.id == q.newID }), let old = bookings.first(where: { $0.id == q.oldID }) else { return }

        // Other tickets for the same show move along with it, so the night isn't split.
        for id in savedBookings.filter({ $0.id != new.id && ($0.id == old.id || $0.sameShow(as: old)) }).map(\.id) {
            update(id) { b in
                if new.hasTime || !b.hasTime { b.date = new.date; b.hasTime = new.hasTime }
                if !new.cinema.isEmpty { b.cinema = new.cinema; b.place = new.place }
                if !new.hall.isEmpty { b.hall = new.hall }
                if !new.screen.isEmpty { b.screen = new.screen }
                if b.tmdbID == nil, new.tmdbID != nil {
                    b.title = new.title; b.tmdbID = new.tmdbID; b.posterPath = new.posterPath; b.runtime = new.runtime
                    b.certification = new.certification; b.genres = new.genres; b.releaseYear = new.releaseYear
                    b.movieLookupPending = false
                }
            }
        }

        update(old.id) { b in
            let have = b.seatList.map(\.code).filter { !$0.isEmpty }
            let extra = new.seatList.map(\.code).filter { !$0.isEmpty && !have.contains($0) }
            b.seats = (have + extra).joined(separator: ", ")
            b.guests.merge(new.guests) { mine, _ in mine }
            if b.host.trimmingCharacters(in: .whitespaces).isEmpty { b.host = new.host }
            if b.hostSeat.isEmpty, b.host == new.host { b.hostSeat = new.hostSeat }
            b.needsGuests = b.needsGuests || new.needsGuests
            if b.ticketType.isEmpty { b.ticketType = new.ticketType }

            // Every ID and link is remembered, so neither receipt can be added again.
            b.joinedNumbers += new.joinedNumbers
            if b.numberLooksMadeUp && !new.numberLooksMadeUp {
                b.joinedNumbers.append(b.bookingNo)
                b.bookingNo = new.bookingNo
            } else if b.bookingNo != new.bookingNo {
                b.joinedNumbers.append(new.bookingNo)
            }
            b.joinedLinks += new.joinedLinks
            if b.sourceLink.isEmpty { b.sourceLink = new.sourceLink } else if !new.sourceLink.isEmpty { b.joinedLinks.append(new.sourceLink) }
            if b.importedFrom.isEmpty { b.importedFrom = new.importedFrom }

            if b.rating == 0 { b.rating = new.rating }
            if b.diaryNote.isEmpty { b.diaryNote = new.diaryNote }
            for p in new.photos where !b.photos.contains(p) { b.photos.append(p) }
            for name in new.invitees where !b.invitees.contains(name) { b.invitees.append(name) }
            b.sameFilmAs = b.sameFilmAs == new.id ? nil : b.sameFilmAs
        }
        // Anything waiting to be compared with the ticket that goes now compares with this one.
        for b in savedBookings where b.sameFilmAs == new.id && b.id != old.id { update(b.id) { $0.sameFilmAs = old.id } }

        let wasOpen = currentID == new.id
        delete(new.id)
        if wasOpen { select(old.id) }
        save()
    }
}
