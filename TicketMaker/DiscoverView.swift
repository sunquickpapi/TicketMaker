import UIKit
import SwiftUI

/// Now Showing / Coming Soon in Malaysia, from TMDB, plus the user's Watchlist.
/// Pick a film to plan a movie night or save it for later.
struct DiscoverView: View {
    enum Feed: String, CaseIterable, Identifiable {
        case nowShowing = "now_playing", comingSoon = "upcoming", watchlist = "watchlist"
        var id: String { rawValue }
        var title: String {
            switch self {
            case .nowShowing: "Now Showing"
            case .comingSoon: "Coming Soon"
            case .watchlist: "Watchlist"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var feed: Feed = .nowShowing
    @State private var movies: [Feed: [TMDB.Movie]] = [:]
    @State private var updated: [Feed: Date] = [:]
    @State private var restored = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var loadingFeeds: Set<Feed> = []
    @State private var errors: [Feed: String] = [:]
    @State private var selected: TMDB.Movie?
    @State private var path: [UUID] = []

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 14, alignment: .top)]

    private var loading: Bool { loadingFeeds.contains(feed) }
    private var error: String { errors[feed] ?? "" }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !model.hasTMDBKey {
                    ContentUnavailableView {
                        Label("Add your TMDB key", systemImage: "popcorn")
                    } description: {
                        Text("Discover shows what’s in Malaysian cinemas now and coming soon. Add your free TMDB key in Settings to turn it on.")
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Picker("Feed", selection: $feed) {
                                ForEach(Feed.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)

                            if feed != .watchlist { updatedLine }

                            if feed == .watchlist {
                                watchlistGrid
                            } else if loading && (movies[feed] ?? []).isEmpty {
                                ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                            } else if !error.isEmpty && (movies[feed] ?? []).isEmpty {
                                Text(error).font(.subheadline).foregroundStyle(Mono.secondary)
                                    .frame(maxWidth: .infinity).padding(.top, 40)
                            } else {
                                LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                                    ForEach(movies[feed] ?? []) { m in posterButton(m) }
                                }
                            }

                            Text("Movie data and images from TMDB.")
                                .font(.caption2)
                                .foregroundStyle(Mono.tertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 8)
                        }
                        .padding()
                    }
                    .refreshable {
                        let f = feed
                        await Task { await load(f, force: true) }.value     // finishes even if the page redraws
                    }
                    .task(id: feed) {
                        restoreSaved()
                        let f = feed
                        await Task { await load(f) }.value      // switching lists doesn't cancel this one
                    }
                    // Back in the app after a while: refresh if the list is from an earlier day or 6+ hours old.
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active { Task { await load(feed) } }
                    }
                }
            }
            .background(Mono.background.ignoresSafeArea())
            .navigationTitle("Discover")
            .navigationDestination(for: UUID.self) { _ in EditorView().modifier(StandardAppearance()) }
            .sheet(item: $selected) { m in
                MovieSheet(movie: m) {
                    // "Plan a movie night": new booking with this film, then open it.
                    Task {
                        await model.startNew(from: m)
                        selected = nil
                        try? await Task.sleep(for: .milliseconds(350))
                        path.append(model.currentID)
                    }
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .modifier(MonoPage(title: "Discover"))
        }
    }

    // MARK: Watchlist

    private func posterButton(_ m: TMDB.Movie, note: String? = nil) -> some View {
        let saved = model.isWatching(m.id)
        return Button { selected = m } label: { PosterCard(movie: m, saved: saved, note: note) }
            .buttonStyle(.plain)
            .contextMenu {
                Button { model.toggleWatch(m) } label: {
                    saved ? Label("Remove from Watchlist", systemImage: "bookmark.slash")
                          : Label("Want to watch", systemImage: "bookmark")
                }
            }
    }

    @ViewBuilder
    private var watchlistGrid: some View {
        let out = model.watchlist.filter(\.isOut)
        let soon = model.watchlist.filter { !$0.isOut }.sorted { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
        if model.watchlist.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "bookmark")
                    .font(.system(size: 34))
                    .foregroundStyle(Mono.tertiary)
                Text("Your watchlist is empty")
                    .font(.headline)
                    .foregroundStyle(Mono.text)
                Text("Tap Want to watch on any film in Now Showing or Coming Soon. Coming Soon films get a reminder on release day.")
                    .font(.subheadline)
                    .foregroundStyle(Mono.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 50)
            .padding(.horizontal, 12)
        } else {
            if !out.isEmpty { watchSection("In cinemas", out) }
            if !soon.isEmpty { watchSection("Coming soon", soon) }
            Text("Touch and hold a poster to remove it.")
                .font(.footnote)
                .foregroundStyle(Mono.tertiary)
        }
    }

    private func watchSection(_ title: String, _ items: [WatchItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption.weight(.medium))
                .tracking(2)
                .foregroundStyle(Mono.tertiary)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 18) {
                ForEach(items) { item in posterButton(item.movie, note: watchNote(item)) }
            }
        }
    }

    /// "Planned · Sat 20 Dec" when there's already a booking for the film.
    private func watchNote(_ item: WatchItem) -> String? {
        guard let b = model.plannedBooking(for: item.id) else { return nil }
        return b.isPast ? "Watched" : "Planned · " + b.formatted("EEE d MMM")
    }

    // MARK: Loading and freshness

    /// "Updated 2 hours ago", or "Updating…" while a refresh runs.
    private var updatedLine: some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            HStack(spacing: 6) {
                if loading {
                    ProgressView().controlSize(.mini)
                    Text("Updating…")
                } else if let when = updated[feed] {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("Updated \(Self.ago(when, now: ctx.date))")
                    if !error.isEmpty { Text("· couldn’t refresh") }
                }
            }
            .font(.caption)
            .foregroundStyle(Mono.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(.easeInOut(duration: 0.2), value: loading)
        }
    }

    private static func ago(_ date: Date, now: Date) -> String {
        if now.timeIntervalSince(date) < 60 { return "just now" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: date, relativeTo: now)
    }

    /// A list needs fetching again when it's from an earlier day or more than 6 hours old.
    private func isStale(_ f: Feed) -> Bool {
        guard let when = updated[f], !(movies[f] ?? []).isEmpty else { return true }
        return !Calendar.current.isDateInToday(when) || Date().timeIntervalSince(when) > 6 * 3600
    }

    /// Shows the last saved lists straight away (also offline), once per launch.
    private func restoreSaved() {
        guard !restored else { return }
        restored = true
        for (raw, entry) in DiscoverStore.load() {
            guard let f = Feed(rawValue: raw) else { continue }
            movies[f] = f == .comingSoon ? Self.stillComing(entry.movies) : entry.movies
            updated[f] = entry.updated
        }
    }

    private static func stillComing(_ list: [TMDB.Movie]) -> [TMDB.Movie] {
        let today = ISO8601DateFormatter.dateOnly.string(from: Date())
        return list.filter { ($0.releaseDate ?? "") > today }
            .sorted { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
    }

    private func load(_ f: Feed, force: Bool = false) async {
        guard f != .watchlist, model.hasTMDBKey, !loadingFeeds.contains(f) else { return }
        guard force || isStale(f) else { return }
        loadingFeeds.insert(f)
        errors[f] = nil
        defer { loadingFeeds.remove(f) }
        do {
            var list = try await TMDB.fullList(f.rawValue, key: model.tmdbKey)
            if f == .comingSoon { list = Self.stillComing(list) }
            withAnimation(.easeInOut(duration: 0.25)) { movies[f] = list }
            updated[f] = Date()
            DiscoverStore.save(f.rawValue, movies: list)
        } catch {
            // Keep showing the saved list; the line above it says the refresh failed.
            errors[f] = error.localizedDescription
        }
    }
}

