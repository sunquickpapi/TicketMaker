import UIKit
import SwiftUI

// MARK: - Home
//
// What matters today, in one place: the next movie night as a ticket, anything that needs you,
// films in cinemas (Discover opens from here), your watchlist and what you watched last.

struct HomePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Binding var tab: AppTab
    /// Changes when the app is left, so it always reopens on the top of Home.
    let resetCount: Int
    @State private var path = NavigationPath()
    @State private var lists = DiscoverLists.shared
    @State private var selected: TMDB.Movie?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        nextNight.id("top")
                        let todo = tasks
                        if !todo.isEmpty { taskSection(todo) }
                        if model.hasTMDBKey { cinemaSection }
                        if !watchlist.isEmpty { watchlistSection }
                        if !recent.isEmpty { recentSection }
                    }
                    .padding(.top, 6)
                    .padding(.bottom, 34)       // clear of the raised Create button
                }
                .refreshable { await Task { await lists.load(.nowShowing, key: model.tmdbKey, force: true) }.value }
                .onChange(of: resetCount) { _, _ in
                    path = NavigationPath()
                    selected = nil
                    proxy.scrollTo("top", anchor: .top)
                }
            }
            .background(Mono.background.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) { header }
            .navigationTitle("Home")
            .toolbar(.hidden, for: .navigationBar)
            .tint(Mono.text)
            .navigationDestination(for: DiscoverFeed.self) { feed in
                DiscoverView(feed: feed) { path.append($0) }
            }
            .navigationDestination(for: NightRoute.self) { route in
                MovieNightView(id: route.id) { id in
                    model.select(id)
                    path.append(id)
                }
            }
            .navigationDestination(for: UUID.self) { _ in EditorView().modifier(StandardAppearance()) }
            .movieSheet($selected) { path.append($0) }
            .task {
                lists.restoreSaved()
                await Task { await lists.load(.nowShowing, key: model.tmdbKey) }.value
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await lists.load(.nowShowing, key: model.tmdbKey) } }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        TimelineView(.everyMinute) { ctx in
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.day.string(from: ctx.date).uppercased())
                        .font(.caption.weight(.medium))
                        .tracking(1.6)
                        .foregroundStyle(Mono.tertiary)
                    Text(greeting(ctx.date))
                        .font(.title.bold())
                        .foregroundStyle(Mono.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { tab = .profile } label: { MyAvatar(size: 42) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Profile")
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Mono.background)
    }

    private func greeting(_ now: Date) -> String {
        let hour = Calendar.current.component(.hour, from: now)
        let hello = switch hour {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
        let first = model.settings.hostName.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? hello : "\(hello), \(first)"
    }

    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "EEEE d MMMM"
        return f
    }()

    // MARK: Next movie night

    @ViewBuilder
    private var nextNight: some View {
        let shows = model.upcomingSessions
        VStack(alignment: .leading, spacing: 12) {
            if let next = shows.first {
                sectionHeader("Next movie night", link: shows.count > 1 ? "\(shows.count - 1) more" : nil) {
                    tab = .tickets
                }
                Button { path.append(NightRoute(id: next[0].id)) } label: {
                    NightTicket(night: Booking.merged(next), me: model.settings.hostName)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens this movie night")
                .padding(.horizontal, 20)
            } else {
                emptyTicket.padding(.horizontal, 20)
            }
        }
    }

    private var emptyTicket: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("No movie night planned")
                    .font(.title3.bold())
                    .foregroundStyle(Mono.text)
                Text("Turn a booking receipt into tickets, or find a film to plan around.")
                    .font(.subheadline)
                    .foregroundStyle(Mono.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { tab = .create } label: { Text("Create a ticket").minimumScaleFactor(0.75) }
                    .buttonStyle(MonoButtonStyle())
                Button { path.append(DiscoverFeed.nowShowing) } label: {
                    Text("Find a film")
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(Mono.text)
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity)
                        .overlay(Capsule().strokeBorder(Mono.strongLine, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(Mono.strongLine, style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
        }
    }

    // MARK: Needs you

    private struct HomeTask: Identifiable {
        let id: String
        let icon: String
        let title: String
        let detail: String
        let action: () -> Void
    }

    private var tasks: [HomeTask] {
        var list: [HomeTask] = []
        if model.bookingNeedsSave {
            let b = model.booking
            list.append(HomeTask(id: "draft", icon: "ticket", title: "Finish your ticket",
                                 detail: b.title.isEmpty ? "Not saved yet" : "\(b.title) isn’t saved yet") { tab = .create })
        }
        if let q = model.sessionQuestion, let b = model.bookings.first(where: { $0.id == q.newID }) {
            list.append(HomeTask(id: "session-\(q.newID)", icon: "square.on.square", title: "Same session?",
                                 detail: "You have two tickets for \(b.displayTitle)") { model.askSessionAgain += 1 })
        }
        for group in model.upcomingSessions.filter({ $0.contains(where: \.needsGuests) }).prefix(2) {
            let b = group[0]
            list.append(HomeTask(id: "names-\(b.id)", icon: "person.badge.plus", title: "Who’s coming?",
                                 detail: "Add names for \(b.displayTitle)") { path.append(NightRoute(id: b.id)) })
        }
        // Only recent films: old bookings imported from email aren't nagged about.
        let recently = Date().addingTimeInterval(-60 * 86_400)
        if let b = model.watchedNights.first(where: { $0.rating == 0 && $0.date > recently }) {
            list.append(HomeTask(id: "rate-\(b.id)", icon: "star", title: "How was \(b.displayTitle)?",
                                 detail: "Rate it and add a note or photo") { path.append(NightRoute(id: b.id)) })
        }
        return list
    }

    private func taskSection(_ tasks: [HomeTask]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Needs you")
            VStack(spacing: 0) {
                ForEach(tasks) { task in
                    Button(action: task.action) {
                        HStack(spacing: 14) {
                            Image(systemName: task.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Mono.inverseText)
                                .frame(width: 38, height: 38)
                                .background(Mono.inverse, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(task.title).font(.headline).foregroundStyle(Mono.text).lineLimit(1)
                                Text(task.detail).font(.subheadline).foregroundStyle(Mono.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Mono.tertiary)
                        }
                        .padding(14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    if task.id != tasks.last?.id {
                        Rectangle().fill(Mono.hairline).frame(height: 1).padding(.leading, 66)
                    }
                }
            }
            .background(Mono.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Mono.hairline, lineWidth: 1))
            .padding(.horizontal, 20)
        }
    }

    // MARK: In cinemas

    private var cinemaSection: some View {
        let films = Array((lists.movies[.nowShowing] ?? []).prefix(12))
        return VStack(alignment: .leading, spacing: 12) {
            sectionHeader("In cinemas now", link: "See all") { path.append(DiscoverFeed.nowShowing) }
            if films.isEmpty {
                if let problem = lists.errors[.nowShowing] {
                    Text(problem)
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                        .padding(.horizontal, 20)
                } else {
                    strip {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 10).fill(Mono.card).frame(width: 118, height: 177)
                        }
                    }
                    .accessibilityLabel("Loading films")
                }
            } else {
                strip {
                    ForEach(films) { m in
                        Button { selected = m } label: {
                            PosterCard(movie: m, saved: model.isWatching(m.id)).frame(width: 118)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: Watchlist

    /// Films you want to see and haven't booked: the ones already out first, then by release date.
    private var watchlist: [WatchItem] {
        let open = model.watchlist.filter { model.plannedBooking(for: $0.id) == nil }
        return open.filter(\.isOut) + open.filter { !$0.isOut }.sorted { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
    }

    private var watchlistSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Your watchlist", link: "See all") { path.append(DiscoverFeed.watchlist) }
            strip {
                ForEach(watchlist.prefix(10)) { item in
                    Button { selected = item.movie } label: {
                        PosterCard(movie: item.movie, note: item.isOut ? "In cinemas" : "Coming soon").frame(width: 118)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Watched

    private var recent: [Booking] { Array(model.watchedNights.prefix(8)) }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Recently watched", link: "Diary") {
                model.openDiary = true
                tab = .tickets
            }
            strip {
                ForEach(recent) { b in
                    Button { path.append(NightRoute(id: b.id)) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            PosterThumb(booking: b).frame(width: 92, height: 138)
                            Text(b.displayTitle)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Mono.text)
                                .lineLimit(1)
                            if b.rating > 0 {
                                StarRow(rating: b.rating)
                            } else {
                                Text(b.formatted("d MMM yyyy")).font(.caption).foregroundStyle(Mono.tertiary)
                            }
                        }
                        .frame(width: 92, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Pieces

    private func sectionHeader(_ title: String, link: String? = nil, action: @escaping () -> Void = {}) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title.uppercased())
                .font(.caption.weight(.medium))
                .tracking(2)
                .foregroundStyle(Mono.tertiary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let link {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(link)
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Mono.text)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
    }

    /// A row that scrolls sideways, right to the edges of the screen.
    private func strip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) { content() }
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
    }
}

// MARK: - The next movie night, as a ticket with a tear-off stub

struct NightTicket: View {
    let night: Booking
    var me = ""
    private static let stub: CGFloat = 66

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                PosterThumb(booking: night).frame(width: 88, height: 132)
                VStack(alignment: .leading, spacing: 7) {
                    TimelineView(.everyMinute) { ctx in
                        Text(night.liveCountdown(ctx.date))
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Brand.cream)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(Brand.maroon, in: Capsule())
                    }
                    Text(night.displayTitle)
                        .font(.title3.bold())
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    if !cinema.isEmpty {
                        Text(cinema).font(.subheadline).opacity(0.75).lineLimit(1)
                    }
                    Text(people).font(.subheadline).opacity(0.75).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(16)

            DashLine()
                .stroke(Mono.inverseText.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                .frame(height: 1)
                .padding(.horizontal, 18)

            HStack(alignment: .top, spacing: 10) {
                cell("DATE", night.formatted("EEE d MMM"))
                cell("TIME", night.hasTime ? night.formatted("h:mm a") : "—")
                if !night.hall.isEmpty { cell("HALL", night.hallNumber) }
                cell("SEATS", seats)
            }
            .padding(.horizontal, 18)
            .frame(height: Self.stub - 1)
        }
        .foregroundStyle(Mono.inverseText)
        .background(Mono.inverse, in: TicketOutline(stub: Self.stub))
        .contentShape(TicketOutline(stub: Self.stub))
        .accessibilityElement(children: .combine)
    }

    private var cinema: String {
        [night.cinema, night.place].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var people: String {
        let with = night.companions(me: me)
        if night.needsGuests { return "Add who’s coming" }
        if with.isEmpty { return night.isSolo ? "Solo movie night" : "\(night.seatList.count) tickets" }
        return with.count <= 2 ? "With " + with.joined(separator: " and ") : "With \(with[0]) and \(with.count - 1) others"
    }

    private var seats: String {
        let codes = night.seatList.map(\.code).filter { !$0.isEmpty }
        if codes.isEmpty { return "—" }
        return codes.count <= 2 ? codes.joined(separator: ", ") : "\(codes[0]) +\(codes.count - 1)"
    }

    private func cell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2.weight(.semibold)).tracking(1).opacity(0.6)
            Text(value).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A rounded ticket with a notch on each side where the stub tears off.
struct TicketOutline: Shape {
    let stub: CGFloat
    var corner: CGFloat = 20
    var notch: CGFloat = 9

    func path(in r: CGRect) -> Path {
        let y = r.maxY - stub
        var cuts = Path()
        for x in [r.minX, r.maxX] {
            cuts.addEllipse(in: CGRect(x: x - notch, y: y - notch, width: notch * 2, height: notch * 2))
        }
        return Path(roundedRect: r, cornerRadius: corner, style: .continuous).subtracting(cuts)
    }
}
