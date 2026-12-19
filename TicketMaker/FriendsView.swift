import UIKit
import SwiftUI

// MARK: - Friends
//
// Built from the guest names already typed in "Who's coming?" — nothing new is saved.
// A friend is anyone named on your saved bookings except you (Settings → Your name).
// One-ticket nights are yours alone, so only a host who isn't you counts there.

struct Friend: Identifiable {
    let id: String          // lower-cased name, so "aisyah" and "Aisyah" are one person
    let name: String        // spelling from the most recent booking
    let nights: [Booking]   // one per show, newest first

    var watched: [Booking] { nights.filter(\.isPast) }
    var next: Booking? { nights.filter { !$0.isPast }.min { $0.date < $1.date } }
    var last: Booking? { watched.first }

    var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    var nightsText: String {
        let n = watched.count
        return n == 1 ? "1 movie night" : "\(n) movie nights"
    }
}

struct FriendRoute: Hashable { let id: String }

extension Booking {
    /// Everyone on this booking who isn't you: guests, plus a host who isn't you.
    func people(me: String) -> [String] {
        var list = companions(me: me)
        let h = host.trimmingCharacters(in: .whitespaces)
        let meKey = me.trimmingCharacters(in: .whitespaces).lowercased()
        if !h.isEmpty, h.lowercased() != meKey, !list.contains(where: { $0.lowercased() == h.lowercased() }) {
            list.insert(h, at: 0)
        }
        return list
    }
}

extension AppModel {
    /// Friends, most movie nights first (ties: most recent first).
    var friends: [Friend] {
        let me = settings.hostName
        var order: [String] = []
        var names: [String: String] = [:]
        var nights: [String: [Booking]] = [:]
        for b in savedBookings.sorted(by: { $0.date > $1.date }) {
            for person in b.people(me: me) {
                let key = person.lowercased()
                if names[key] == nil { names[key] = person; order.append(key) }
                // Two receipts for the same show are one movie night.
                if !(nights[key] ?? []).contains(where: { $0.sameShow(as: b) }) {
                    nights[key, default: []].append(b)
                }
            }
        }
        return order.map { Friend(id: $0, name: names[$0] ?? $0, nights: nights[$0] ?? []) }
            .sorted { a, b in
                if a.watched.count != b.watched.count { return a.watched.count > b.watched.count }
                return (a.nights.first?.date ?? .distantPast) > (b.nights.first?.date ?? .distantPast)
            }
    }

    func friend(_ id: String) -> Friend? { friends.first { $0.id == id } }
}

struct Monogram: View {
    let initials: String
    var size: CGFloat = 44

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(Mono.inverseText)
            .frame(width: size, height: size)
            .background(Mono.inverse, in: Circle())
            .accessibilityHidden(true)
    }
}

// MARK: - Friends tab

