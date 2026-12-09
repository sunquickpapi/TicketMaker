import UIKit
import SwiftUI

// MARK: - Movie Diary
//
// Watched bookings become diary entries: rate them, add a note, see the year's stats
// and share a recap card. Only `rating` and `diaryNote` are new saved data; the rest
// (runtime, genres, cinema, guests) comes from what each booking already keeps.

/// Opens a diary entry from My Tickets (a plain UUID opens the editor instead).
struct DiaryRoute: Hashable { let id: UUID }

enum TicketsSegment: String, CaseIterable {
    case upcoming = "Upcoming"
    case diary = "Diary"
}

extension Booking {
    /// One ticket means you went on your own.
    var isSolo: Bool { seatList.count <= 1 }

    /// People who came with you: guest names on the seats, without the host or you (`me` is
    /// Settings → Your name), each once. Empty for a single ticket, which is always yours.
    func companions(me: String = "") -> [String] {
        guard !isSolo else { return [] }
        let skip = Set([host, me].map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })
        var seen = Set<String>()
        return seatList.map { guest(for: $0) }.filter { name in
            let key = name.lowercased()
            return !name.isEmpty && !skip.contains(key) && seen.insert(key).inserted
        }
    }

    var displayTitle: String { title.isEmpty ? "Untitled movie" : title }
}

// MARK: - Stats

struct DiaryStats {
    let year: Int
    let films: [Booking]          // watched this year, newest first
    let minutes: Int
    let topGenre: String
    let topCinema: String
    let topCinemaVisits: Int
    let buddy: String
    let buddyNights: Int
    let perMonth: [Int]           // 12 counts, January first
    let topRated: Booking?

    init(watched: [Booking], me: String = "", year: Int = Calendar.current.component(.year, from: Date())) {
        let cal = Calendar.current
        self.year = year
        let films = watched.filter { cal.component(.year, from: $0.date) == year }
        self.films = films
        minutes = films.compactMap(\.runtime).reduce(0, +)

        /// Most frequent value; a tie goes to the one seen most recently.
        func top(_ values: [String]) -> (name: String, count: Int) {
            var counts: [String: Int] = [:]
            var firstSeen: [String: Int] = [:]
            for (i, v) in values.enumerated() where !v.isEmpty {
                counts[v, default: 0] += 1
                if firstSeen[v] == nil { firstSeen[v] = i }
            }
            guard let best = counts.max(by: { a, b in
                a.value != b.value ? a.value < b.value : (firstSeen[a.key] ?? 0) > (firstSeen[b.key] ?? 0)
            }) else { return ("", 0) }
            return (best.key, best.value)
        }

        topGenre = top(films.flatMap { $0.genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }).name
        let cinema = top(films.map { $0.cinema.trimmingCharacters(in: .whitespaces) })
        topCinema = cinema.name
        topCinemaVisits = cinema.count
        let buddy = top(films.flatMap { $0.companions(me: me) })
        self.buddy = buddy.name
        buddyNights = buddy.count
        perMonth = (1...12).map { m in films.filter { cal.component(.month, from: $0.date) == m }.count }
        topRated = films.filter { $0.rating > 0 }.max { a, b in a.rating != b.rating ? a.rating < b.rating : a.date < b.date }
    }

    var filmsText: String { films.count == 1 ? "1 film" : "\(films.count) films" }
    var hoursText: String { minutes == 0 ? "" : "\(minutes / 60)h \(minutes % 60)m" }
}

/// Watched films grouped by month, newest first.
struct DiaryMonth: Identifiable {
    let id: String
    let title: String
    let films: [Booking]

    static func group(_ watched: [Booking]) -> [DiaryMonth] {
        let cal = Calendar.current
        let thisYear = cal.component(.year, from: Date())
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        var result: [DiaryMonth] = []
        for b in watched {
            let y = cal.component(.year, from: b.date), m = cal.component(.month, from: b.date)
            let key = "\(y)-\(m)"
            if let last = result.last, last.id == key {
                result[result.count - 1] = DiaryMonth(id: key, title: last.title, films: last.films + [b])
            } else {
                f.dateFormat = y == thisYear ? "MMMM" : "MMMM yyyy"
                result.append(DiaryMonth(id: key, title: f.string(from: b.date), films: [b]))
            }
        }
        return result
    }
}

// MARK: - Pieces used in My Tickets

