import UIKit
import SwiftUI

/// Every booking the user has made: Upcoming (with a countdown) or the Diary of films already watched.
struct MyTicketsView: View {
    @Environment(AppModel.self) private var model
    @Binding var tab: AppTab
    @State private var path = NavigationPath()
    @State private var pendingDelete: Booking?
    @State private var deletingGroup: [Booking]?     // same show, several bookings: which to delete
    @State private var segment: TicketsSegment = .upcoming
    @State private var pickedSegment = false
    @State private var showRecap = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if model.savedBookings.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 0) {
                        SegmentSwitch(selection: $segment, upcomingCount: model.upcomingSessions.count)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 4)
                        switch segment {
                        case .upcoming: upcomingList
                        case .diary: diaryList
                        case .wall: TicketWallView { path.append(NightRoute(id: $0)) }
                        }
                    }
                }
            }
            .background(Mono.background.ignoresSafeArea())
            .navigationTitle("My Tickets")
            .navigationDestination(for: UUID.self) { _ in EditorView().modifier(StandardAppearance()) }
            .navigationDestination(for: NightRoute.self) { route in
                MovieNightView(id: route.id) { id in
                    model.select(id)
                    path.append(id)
                }
            }
            .sheet(isPresented: $showRecap) {
                RecapView(stats: DiaryStats(watched: model.watchedNights, me: model.settings.hostName), owner: model.settings.hostName)
            }
            .onChange(of: model.openNight, initial: true) { _, id in
                guard let id else { return }
                tab = .tickets
                path = NavigationPath()
                path.append(NightRoute(id: id))
                model.openNight = nil
            }
            .task {
                // Open on the Diary when there is nothing coming up but films to look back on.
                guard !pickedSegment else { return }
                pickedSegment = true
                if model.upcoming.isEmpty && !model.watched.isEmpty { segment = .diary }
            }
            .confirmationDialog("Delete which booking?", isPresented: Binding(get: { deletingGroup != nil }, set: { if !$0 { deletingGroup = nil } }),
                                titleVisibility: .visible, presenting: deletingGroup) { group in
                ForEach(group) { b in
                    Button("Delete \(seatsLabel([b]))", role: .destructive) { model.delete(b.id) }
                }
                Button("Delete all \(group.count)", role: .destructive) { for b in group { model.delete(b.id) } }
            } message: { _ in
                Text("Their tickets and reminders are removed from this iPhone. Images you already saved to Photos stay.")
            }
            .confirmationDialog("Delete this booking?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                                titleVisibility: .visible, presenting: pendingDelete) { b in
                Button("Delete \(b.title.isEmpty ? "booking" : b.title)", role: .destructive) { model.delete(b.id) }
            } message: { _ in
                Text("Its tickets and reminders are removed from this iPhone. Images you already saved to Photos stay.")
            }
            .modifier(MonoPage(title: "My Tickets"))
        }
    }

    private var upcomingList: some View {
        List {
            if model.upcoming.isEmpty {
                Section {
                    Text("No movie nights coming up. Films you’ve watched are in your Diary.")
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                        .listRowBackground(Mono.card)
                }
            } else {
                Section {
                    ForEach(model.upcomingSessions, id: \.first!.id) { row($0) }
                }
                Section {
                    Text("Swipe left on a ticket to delete or duplicate it.")
                        .font(.footnote)
                        .foregroundStyle(Mono.tertiary)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private var diaryList: some View {
        List {
            Section {
                DiaryStatsCard(stats: DiaryStats(watched: model.watchedNights, me: model.settings.hostName)) { showRecap = true }
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            if model.watched.isEmpty {
                Section {
                    Text("Films move here after the show, so you can rate them and add a note.")
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                        .listRowBackground(Mono.card)
                }
            } else {
                ForEach(DiaryMonth.group(model.watchedNights)) { month in
                    Section {
                        ForEach(month.films) { diaryRow($0) }
                    } header: { header(month.title) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    /// `b` is the whole show merged into one booking (its id is the show's first booking).
    private func diaryRow(_ b: Booking) -> some View {
        Button {
            path.append(NightRoute(id: b.id))
        } label: {
            DiaryRow(booking: b, me: model.settings.hostName)
        }
        .buttonStyle(.plain)
        .listRowBackground(Mono.card)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { askDelete(model.show(containing: b.id)) } label: { Label("Delete", systemImage: "trash") }
                .tint(.red)
        }
        .contextMenu {
            Button { path.append(NightRoute(id: b.id)) } label: { Label("Open entry", systemImage: "book") }
            Button { model.select(b.id); path.append(b.id) } label: { Label("Open tickets", systemImage: "ticket") }
            Button(role: .destructive) { askDelete(model.show(containing: b.id)) } label: { Label("Delete", systemImage: "trash") }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this diary entry")
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.medium))
            .tracking(2)
            .foregroundStyle(Mono.tertiary)
    }

    /// One row per show. Several bookings for the same show (e.g. two receipts) share a row.
    private func row(_ group: [Booking]) -> some View {
        let b = group[0]
        let tickets = ticketCount(group)
        return Button {
            open(group)
        } label: {
            HStack(spacing: 14) {
                PosterThumb(booking: b)
                    .frame(width: 46, height: 69)
                VStack(alignment: .leading, spacing: 3) {
                    Text(b.title.isEmpty ? "Untitled movie" : b.title)
                        .font(.headline)
                        .foregroundStyle(Mono.text)
                        .lineLimit(1)
                    Text(b.formatted(b.hasTime ? "EEE d MMM · h:mm a" : "EEE d MMM yyyy"))
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                    Text(detailLine(group))
                        .font(.caption)
                        .foregroundStyle(Mono.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .leading, spacing: 6) {
                    Text(b.countdown)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(b.isPast ? Mono.tertiary : Mono.inverseText)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(b.isPast ? Color.clear : Mono.inverse, in: Capsule())
                        .overlay(Capsule().strokeBorder(b.isPast ? Mono.hairline : .clear, lineWidth: 1))
                    if tickets > 1 {
                        Text("\(tickets) tickets")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Mono.secondary)
                            .padding(.leading, 8)
                    }
                    if group.contains(where: \.needsGuests) {
                        Label("Add names", systemImage: "person.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Mono.text)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .overlay(Capsule().strokeBorder(Mono.strongLine, lineWidth: 1))
                            .accessibilityLabel("Guest names needed")
                    }
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Mono.card)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { askDelete(group) } label: { Label("Delete", systemImage: "trash") }
                .tint(.red)
            if group.count == 1 {
                Button { model.duplicate(b.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    .tint(.gray)
            }
        }
        .contextMenu {
            Button { open(group) } label: { Label("Movie night", systemImage: "popcorn") }
            if group.count == 1 {
                Button { model.select(b.id); path.append(b.id) } label: { Label("Edit tickets", systemImage: "ticket") }
                Button { model.duplicate(b.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            } else {
                ForEach(group) { one in
                    Button { model.select(one.id); path.append(one.id) } label: { Label("Edit \(seatsLabel([one]))", systemImage: "ticket") }
                }
            }
            Button(role: .destructive) { askDelete(group) } label: { Label("Delete", systemImage: "trash") }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this movie night")
    }

    /// Every show opens its Movie night page; several bookings for it share the page.
    private func open(_ group: [Booking]) {
        path.append(NightRoute(id: group[0].id))
    }

    private func askDelete(_ group: [Booking]) {
        if group.count == 1 { pendingDelete = group[0] } else { deletingGroup = group }
    }

    /// Every seat in the group, each once (a seat in two bookings counts once).
    private func uniqueSeats(_ group: [Booking]) -> [String] {
        var seen = Set<String>()
        return group.flatMap { $0.seatList.map(\.code) }
            .filter { !$0.isEmpty && seen.insert($0.uppercased()).inserted }
    }

    /// Tickets for the show: one per different seat, plus one for each booking with no seat codes.
    private func ticketCount(_ group: [Booking]) -> Int {
        uniqueSeats(group).count + group.filter { $0.seatList.allSatisfy { $0.code.isEmpty } }.count
    }

    /// "Seats F10, F11" / "Seat F12" / "Booking 12345678" when there are no seat codes.
    private func seatsLabel(_ group: [Booking]) -> String {
        let codes = uniqueSeats(group)
        if codes.isEmpty { return group.count == 1 ? "Booking \(group[0].bookingNo)" : "\(group.count) bookings" }
        return codes.count == 1 ? "Seat \(codes[0])" : "Seats \(codes.joined(separator: ", "))"
    }

    private func detailLine(_ group: [Booking]) -> String {
        let b = group[0]
        let codes = uniqueSeats(group)
        let styles = Set(group.map(\.style))
        return [b.cinema,
                b.hall.isEmpty ? "" : "Hall \(b.hallNumber)",
                codes.isEmpty ? "" : seatsLabel(group),
                styles.count == 1 ? b.style.name : ""]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No tickets yet", systemImage: "ticket")
        } description: {
            Text("Make tickets from a booking receipt and they’ll be kept here, with a countdown to the show.")
        } actions: {
            Button { tab = .create } label: {
                Label("Create a ticket", systemImage: "plus")
            }
            .buttonStyle(MonoButtonStyle())
            .frame(width: 240)
            .padding(.top, 8)
        }
        .foregroundStyle(Mono.text)
    }
}

/// Small poster for lists: the saved TMDB poster, else a ticket icon in the booking's colour.
struct PosterThumb: View {
    let booking: Booking
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                booking.theme.border
                Image(systemName: "ticket")
                    .font(.title3)
                    .foregroundStyle(booking.theme.panel)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Mono.hairline, lineWidth: 1))
        .task(id: booking.tmdbID) { image = PosterStore.load(booking.tmdbID) }
        .accessibilityHidden(true)
    }
}

extension Booking {
    /// Same film, same show time, same cinema and hall — e.g. two receipts for one movie night.
    func sameShow(as other: Booking) -> Bool {
        func norm(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces).lowercased() }
        return !norm(title).isEmpty && norm(title) == norm(other.title)
            && norm(cinema) == norm(other.cinema) && norm(hall) == norm(other.hall)
            && hasTime == other.hasTime
            && (hasTime ? abs(date.timeIntervalSince(other.date)) < 60
                        : Calendar.current.isDate(date, inSameDayAs: other.date))
    }
}

extension AppModel {
    /// Upcoming bookings grouped by show, soonest first.
    var upcomingSessions: [[Booking]] {
        var groups: [[Booking]] = []
        for b in upcoming {
            if let i = groups.firstIndex(where: { $0[0].sameShow(as: b) }) { groups[i].append(b) }
            else { groups.append([b]) }
        }
        return groups
    }
}
