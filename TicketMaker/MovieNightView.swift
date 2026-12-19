import UIKit
import SwiftUI

// MARK: - Movie night
//
// One page per show. Several bookings for the same show (e.g. two receipts for one night)
// share it: one guest list, one "Share all invitations". After the show the same page turns
// into "How was it?", and the rating and note are written to every booking of the show.

/// Opens the Movie night page for the show that contains this booking.
struct NightRoute: Hashable { let id: UUID }

/// One ticket of a show: the booking it belongs to and its place in that booking.
struct ShowTicket: Identifiable {
    let booking: Booking
    let seat: Seat
    let index: Int
    var id: String { booking.id.uuidString + "-\(index)" }
    var number: String { booking.ticketNumber(index, of: max(1, booking.seatList.count)) }
}

extension Booking {
    /// The show seen as one booking: the first booking's details with every seat, guest name,
    /// rating and note of the group. Used for lists, stats and "Watched with".
    static func merged(_ group: [Booking]) -> Booking {
        guard var m = group.first else { return Booking() }
        let codes = ShowTicket.all(group).map(\.seat.code).filter { !$0.isEmpty }
        m.seats = codes.joined(separator: ", ")
        for b in group.dropFirst() {
            m.guests.merge(b.guests) { first, _ in first }
            if m.host.trimmingCharacters(in: .whitespaces).isEmpty { m.host = b.host; m.hostSeat = b.hostSeat }
            if m.rating == 0 { m.rating = b.rating }
            for p in b.photos where !m.photos.contains(p) { m.photos.append(p) }
            if m.diaryNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { m.diaryNote = b.diaryNote }
            if m.tmdbID == nil { m.tmdbID = b.tmdbID; m.runtime = b.runtime; m.genres = b.genres; m.certification = b.certification }
        }
        return m
    }

    /// The film is over (runtime + trailers), or it's already in the Diary.
    var showHasEnded: Bool {
        if isPast { return true }
        let cal = Calendar.current
        let end = hasTime ? date.addingTimeInterval(duration)
                          : (cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: date)) ?? date)
        return Date() >= end
    }

    /// "Starts in 2h 15m" on the day, "Showing now" during the film, else "Tomorrow" / "In 3 days".
    func liveCountdown(_ now: Date) -> String {
        guard hasTime else { return countdown }
        let secs = Int(date.timeIntervalSince(now))
        if secs <= 0 { return "Showing now" }
        if secs < 12 * 3600 {
            let h = secs / 3600, m = (secs % 3600) / 60
            return h > 0 ? "Starts in \(h)h \(m)m" : "Starts in \(max(1, m))m"
        }
        return countdown
    }
}

extension ShowTicket {
    /// Every ticket of the show, each seat once (a seat in two bookings counts once).
    static func all(_ group: [Booking]) -> [ShowTicket] {
        var seen = Set<String>()
        var result: [ShowTicket] = []
        for b in group {
            let seats = b.seatList
            if seats.isEmpty {
                result.append(ShowTicket(booking: b, seat: Seat(row: "", seat: ""), index: 0))
                continue
            }
            for (i, s) in seats.enumerated() where s.code.isEmpty || seen.insert(s.code.uppercased()).inserted {
                result.append(ShowTicket(booking: b, seat: s, index: i))
            }
        }
        return result
    }
}

extension AppModel {
    /// Every saved booking for the same show as this one (itself included), oldest receipt first.
    func show(containing id: UUID) -> [Booking] {
        guard let b = savedBookings.first(where: { $0.id == id }) else { return [] }
        return savedBookings.filter { $0.id == id || $0.sameShow(as: b) }.sorted { $0.createdAt < $1.createdAt }
    }

    /// Watched shows, newest first: one merged entry per show (its id is the first booking's).
    var watchedNights: [Booking] {
        var groups: [[Booking]] = []
        for b in watched {
            if let i = groups.firstIndex(where: { $0[0].sameShow(as: b) }) { groups[i].append(b) }
            else { groups.append([b]) }
        }
        return groups.map { Booking.merged($0.sorted { $0.createdAt < $1.createdAt }) }
    }

    /// Change every booking of the show at once (rating, note).
    func updateShow(_ id: UUID, _ change: (inout Booking) -> Void) {
        for b in show(containing: id) { update(b.id, change) }
    }
}

// MARK: - Page