struct SegmentSwitch: View {
    @Binding var selection: TicketsSegment
    let upcomingCount: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(TicketsSegment.allCases, id: \.self) { s in
                let on = s == selection
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { selection = s }
                } label: {
                    Text(s == .upcoming && upcomingCount > 0 ? "Upcoming · \(upcomingCount)" : s.rawValue)
                        .font(.subheadline.weight(on ? .bold : .semibold))
                        .foregroundStyle(on ? Mono.inverseText : Mono.secondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(on ? Mono.inverse : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Mono.card, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct StarRow: View {
    let rating: Int
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { i in
                Image(systemName: "star.fill")
                    .font(.system(size: size))
                    .foregroundStyle(i <= rating ? Mono.text : Mono.tertiary.opacity(0.6))
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(rating) out of 5 stars")
    }
}

struct DiaryStatsCard: View {
    let stats: DiaryStats
    let onRecap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(String(stats.year)) SO FAR")
                        .font(.caption2.weight(.bold)).tracking(1.2)
                        .foregroundStyle(Mono.secondary)
                    Text(stats.filmsText)
                        .font(.system(size: 30, weight: .heavy))
                    if !stats.hoursText.isEmpty {
                        Text("\(stats.hoursText) in the cinema")
                            .font(.footnote)
                            .foregroundStyle(Mono.secondary)
                    }
                }
                Spacer(minLength: 8)
                Button(action: onRecap) {
                    HStack(spacing: 4) {
                        Text("Recap")
                        Image(systemName: "chevron.right").font(.caption2.weight(.heavy))
                    }
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Mono.inverseText)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Mono.inverse, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(stats.films.isEmpty)
                .opacity(stats.films.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Open your \(String(stats.year)) recap")
            }
            HStack(spacing: 8) {
                tile("Top genre", stats.topGenre)
                tile("Top cinema", stats.topCinema)
                tile("Often with", stats.buddy)
            }
        }
        .foregroundStyle(Mono.text)
        .padding(16)
        .background(Mono.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Mono.hairline, lineWidth: 1))
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(Mono.secondary)
            Text(value.isEmpty ? "—" : value)
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Mono.cardRaised, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

struct DiaryRow: View {
    let booking: Booking
    var me = ""

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PosterThumb(booking: booking)
                .frame(width: 50, height: 75)
            VStack(alignment: .leading, spacing: 3) {
                Text(booking.displayTitle)
                    .font(.headline)
                    .foregroundStyle(Mono.text)
                    .lineLimit(1)
                Text(whenLine)
                    .font(.caption)
                    .foregroundStyle(Mono.secondary)
                    .lineLimit(2)
                if booking.rating > 0 {
                    StarRow(rating: booking.rating)
                } else {
                    Text("Tap to rate")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Mono.tertiary)
                }
                let note = booking.diaryNote.trimmingCharacters(in: .whitespacesAndNewlines)
                if !note.isEmpty {
                    Text("“\(note)”")
                        .font(.caption).italic()
                        .foregroundStyle(Mono.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }

    private var whenLine: String {
        let people = booking.companions(me: me)
        return [booking.formatted("EEE d MMM"),
                booking.cinema,
                booking.isSolo ? "solo" : (people.isEmpty ? "" : "with " + people.joined(separator: ", "))]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

// MARK: - Diary entry

struct DiaryEntryView: View {
    @Environment(AppModel.self) private var model
    let id: UUID
    var openTickets: () -> Void

    @State private var note = ""
    @State private var loaded = false
    @State private var poster: UIImage?
    @State private var share: ShareSet?
    @FocusState private var noteFocused: Bool

    private var booking: Booking? { model.bookings.first { $0.id == id } }

    var body: some View {
        Group {
            if let b = booking {
                content(b)
            } else {
                ContentUnavailableView("This entry was deleted", systemImage: "trash")
            }
        }
        .background(Mono.background.ignoresSafeArea())
        .navigationTitle("Entry")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { noteFocused = false }
            }
        }
        .onAppear {
            guard !loaded, let b = booking else { return }
            note = b.diaryNote
            poster = PosterStore.load(b.tmdbID)
            loaded = true
        }
        .onChange(of: note) { _, value in
            guard loaded else { return }
            model.update(id) { $0.diaryNote = value }
        }
        .sheet(item: $share) { set in
            ActivityView(items: set.items).presentationDetents([.medium, .large])
        }
    }

    private func content(_ b: Booking) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 16) {
                    PosterThumb(booking: b)
                        .frame(width: 104, height: 156)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(b.displayTitle)
                            .font(.title2.weight(.heavy))
                            .foregroundStyle(Mono.text)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(infoLines(b), id: \.self) { line in
                            Text(line)
                                .font(.subheadline)
                                .foregroundStyle(Mono.secondary)
                        }
                    }
                }

                section("Your rating") {
                    HStack(spacing: 6) {
                        ForEach(1...5, id: \.self) { i in
                            Button { setRating(i, current: b.rating) } label: {
                                Image(systemName: i <= b.rating ? "star.fill" : "star")
                                    .font(.system(size: 30))
                                    .foregroundStyle(i <= b.rating ? Mono.text : Mono.tertiary)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(i == 1 ? "1 star" : "\(i) stars")
                            .accessibilityAddTraits(i == b.rating ? .isSelected : [])
                        }
                    }
                    .sensoryFeedback(.selection, trigger: b.rating)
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

                section(b.isSolo ? "Watched" : "Watched with") {
                    let me = model.settings.hostName.trimmingCharacters(in: .whitespaces)
                    let host = b.host.trimmingCharacters(in: .whitespaces)
                    let invitedBySomeoneElse = !host.isEmpty && host.lowercased() != me.lowercased()
                    if b.isSolo {
                        // One ticket: it's yours. Show who invited you only if it wasn't you.
                        ChipFlow(spacing: 8) {
                            chip("Solo", filled: true)
                            if invitedBySomeoneElse { chip("Invited by \(host)", filled: false) }
                        }
                    } else {
                        let people = b.companions(me: me)
                        if host.isEmpty && people.isEmpty {
                            Text("No names on these tickets.")
                                .font(.subheadline)
                                .foregroundStyle(Mono.secondary)
                        } else {
                            ChipFlow(spacing: 8) {
                                if !host.isEmpty { chip("\(host) · host", filled: true) }
                                ForEach(people, id: \.self) { chip($0, filled: false) }
                            }
                        }
                    }
                }

                section("Tickets · \(b.style.name)") {
                    let seats = b.seatList
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(seats.enumerated()), id: \.offset) { i, seat in
                                TicketView(booking: b, seat: seat, number: b.ticketNumber(i, of: seats.count), poster: poster)
                                    .frame(width: b.style.isPortrait ? 96 : 170)
                            }
                        }
                    }
                    Button(action: openTickets) {
                        Label("Open tickets", systemImage: "ticket")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Mono.text)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }

