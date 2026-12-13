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
            .navigationDestination(for: FriendRoute.self) { route in
                FriendDetailView(id: route.id, path: $path)
            }
            .navigationDestination(for: DiaryRoute.self) { route in
                DiaryEntryView(id: route.id) {
                    model.select(route.id)
                    path.append(route.id)
                }
            }
            .navigationDestination(for: UUID.self) { _ in EditorView().modifier(StandardAppearance()) }
            .modifier(MonoPage(title: "Friends"))
        }
    }

    private func row(_ f: Friend) -> some View {
        HStack(spacing: 14) {
            Monogram(initials: f.initials)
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
    let id: String
    @Binding var path: NavigationPath

    var body: some View {
        Group {
            if let f = model.friend(id) {
                List {
                    Section {
                        VStack(spacing: 8) {
                            Monogram(initials: f.initials, size: 72)
                            Text(f.name)
                                .font(.title2.weight(.heavy))
                                .foregroundStyle(Mono.text)
                            Text(summary(f))
                                .font(.subheadline)
                                .foregroundStyle(Mono.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .listRowBackground(Color.clear)
                    }

                    let upcoming = f.nights.filter { !$0.isPast }.sorted { $0.date < $1.date }
                    if !upcoming.isEmpty {
                        Section {
                            ForEach(upcoming) { b in
                                Button { model.select(b.id); path.append(b.id) } label: { filmRow(b, upcoming: true) }
                                    .buttonStyle(.plain)
                                    .listRowBackground(Mono.card)
                            }
                        } header: { header("Coming up") }
                    }

                    if !f.watched.isEmpty {
                        Section {
                            ForEach(f.watched) { b in
                                Button { path.append(DiaryRoute(id: b.id)) } label: { filmRow(b, upcoming: false) }
                                    .buttonStyle(.plain)
                                    .listRowBackground(Mono.card)
                            }
                        } header: { header("Watched together") }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            } else {
                ContentUnavailableView("No movie nights with this name any more", systemImage: "person.slash")
            }
        }
        .background(Mono.background.ignoresSafeArea())
        .navigationTitle(model.friend(id)?.name ?? "Friend")
        .navigationBarTitleDisplayMode(.inline)
    }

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