struct FriendsView: View {
    @Environment(AppModel.self) private var model
    @Binding var tab: AppTab
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                let friends = model.friends
                if friends.isEmpty {
                    ContentUnavailableView {
                        Label("No friends yet", systemImage: "person.2")
                    } description: {
                        Text("When you add guest names in “Who’s coming?”, the people you go to the movies with appear here.")
                    } actions: {
                        Button { tab = .create } label: { Label("Create a ticket", systemImage: "plus") }
                            .buttonStyle(MonoButtonStyle())
                            .frame(width: 240)
                            .padding(.top, 8)
                    }
                    .foregroundStyle(Mono.text)
                } else {
                    List {
                        Section {
                            ForEach(friends) { f in
                                Button { path.append(FriendRoute(id: f.id)) } label: { row(f) }
                                    .buttonStyle(.plain)
                                    .listRowBackground(Mono.card)
                            }
                        } footer: {
                            Text("Made from the names on your tickets. To rename someone, change the name on their tickets.")
                                .font(.footnote)
                                .foregroundStyle(Mono.tertiary)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(Mono.background.ignoresSafeArea())
            .navigationTitle("Friends")
            .onChange(of: model.openFriend, initial: true) { _, id in
                // A tapped anniversary reminder opens that friend's page.
                guard let id else { return }
                tab = .friends
                path = NavigationPath()
                path.append(FriendRoute(id: id))
                model.openFriend = nil
            }
            .navigationDestination(for: FriendRoute.self) { route in
                FriendDetailView(id: route.id, path: $path)
            }
            .navigationDestination(for: NightRoute.self) { route in
                MovieNightView(id: route.id) { id in
                    model.select(id)
                    path.append(id)
                }
            }
            .navigationDestination(for: UUID.self) { _ in EditorView().modifier(StandardAppearance()) }
            .modifier(MonoPage(title: "Friends"))
        }
    }

    private func row(_ f: Friend) -> some View {
        HStack(spacing: 14) {
            FriendAvatar(friend: f)
            VStack(alignment: .leading, spacing: 3) {
                Text(f.name)
                    .font(.headline)
                    .foregroundStyle(Mono.text)
                    .lineLimit(1)
                Text(subtitle(f))
                    .font(.subheadline)
                    .foregroundStyle(Mono.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let next = f.next {
                Text(next.countdown)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Mono.inverseText)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Mono.inverse, in: Capsule())
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func subtitle(_ f: Friend) -> String {
        if let last = f.last {
            return "\(f.nightsText) · last: \(last.displayTitle)"
        }
        if let next = f.next {
            return "First movie night: \(next.displayTitle)"
        }
        return f.nightsText
    }
}

// MARK: - One friend

struct FriendDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let id: String
    @Binding var path: NavigationPath
    @State private var editing = false
    @State private var planning = false

    var body: some View {
        Group {
            if let f = model.friend(id) {
                List {
                    headerSection(f)
                    togetherSection(f)
                    photosSection(f)
                    comingUpSection(f)
                    watchlistSection(f)
                    if !f.watched.isEmpty {
                        Section {
                            ForEach(f.watched) { b in
                                Button { path.append(NightRoute(id: b.id)) } label: { filmRow(b, upcoming: false) }
                                    .buttonStyle(.plain)
                                    .listRowBackground(Mono.card)
                            }
                        } header: { header("Watched together") }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .sheet(isPresented: $editing) { FriendEditSheet(friend: f) }
            } else {
                ContentUnavailableView("No movie nights with this name any more", systemImage: "person.slash")
            }
        }
        .background(Mono.background.ignoresSafeArea())
        .navigationTitle(model.friend(id)?.name ?? "Friend")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.friend(id) != nil {
                ToolbarItem(placement: .topBarTrailing) { Button("Edit") { editing = true } }
            }
        }
    }

    // MARK: Header: avatar, name, Plan, WhatsApp

    private func headerSection(_ f: Friend) -> some View {
        Section {
            VStack(spacing: 8) {
                Button { editing = true } label: { FriendAvatar(friend: f, size: 80) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit photo and details for \(f.name)")
                Text(f.name)
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(Mono.text)
                Text(summary(f))
                    .font(.subheadline)
                    .foregroundStyle(Mono.secondary)
                    .multilineTextAlignment(.center)

                VStack(spacing: 8) {
                    Button { plan(f, movie: nil) } label: {
                        HStack {
                            if planning { ProgressView().tint(Mono.inverseText) }
                            Label("Plan a movie night", systemImage: "plus")
                        }
                    }
                    .buttonStyle(MonoButtonStyle())
                    .disabled(planning)

                    let phone = model.profile(f.id).phone
                    if !phone.isEmpty {
                        Button { whatsApp(f, phone: phone) } label: {
                            Label("Invite on WhatsApp", systemImage: "message")
                                .font(.body.weight(.bold))
                                .foregroundStyle(Mono.text)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Mono.strongLine, lineWidth: 1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    // MARK: Together

    @ViewBuilder
    private func togetherSection(_ f: Friend) -> some View {
        let t = TogetherStats(f)
        if t.nights > 0 {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        tile("Movie nights", "\(t.nights)")
                        if !t.timeText.isEmpty { tile("At the movies", t.timeText) }
                        if !t.genre.isEmpty { tile("Favourite genre", t.genre) }
                        if let avg = t.averageRating { tile("Your average", String(format: "★ %.1f", avg)) }
                        if !t.cinema.isEmpty { tile("Usual cinema", t.cinema) }
                    }
                    if let first = t.first {
                        Text("First movie night: **\(first.displayTitle)**, \(first.formatted("d MMM yyyy"))")
                            .font(.footnote)
                            .foregroundStyle(Mono.secondary)
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(Mono.card)
            } header: { header("Together") }
        }
    }

    private func tile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.headline)
                .foregroundStyle(Mono.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(Mono.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Mono.background, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    // MARK: Photos together

    private struct Shot: Hashable { let night: UUID; let name: String }

    @ViewBuilder
    private func photosSection(_ f: Friend) -> some View {
        let shots = f.nights.sorted { $0.date > $1.date }.flatMap { b in b.photos.map { Shot(night: b.id, name: $0) } }
        if !shots.isEmpty {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shots, id: \.name) { shot in
                            Button { path.append(NightRoute(id: shot.night)) } label: {
                                Color.clear
                                    .frame(width: 96, height: 96)
                                    .overlay {
                                        if let img = NightPhotos.load(shot.name) {
                                            Image(uiImage: img).resizable().scaledToFill()
                                        } else { Mono.background }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Photo from a movie night, opens that night")
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Mono.card)
            } header: { header("Photos together") }
        }
    }

    // MARK: Coming up (or an invitation to plan one)

    @ViewBuilder
    private func comingUpSection(_ f: Friend) -> some View {
        let upcoming = f.nights.filter { !$0.isPast }.sorted { $0.date < $1.date }
        Section {
            if upcoming.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "popcorn")
                        .font(.title2)
                        .foregroundStyle(Mono.tertiary)
                    Text("Your next movie night with \(f.name) could go here.")
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                        .multilineTextAlignment(.center)
                    Button("Plan it") { plan(f, movie: nil) }
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Mono.text)
                        .buttonStyle(.plain)
                        .disabled(planning)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Mono.strongLine, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } else {
                ForEach(upcoming) { b in
                    Button { path.append(NightRoute(id: b.id)) } label: { filmRow(b, upcoming: true) }
                        .buttonStyle(.plain)
                        .listRowBackground(Mono.card)
                }
            }
        } header: { header("Coming up") }
    }

    // MARK: Watchlist: pick something to see together

    @ViewBuilder
    private func watchlistSection(_ f: Friend) -> some View {
        let planned = Set(model.savedBookings.compactMap(\.tmdbID))
        let items = Array(model.watchlist.filter { !planned.contains($0.id) }.prefix(5))
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Mono.text)
                                .lineLimit(1)
                            Text(releaseText(item))
                                .font(.caption)
                                .foregroundStyle(Mono.secondary)
                        }
                        Spacer(minLength: 6)
                        Button("Plan") { plan(f, movie: item.movie) }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Mono.inverseText)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Mono.inverse, in: Capsule())
                            .buttonStyle(.plain)
                            .disabled(planning)
                            .accessibilityLabel("Plan \(item.title) with \(f.name)")
                    }
                    .listRowBackground(Mono.card)
                }
            } header: { header("On your Watchlist") }
        }
    }