                Button { shareEntry(b) } label: {
                    Label("Share entry", systemImage: "square.and.arrow.up")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Mono.text)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Mono.strongLine, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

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

    private func infoLines(_ b: Booking) -> [String] {
        let facts = [b.certification, b.runtimeText, b.genres.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        let codes = b.seatList.map(\.code).filter { !$0.isEmpty }
        return [facts,
                b.formatted(b.hasTime ? "EEE d MMM yyyy · h:mm a" : "EEE d MMM yyyy"),
                [b.cinema, b.hall.isEmpty ? "" : "Hall \(b.hallNumber)"].filter { !$0.isEmpty }.joined(separator: " · "),
                codes.isEmpty ? "" : (codes.count == 1 ? "Seat \(codes[0])" : "Seats \(codes.joined(separator: ", "))")]
            .filter { !$0.isEmpty }
    }

    private func setRating(_ i: Int, current: Int) {
        // Tapping the current rating again clears it.
        model.update(id) { $0.rating = (i == current ? 0 : i) }
    }

    @MainActor
    private func shareEntry(_ b: Booking) {
        var lines = ["🎬 \(b.displayTitle)"]
        if b.rating > 0 { lines.append(String(repeating: "★", count: b.rating) + String(repeating: "☆", count: 5 - b.rating)) }
        lines.append([b.formatted("EEE d MMM yyyy"), b.cinema].filter { !$0.isEmpty }.joined(separator: " · "))
        let people = b.companions(me: model.settings.hostName)
        if b.isSolo { lines.append("Solo movie night") } else if !people.isEmpty { lines.append("with " + people.joined(separator: ", ")) }
        let text = b.diaryNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { lines.append("\n“\(text)”") }
        var items: [Any] = [lines.joined(separator: "\n")]
        if let seat = b.seatList.first,
           let img = TicketView.render(b, seat: seat, number: b.ticketNumber(0, of: b.seatList.count), poster: poster) {
            items.append(img)
        }
        share = ShareSet(items: items)
    }
}

/// Lays chips out in rows, wrapping to the next row when one doesn't fit.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Year recap

struct RecapView: View {
    let stats: DiaryStats
    let owner: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var share: ShareSet?
    @State private var status = ""
    @State private var photosDenied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    FitToWidth(design: RecapCard.size) {
                        RecapCard(stats: stats, owner: owner)
                    }
                    .frame(maxWidth: RecapCard.size.width)
                    .accessibilityElement(children: .combine)

                    HStack(spacing: 10) {
                        Button { if let img = renderCard() { share = ShareSet(items: [img]) } } label: {
                            Text("Share")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Mono.inverseText)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Mono.inverse, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        Button { Task { await saveCard() } } label: {
                            Text("Save to Photos")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Mono.text)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Mono.strongLine, lineWidth: 1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: RecapCard.size.width)

