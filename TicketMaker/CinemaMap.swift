import SwiftUI
import MapKit

// MARK: - Cinema locations
//
// The Movie night page shows where the cinema is, with Directions in Waze, Google Maps or
// Apple Maps. Each cinema is found once with Apple's map search (free, no key) and saved
// in cinemas.json, so later bookings at the same cinema open instantly and work offline.

struct CinemaPlace: Codable, Equatable {
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

struct SavedCinema: Identifiable {
    let key: String
    let place: CinemaPlace
    var id: String { key }
}

@MainActor
enum CinemaPlaces {
    private static var cache: [String: CinemaPlace] = load()

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("cinemas.json")
    }

    private static func load() -> [String: CinemaPlace] {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode([String: CinemaPlace].self, from: data) else { return [:] }
        return saved
    }

    private static func save() {
        if let data = try? JSONEncoder().encode(cache) { try? data.write(to: fileURL, options: .atomic) }
    }

    /// What to search for: chain (when known), cinema and city, e.g. "GSC Queensbay Mall Penang".
    static func query(for b: Booking) -> String {
        let text = [b.cinema, b.place].joined(separator: " ")
        let chains = ["GSC", "TGV", "MBO", "LFS", "dadi", "mmCineplexes"]
        let hasChain = chains.contains { text.range(of: $0, options: .caseInsensitive) != nil }
        let chain = !hasChain && b.importedFrom.hasPrefix("GSC") ? "GSC" : ""
        return [chain, b.cinema, b.place]
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func key(_ query: String) -> String { query.lowercased().filter { $0.isLetter || $0.isNumber } }

    static func cached(for b: Booking) -> CinemaPlace? { cache[key(query(for: b))] }

    /// Saved location, or a new search (cinemas first, then any place) saved for next time.
    static func find(for b: Booking) async -> CinemaPlace? {
        let q = query(for: b)
        guard !q.isEmpty else { return nil }
        if let hit = cache[key(q)] { return hit }
        var found = await search(q, cinemasOnly: true)
        if found == nil { found = await search(q, cinemasOnly: false) }
        if let found {
            cache[key(q)] = found
            save()
        }
        return found
    }

    // For Settings → Saved cinemas and Back up & restore.
    static var count: Int { cache.count }
    static var all: [String: CinemaPlace] { cache }
    static var saved: [SavedCinema] {
        cache.map { SavedCinema(key: $0.key, place: $0.value) }
            .sorted { $0.place.name.localizedCaseInsensitiveCompare($1.place.name) == .orderedAscending }
    }
    static func forget(key: String) { cache[key] = nil; save() }
    static func replaceAll(_ places: [String: CinemaPlace]) { cache = places; save() }

    /// Forget a wrong result so the next look-up searches again.
    static func forget(for b: Booking) {
        cache[key(query(for: b))] = nil
        save()
    }

    private static func search(_ q: String, cinemasOnly: Bool) async -> CinemaPlace? {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = q
        request.resultTypes = .pointOfInterest
        if cinemasOnly { request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.movieTheater]) }
        // Lean towards Malaysia without ruling anywhere else out.
        request.region = MKCoordinateRegion(center: .init(latitude: 4.2, longitude: 109.5),
                                            span: .init(latitudeDelta: 12, longitudeDelta: 18))
        guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
        let c = item.placemark.coordinate
        return CinemaPlace(name: item.name ?? q,
                           address: item.placemark.title ?? "",
                           latitude: c.latitude, longitude: c.longitude)
    }
}

// MARK: - Map card

struct CinemaMapCard: View {
    let booking: Booking
    @Environment(\.openURL) private var openURL
    @State private var place: CinemaPlace?
    @State private var searching = false
    @State private var notFound = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let place {
                Map(initialPosition: .region(MKCoordinateRegion(center: place.coordinate,
                                                                latitudinalMeters: 900, longitudinalMeters: 900)),
                    interactionModes: []) {
                    Marker(place.name, systemImage: "popcorn.fill", coordinate: place.coordinate)
                        .tint(.black)
                }
                .id("\(place.latitude),\(place.longitude)")
                .frame(height: 160)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Mono.hairline, lineWidth: 1))
                .onTapGesture { open(.apple, place) }
                .accessibilityLabel("Map showing \(place.name)")

                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Mono.text)
                    if !place.address.isEmpty {
                        Text(place.address)
                            .font(.caption)
                            .foregroundStyle(Mono.secondary)
                            .lineLimit(2)
                    }
                }

                HStack(spacing: 8) {
                    directionsButton("Waze", .waze, place)
                    directionsButton("Google Maps", .google, place)
                    directionsButton("Maps", .apple, place)
                }

                Button("Wrong place? Search again") {
                    CinemaPlaces.forget(for: booking)
                    self.place = nil
                    Task { await look() }
                }
                .font(.caption)
                .foregroundStyle(Mono.tertiary)
                .buttonStyle(.plain)
            } else if searching {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Finding the cinema…").font(.subheadline).foregroundStyle(Mono.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 60)
            } else if notFound {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Couldn’t find “\(CinemaPlaces.query(for: booking))” on the map.")
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                    HStack(spacing: 8) {
                        outline("Search in Google Maps") { openSearch() }
                        outline("Try again") { Task { await look() } }
                    }
                }
            }
        }
        .task(id: CinemaPlaces.query(for: booking)) { await look() }
    }

    private func look() async {
        guard !CinemaPlaces.query(for: booking).isEmpty else { return }
        if let hit = CinemaPlaces.cached(for: booking) { place = hit; return }
        searching = true; notFound = false
        place = await CinemaPlaces.find(for: booking)
        searching = false
        notFound = place == nil
    }

    // MARK: Directions

    private enum App { case waze, google, apple }

    private func directionsButton(_ title: String, _ app: App, _ p: CinemaPlace) -> some View {
        outline(title) { open(app, p) }
            .accessibilityLabel("Directions in \(title == "Maps" ? "Apple Maps" : title)")
    }

    private func outline(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.bold))
                .foregroundStyle(Mono.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 40)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Mono.strongLine, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Universal links: they open the app when it's installed, the website when it isn't.
    private func open(_ app: App, _ p: CinemaPlace) {
        let ll = "\(p.latitude),\(p.longitude)"
        let name = p.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let link: String
        switch app {
        case .waze:   link = "https://waze.com/ul?ll=\(ll)&navigate=yes"
        case .google: link = "https://www.google.com/maps/dir/?api=1&destination=\(ll)"
        case .apple:  link = "https://maps.apple.com/?daddr=\(ll)&q=\(name)&dirflg=d"
        }
        if let url = URL(string: link) { openURL(url) }
    }

    private func openSearch() {
        let q = CinemaPlaces.query(for: booking).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://www.google.com/maps/search/?api=1&query=\(q)") { openURL(url) }
    }
}