/// The last Now Showing / Coming Soon lists, saved on the phone (discover.json) with when they were fetched.
enum DiscoverStore {
    struct Entry: Codable {
        var updated: Date
        var movies: [TMDB.Movie]
    }

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("discover.json")
    }

    static func load() -> [String: Entry] {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return saved
    }

    static func save(_ feed: String, movies: [TMDB.Movie]) {
        var all = load()
        all[feed] = Entry(updated: Date(), movies: movies)
        if let data = try? JSONEncoder().encode(all) { try? data.write(to: fileURL, options: .atomic) }
    }
}

extension ISO8601DateFormatter {
    /// "2026-12-18" in the phone's time zone.
    static let dateOnly: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        f.timeZone = .current
        return f
    }()
}

private struct PosterCard: View {
    let movie: TMDB.Movie
    var saved = false
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Fixed 2:3 frame so every poster is the same size, whatever the image.
            Color.clear
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    AsyncImage(url: TMDB.imageURL(movie.posterPath, size: "w342")) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        default:
                            Mono.cardRaised.overlay(Image(systemName: "film").foregroundStyle(Mono.tertiary))
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Mono.hairline, lineWidth: 1))
            .overlay(alignment: .topTrailing) {
                if saved {
                    Image(systemName: "bookmark.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 26, height: 26)
                        .background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .padding(6)
                        .accessibilityLabel("On your watchlist")
                }
            }

            Text(movie.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Mono.text)
                .lineLimit(2, reservesSpace: true)   // every card the same height
            if let d = movie.releaseDate, !d.isEmpty {
                Text(DiscoverDate.short(d))
                    .font(.caption)
                    .foregroundStyle(Mono.tertiary)
            }
            if let note {
                Text(note)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Mono.text)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

enum DiscoverDate {
    /// "2026-12-18" → "18 Dec 2026"
    static func short(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter.dateOnly.date(from: iso) else { return iso }
        let f = DateFormatter()
        f.dateFormat = "d MMM yyyy"
        return f.string(from: d)
    }
}

/// Details for one film, with "Plan a movie night".
private struct MovieSheet: View {
    let movie: TMDB.Movie
    let plan: () -> Void
    @Environment(AppModel.self) private var model
    @State private var details: TMDB.Details?
    @State private var detailsFailed = false
    @State private var planning = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    AsyncImage(url: TMDB.imageURL(movie.posterPath, size: "w342")) { phase in
                        switch phase {
                        case .success(let image): image.resizable().scaledToFill()
                        default: Mono.cardRaised
                        }
                    }
                    .frame(width: 120, height: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(movie.title).font(.title3.weight(.semibold)).foregroundStyle(Mono.text)
                        if let d = movie.releaseDate, !d.isEmpty {
                            Text(DiscoverDate.short(d)).font(.subheadline).foregroundStyle(Mono.secondary)
                        }
                        if let details {
                            let runtime = (details.runtime ?? 0) > 0 ? "\((details.runtime ?? 0) / 60)h \((details.runtime ?? 0) % 60)m" : ""
                            Text([details.certification, runtime].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(Mono.secondary)
                            Text(details.genres.prefix(3).map(\.name).joined(separator: ", "))
                                .font(.caption).foregroundStyle(Mono.tertiary)
                        } else if detailsFailed {
                            Text("Couldn’t load the rating and runtime.")
                                .font(.caption).foregroundStyle(Mono.tertiary)
                        } else {
                            ProgressView().padding(.top, 4)
                        }
                    }
                }

                if let o = movie.overview, !o.isEmpty {
                    Text(o).font(.body).foregroundStyle(Mono.secondary)
                }

                Button {
                    planning = true
                    plan()
                } label: {
                    HStack {
                        if planning { ProgressView().tint(Mono.inverseText) }
                        Text(planning ? "Setting up…" : "Plan a movie night")
                    }
                }
                .buttonStyle(MonoButtonStyle())
                .disabled(planning)

                let watching = model.isWatching(movie.id)
                Button { model.toggleWatch(movie) } label: {
                    Label(watching ? "On your watchlist" : "Want to watch",
                          systemImage: watching ? "bookmark.fill" : "bookmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Mono.text)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .overlay(Capsule().strokeBorder(Mono.strongLine, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.selection, trigger: watching)
                .accessibilityHint(watching ? "Removes this film from your watchlist" : "Saves this film to your watchlist")

                if let b = model.plannedBooking(for: movie.id), !b.isPast {
                    Label("You already have tickets for \(b.formatted("EEE d MMM")).", systemImage: "ticket")
                        .font(.footnote)
                        .foregroundStyle(Mono.secondary)
                }

                Text(footnote(watching: watching))
                    .font(.footnote)
                    .foregroundStyle(Mono.tertiary)
            }
            .padding(20)
        }
        .background(Mono.background.ignoresSafeArea())
        .task {
            details = try? await TMDB.details(movie.id, key: model.tmdbKey)
            detailsFailed = details == nil
        }
    }

    private func footnote(watching: Bool) -> String {
        let plan = "Plan a movie night starts a new ticket with this film’s title and poster. Add the cinema and seats, or paste your receipt once you’ve booked."
        guard watching, let at = ReleaseReminders.fireDate(WatchItem(movie)) else { return plan }
        guard model.settings.remindersOn && model.settings.remindRelease else {
            return "Turn on Reminders in Settings to get a reminder on release day. " + plan
        }
        let f = DateFormatter()
        f.dateFormat = "EEE d MMM"
        return "We’ll remind you at 9 am on \(f.string(from: at)), when it’s out. " + plan
    }
}
