import Foundation

// MARK: - Bookings on disk
//
// bookings.json holds every ticket the user has made, so it is never overwritten by accident:
//  • one damaged booking is skipped, the others still load;
//  • a damaged file is set aside (bookings.damaged.json) and the last good copy is used;
//  • a file that exists but can't be read right now (iPhone not unlocked since a restart)
//    is reported as `.locked`, and the app then doesn't save until it could be read.

enum BookingStore {
    enum Loaded {
        case bookings([Booking])
        case none            // nothing saved yet
        case locked          // the file is there but can't be read at the moment
    }

    static var defaultURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("bookings.json")
    }

    private static func sibling(_ url: URL, _ name: String) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(name)
    }

    static func load(from url: URL = defaultURL) -> Loaded {
        let backup = sibling(url, "bookings.backup.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            if let data = try? Data(contentsOf: backup), let list = decode(data) { return .bookings(list) }
            return .none
        }
        guard let data = try? Data(contentsOf: url) else { return .locked }
        if let list = decode(data) {
            if !list.isEmpty { try? data.write(to: backup, options: .atomic) }   // last good copy
            return .bookings(list)
        }
        let damaged = sibling(url, "bookings.damaged.json")
        try? FileManager.default.removeItem(at: damaged)
        try? FileManager.default.moveItem(at: url, to: damaged)
        if let old = try? Data(contentsOf: backup), let list = decode(old) { return .bookings(list) }
        return .none
    }

    @discardableResult
    static func save(_ list: [Booking], to url: URL = defaultURL) -> Bool {
        guard let data = try? JSONEncoder().encode(list) else { return false }
        do { try data.write(to: url, options: .atomic); return true } catch { return false }
    }

    /// Reads the list entry by entry; nil when the file isn't a list at all.
    static func decode(_ data: Data) -> [Booking]? {
        struct Entry: Decodable {
            let booking: Booking?
            init(from decoder: Decoder) throws { booking = try? Booking(from: decoder) }
        }
        return (try? JSONDecoder().decode([Entry].self, from: data))?.compactMap(\.booking)
    }
}