                    if !status.isEmpty {
                        Text(status)
                            .font(.footnote)
                            .foregroundStyle(Mono.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .background(Mono.background.ignoresSafeArea())
            .navigationTitle("Your \(String(stats.year)) recap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
            .tint(Mono.text)
            .sheet(item: $share) { set in
                ActivityView(items: set.items).presentationDetents([.medium, .large])
            }
            .alert("Photos access is off", isPresented: $photosDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Ticket Maker can’t save the recap until you allow it. In Settings, tap Photos and choose “Add Photos Only”.")
            }
        }
    }

    @MainActor
    private func renderCard() -> UIImage? {
        let renderer = ImageRenderer(content: RecapCard(stats: stats, owner: owner))
        renderer.scale = 3
        return renderer.uiImage
    }

    @MainActor
    private func saveCard() async {
        guard let img = renderCard() else { status = "Couldn’t make the image. Please try again."; return }
        status = "Saving…"
        switch await PhotoSaver.save([img]) {
        case .saved: status = "Recap saved to Photos."
        case .denied: status = "Not saved — Photos access is off."; photosDenied = true
        case .failed: status = "Couldn’t save to Photos. Please try again."
        }
    }
}

/// The shareable recap, drawn like a ticket. Fixed size so the saved image always looks the same.
struct RecapCard: View {
    static let size = CGSize(width: 350, height: 560)

    let stats: DiaryStats
    let owner: String
    var accent = Color(hex: 0x9C1D33)
    private let cream = Color(hex: 0xF4E6C8)
    private let letters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 4) {
                Text("★ ADMIT ONE YEAR ★")
                    .font(.system(size: 11, weight: .bold)).tracking(3)
                Text("\(String(stats.year)) at the movies")
                    .font(TicketFont.rye(34))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text(owner.isEmpty ? "MY MOVIE DIARY" : "\(owner.uppercased())’S MOVIE DIARY")
                    .font(.system(size: 12)).tracking(1)
                    .opacity(0.85)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 22).padding(.top, 22).padding(.bottom, 16)

            DashLine()
                .stroke(cream.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                .frame(height: 2)
                .padding(.horizontal, 14)

            HStack(alignment: .top) {
                bigStat("\(stats.films.count)", stats.films.count == 1 ? "FILM" : "FILMS")
                bigStat(stats.minutes > 0 ? "\(stats.minutes / 60)h" : "—", "IN THE CINEMA")
            }
            .padding(.horizontal, 22).padding(.vertical, 18)

            VStack(alignment: .leading, spacing: 6) {
                Text("FILMS EACH MONTH")
                    .font(.system(size: 11, weight: .bold)).tracking(1.5)
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(0..<12, id: \.self) { i in
                        let c = stats.perMonth[i]
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(c == 0 ? cream.opacity(0.3) : cream)
                                .frame(height: barHeight(c))
                            Text(letters[i]).font(.system(size: 9, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 58, alignment: .bottom)
            }
            .padding(.horizontal, 22).padding(.bottom, 16)

            VStack(spacing: 9) {
                if let best = stats.topRated { fact("Top rated", "\(best.displayTitle) ★\(best.rating)") }
                if !stats.topGenre.isEmpty { fact("Top genre", stats.topGenre) }
                if !stats.topCinema.isEmpty { fact("Favourite cinema", visits(stats.topCinema, stats.topCinemaVisits, "visit")) }
                if !stats.buddy.isEmpty { fact("Movie buddy", visits(stats.buddy, stats.buddyNights, "night")) }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 14)

            Spacer(minLength: 0)

            HStack {
                Text("MADE WITH TICKET MAKER")
                Spacer()
                Text("No. \(String(stats.year))-\(String(format: "%03d", stats.films.count))")
            }
            .font(.system(size: 10)).tracking(1)
            .opacity(0.8)
            .padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 18)
        }
        .foregroundStyle(cream)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(accent)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func barHeight(_ count: Int) -> CGFloat {
        guard count > 0 else { return 3 }
        let most = max(stats.perMonth.max() ?? 1, 1)
        return max(6, CGFloat(count) / CGFloat(most) * 40)
    }

    private func bigStat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 46, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label).font(.system(size: 12, weight: .semibold)).tracking(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Text(label).opacity(0.85)
            Spacer(minLength: 8)
            Text(value)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .font(.system(size: 13))
    }

    private func visits(_ name: String, _ n: Int, _ word: String) -> String {
        "\(name) · \(n) \(word)\(n == 1 ? "" : "s")"
    }
}

/// A straight horizontal line, for the dashed tear line on the recap.
struct DashLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.width, y: rect.midY))
        return p
    }
}
