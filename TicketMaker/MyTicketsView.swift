import UIKit
import SwiftUI

/// Every booking the user has made: Upcoming (with a countdown) or the Diary of films already watched.
struct MyTicketsView: View {
    @Environment(AppModel.self) private var model
    @Binding var tab: AppTab
    @State private var path = NavigationPath()
    @State private var pendingDelete: Booking?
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
                        SegmentSwitch(selection: $segment, upcomingCount: model.upcoming.count)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 4)
                        if segment == .upcoming { upcomingList } else { diaryList }
                    }
                }
            }
            .background(Mono.background.ignoresSafeArea())
            .navigationTitle("My Tickets")
            .navigationDestination(for: UUID.self) { _ in EditorView().modifier(StandardAppearance()) }
            .navigationDestination(for: DiaryRoute.self) { route in
                DiaryEntryView(id: route.id) {
                    model.select(route.id)
                    path.append(route.id)
                }
            }
            .sheet(isPresented: $showRecap) {
                RecapView(stats: DiaryStats(watched: model.watched, me: model.settings.hostName), owner: model.settings.hostName)
            }
            .task {
                // Open on the Diary when there is nothing coming up but films to look back on.
                guard !pickedSegment else { return }
                pickedSegment = true
                if model.upcoming.isEmpty && !model.watched.isEmpty { segment = .diary }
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
                    ForEach(model.upcoming) { row($0) }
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
                DiaryStatsCard(stats: DiaryStats(watched: model.watched, me: model.settings.hostName)) { showRecap = true }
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
                ForEach(DiaryMonth.group(model.watched)) { month in
                    Section {
                        ForEach(month.films) { diaryRow($0) }
                    } header: { header(month.title) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private func diaryRow(_ b: Booking) -> some View {
        Button {
            path.append(DiaryRoute(id: b.id))
        } label: {
            DiaryRow(booking: b, me: model.settings.hostName)
        }
        .buttonStyle(.plain)
        .listRowBackground(Mono.card)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { pendingDelete = b } label: { Label("Delete", systemImage: "trash") }
        }
        .contextMenu {
            Button { path.append(DiaryRoute(id: b.id)) } label: { Label("Open entry", systemImage: "book") }
            Button { model.select(b.id); path.append(b.id) } label: { Label("Open tickets", systemImage: "ticket") }
            Button(role: .destructive) { pendingDelete = b } label: { Label("Delete", systemImage: "trash") }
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

    private func row(_ b: Booking) -> some View {
        Button {
            model.select(b.id)
            path.append(b.id)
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
                    Text(detailLine(b))
                        .font(.caption)
                        .foregroundStyle(Mono.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(b.countdown)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(b.isPast ? Mono.tertiary : Mono.inverseText)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(b.isPast ? Color.clear : Mono.inverse, in: Capsule())
                    .overlay(Capsule().strokeBorder(b.isPast ? Mono.hairline : .clear, lineWidth: 1))
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Mono.card)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { pendingDelete = b } label: { Label("Delete", systemImage: "trash") }
            Button { model.duplicate(b.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                .tint(.gray)
        }
        .contextMenu {
            Button { model.select(b.id); path.append(b.id) } label: { Label("Open", systemImage: "ticket") }
            Button { model.duplicate(b.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            Button(role: .destructive) { pendingDelete = b } label: { Label("Delete", systemImage: "trash") }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this booking")
    }

    private func detailLine(_ b: Booking) -> String {
        let seats = b.seatList.map(\.code).filter { !$0.isEmpty }
        return [b.cinema,
                b.hall.isEmpty ? "" : "Hall \(b.hallNumber)",
                seats.isEmpty ? "" : (seats.count == 1 ? "Seat \(seats[0])" : "\(seats.count) seats · \(seats.joined(separator: ", "))"),
                b.style.name]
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