struct MovieNightView: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    var openTickets: (UUID) -> Void

    @State private var note = ""
    @State private var loaded = false
    @State private var poster: UIImage?
    @State private var share: ShareSet?
    @State private var choosingBooking = false
    @FocusState private var noteFocused: Bool

    private var group: [Booking] { model.show(containing: id) }

    var body: some View {
        let group = group
        Group {
            if group.isEmpty {
                ContentUnavailableView("This movie night was deleted", systemImage: "trash")
            } else {
                content(group, Booking.merged(group))
            }
        }
        .background(Mono.background.ignoresSafeArea())
        .navigationTitle(group.first.map { $0.showHasEnded ? "How was it?" : "Movie night" } ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteFocused = false }
            }
        }
        .onAppear {
            guard !loaded, !group.isEmpty else { return }
            let m = Booking.merged(group)
            note = m.diaryNote
            poster = PosterStore.load(m.tmdbID)
            loaded = true
        }
        .onChange(of: note) { _, value in
            guard loaded else { return }
            model.updateShow(id) { $0.diaryNote = value }
        }
        .sheet(item: $share) { set in
            ActivityView(items: set.items).presentationDetents([.medium, .large])
        }
        .confirmationDialog("Which booking?", isPresented: $choosingBooking, titleVisibility: .visible) {
            ForEach(group) { b in
                Button(seatsText(ShowTicket.all([b]))) { openTickets(b.id) }
            }
        } message: {
            Text("This show has \(group.count) bookings.")
        }
    }

    private func content(_ group: [Booking], _ m: Booking) -> some View {
        let tickets = ShowTicket.all(group)
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(m, group: group, tickets: tickets)
                if m.showHasEnded {
                    afterShow(m, tickets: tickets)
                } else {
                    beforeShow(m, group: group, tickets: tickets)
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Header

    private func header(_ m: Booking, group: [Booking], tickets: [ShowTicket]) -> some View {
        HStack(alignment: .top, spacing: 16) {
            PosterThumb(booking: m)
                .frame(width: 104, height: 156)
            VStack(alignment: .leading, spacing: 6) {
                Text(m.displayTitle)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Mono.text)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(infoLines(m, tickets: tickets), id: \.self) { line in
                    Text(line)
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                }
                if group.count > 1 {
                    Text("\(group.count) bookings for this show")
                        .font(.caption)
                        .foregroundStyle(Mono.tertiary)
                }
            }
        }
    }

    // MARK: Before the show

    @ViewBuilder
    private func beforeShow(_ m: Booking, group: [Booking], tickets: [ShowTicket]) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            VStack(alignment: .leading, spacing: 4) {
                Text(m.liveCountdown(ctx.date))
                    .font(.title.weight(.heavy))
                    .foregroundStyle(Mono.inverseText)
                Text(m.formatted(m.hasTime ? "EEEE d MMMM · h:mm a" : "EEEE d MMMM"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Mono.inverseText.opacity(0.75))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Mono.inverse, in: RoundedRectangle(cornerRadius: 18))
            .accessibilityElement(children: .combine)
        }

        if !CinemaPlaces.query(for: m).isEmpty {
            section("Getting there") { CinemaMapCard(booking: m) }
        }

        section(tickets.count == 1 ? "Your ticket" : "Who's coming · \(tickets.count) tickets") {
            VStack(spacing: 0) {
                ForEach(Array(tickets.enumerated()), id: \.element.id) { i, t in
                    if i > 0 { Divider().overlay(Mono.hairline).padding(.leading, 60) }
                    guestRow(t)
                }
            }
            .background(Mono.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Mono.hairline, lineWidth: 1))

            if let needs = group.first(where: \.needsGuests) {
                Button { openTickets(needs.id) } label: {
                    Label("Add names", systemImage: "person.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Mono.text)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }

        VStack(spacing: 10) {
            Button { shareAll(tickets) } label: {
                Label(tickets.count == 1 ? "Share ticket" : "Share all \(tickets.count) invitations",
                      systemImage: "square.and.arrow.up")
            }
            .buttonStyle(MonoButtonStyle())

            outlineButton("Edit tickets", systemImage: "ticket") { edit(group) }
        }
    }

    private func guestRow(_ t: ShowTicket) -> some View {
        let name = t.booking.guest(for: t.seat)
        let isHost = !t.booking.hostSeat.isEmpty && t.seat.code == t.booking.hostSeat
        return HStack(spacing: 12) {
            Text(t.seat.code.isEmpty ? "–" : t.seat.code)
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(Mono.inverseText)
                .frame(width: 44, height: 30)
                .background(Mono.inverse, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 1) {
                Text(name.isEmpty ? (isHost ? t.booking.host : "No name yet") : name)
                    .font(.body.weight(name.isEmpty && !isHost ? .regular : .semibold))
                    .foregroundStyle(name.isEmpty && !isHost ? Mono.tertiary : Mono.text)
                if isHost {
                    Text("Host").font(.caption).foregroundStyle(Mono.secondary)
                }
            }
            Spacer()
            Button { shareOne(t) } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Mono.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share \(name.isEmpty ? "this" : name + "'s") ticket")
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
    }

    // MARK: After the show

    @ViewBuilder
    private func afterShow(_ m: Booking, tickets: [ShowTicket]) -> some View {
        section("Photos from the night") {
            NightPhotosRow(showID: id, photos: m.photos)
        }

        section("Your rating") {
            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { i in
                    Button { setRating(i, current: m.rating) } label: {
                        Image(systemName: i <= m.rating ? "star.fill" : "star")
                            .font(.system(size: 30))
                            .foregroundStyle(i <= m.rating ? Mono.text : Mono.tertiary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(i == 1 ? "1 star" : "\(i) stars")
                    .accessibilityAddTraits(i == m.rating ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: m.rating)
        }

        section("Note") {
            TextField("How was it? Anything to remember?", text: $note, axis: .vertical)
                .lineLimit(3...8)
                .focused($noteFocused)
                .foregroundStyle(Mono.text)
                .padding(12)
                .background(Mono.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Mono.hairline, lineWidth: 1))
        }

        section(m.isSolo ? "Watched" : "Watched with") { watchedWith(m) }

        section("Tickets") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(tickets) { t in
                        TicketView(booking: t.booking, seat: t.seat, number: t.number, poster: poster)
                            .overlay { AdmittedStamp(date: t.booking.date) }
                            .frame(width: t.booking.style.isPortrait ? 96 : 170)
                    }
                }
            }
            Button { edit(group) } label: {
                Label("Open tickets", systemImage: "ticket")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Mono.text)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }

        outlineButton("Share entry", systemImage: "square.and.arrow.up") { shareEntry(m, tickets: tickets) }
    }

    @ViewBuilder
    private func watchedWith(_ m: Booking) -> some View {
        let me = model.settings.hostName.trimmingCharacters(in: .whitespaces)
        let host = m.host.trimmingCharacters(in: .whitespaces)
        if m.isSolo {
            // One ticket: it's yours. Show who invited you only if it wasn't you.
            ChipFlow(spacing: 8) {
                chip("Solo", filled: true)
                if !host.isEmpty && host.lowercased() != me.lowercased() { chip("Invited by \(host)", filled: false) }
            }
        } else {
            let people = m.companions(me: me)
            if host.isEmpty && people.isEmpty {
                Text("No names on these tickets.")
                    .font(.subheadline)
                    .foregroundStyle(Mono.secondary)
            } else {
                ChipFlow(spacing: 8) {
                    if !host.isEmpty {
                        chip(!me.isEmpty && host.lowercased() == me.lowercased() ? "You · host" : "\(host) · host", filled: true)
                    }
                    ForEach(people, id: \.self) { chip($0, filled: false) }
                }
            }
        }
    }

    // MARK: Pieces

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold)).tracking(1.2)
                .foregroundStyle(Mono.secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func chip(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.footnote.weight(filled ? .bold : .semibold))
            .foregroundStyle(filled ? Mono.inverseText : Mono.text)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(filled ? Mono.inverse : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(filled ? Color.clear : Mono.strongLine, lineWidth: 1))
    }

    private func outlineButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.body.weight(.bold))
                .foregroundStyle(Mono.text)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Mono.strongLine, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func infoLines(_ m: Booking, tickets: [ShowTicket]) -> [String] {
        let facts = [m.certification, m.runtimeText, m.genres.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return [facts,
                m.formatted(m.hasTime ? "EEE d MMM yyyy · h:mm a" : "EEE d MMM yyyy"),
                [m.cinema, m.hall.isEmpty ? "" : "Hall \(m.hallNumber)"].filter { !$0.isEmpty }.joined(separator: " · "),
                seatsText(tickets)]
            .filter { !$0.isEmpty }
    }

    private func seatsText(_ tickets: [ShowTicket]) -> String {
        let codes = tickets.map(\.seat.code).filter { !$0.isEmpty }
        if codes.isEmpty { return tickets.first.map { "Booking \($0.booking.bookingNo)" } ?? "" }
        return codes.count == 1 ? "Seat \(codes[0])" : "Seats \(codes.joined(separator: ", "))"
    }

    // MARK: Actions

    private func edit(_ group: [Booking]) {
        if group.count == 1 { openTickets(group[0].id) } else { choosingBooking = true }
    }

    private func setRating(_ i: Int, current: Int) {
        // Tapping the current rating again clears it. Every booking of the show gets it.
        model.updateShow(id) { $0.rating = (i == current ? 0 : i) }
    }

    @MainActor
    private func render(_ t: ShowTicket) -> UIImage? {
        TicketView.render(t.booking, seat: t.seat, number: t.number, poster: poster)
    }

    @MainActor
    private func shareOne(_ t: ShowTicket) {
        guard let img = render(t) else { return }
        share = ShareSet(items: [img])
    }

    @MainActor
    private func shareAll(_ tickets: [ShowTicket]) {
        let images = tickets.compactMap { render($0) }
        guard !images.isEmpty else { return }
        share = ShareSet(items: images)
    }

    @MainActor
    private func shareEntry(_ m: Booking, tickets: [ShowTicket]) {
        var lines = ["🎬 \(m.displayTitle)"]
        if m.rating > 0 { lines.append(String(repeating: "★", count: m.rating) + String(repeating: "☆", count: 5 - m.rating)) }
        lines.append([m.formatted("EEE d MMM yyyy"), m.cinema].filter { !$0.isEmpty }.joined(separator: " · "))
        let people = m.companions(me: model.settings.hostName)
        if m.isSolo { lines.append("Solo movie night") } else if !people.isEmpty { lines.append("with " + people.joined(separator: ", ")) }
        let text = m.diaryNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { lines.append("\n“\(text)”") }
        var items: [Any] = [lines.joined(separator: "\n")]
        if let first = tickets.first, let img = render(first) { items.append(img) }
        share = ShareSet(items: items)
    }
}