    private func releaseText(_ item: WatchItem) -> String {
        if item.isOut { return "In cinemas" }
        guard let d = item.releaseDate, let date = ISO8601DateFormatter.dateOnly.date(from: d) else { return "Coming soon" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "d MMM yyyy"
        return "Out " + f.string(from: date)
    }

    // MARK: Actions

    private func plan(_ f: Friend, movie: TMDB.Movie?) {
        planning = true
        Task {
            await model.planNight(with: f.name, movie: movie)
            try? await Task.sleep(for: .milliseconds(250))
            path.append(model.currentID)
            planning = false
        }
    }

    /// Opens a WhatsApp chat with the next movie night's details typed in (or a friendly nudge).
    private func whatsApp(_ f: Friend, phone: String) {
        let text: String
        if let next = f.next {
            let seat = next.seatList.first { next.guest(for: $0).lowercased() == f.name.lowercased() }?.code ?? ""
            text = ["🎬 Movie night! \(next.displayTitle)",
                    next.formatted(next.hasTime ? "EEE d MMM · h:mm a" : "EEE d MMM"),
                    [next.cinema, next.hall.isEmpty ? "" : "Hall \(next.hallNumber)", seat.isEmpty ? "" : "Seat \(seat)"]
                        .filter { !$0.isEmpty }.joined(separator: " · ")]
                .filter { !$0.isEmpty }.joined(separator: "\n")
        } else {
            text = "Movie night soon? 🍿"
        }
        let number = FriendProfileStore.whatsAppNumber(phone)
        let q = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://wa.me/\(number)?text=\(q)") { openURL(url) }
    }

    // MARK: Pieces

    private func summary(_ f: Friend) -> String {
        var parts = [f.nightsText + " together"]
        if let first = f.watched.last { parts.append("since " + first.formatted("MMM yyyy")) }
        if let next = f.next { parts.append("next \(next.countdown.lowercased())") }
        return parts.joined(separator: " · ")
    }

    private func header(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.medium))
            .tracking(2)
            .foregroundStyle(Mono.tertiary)
    }

    private func filmRow(_ b: Booking, upcoming: Bool) -> some View {
        HStack(spacing: 12) {
            PosterThumb(booking: b)
                .frame(width: 40, height: 60)
            VStack(alignment: .leading, spacing: 3) {
                Text(b.displayTitle)
                    .font(.headline)
                    .foregroundStyle(Mono.text)
                    .lineLimit(1)
                Text([b.formatted("EEE d MMM yyyy"), b.cinema].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Mono.secondary)
                    .lineLimit(1)
                if !upcoming, b.rating > 0 { StarRow(rating: b.rating, size: 11) }
                let note = b.diaryNote.split(separator: "\n").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                if !upcoming, !note.isEmpty {
                    Text("“\(note)”")
                        .font(.caption.italic())
                        .foregroundStyle(Mono.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if upcoming {
                Text(b.countdown)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Mono.inverseText)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Mono.inverse, in: Capsule())
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
