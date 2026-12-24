import Foundation

// MARK: - From the Share button to the app
//
// The Share button (the TicketMakerShare target) can't open the app or touch its bookings. It leaves
// what it read in a folder both can use (an App Group), and the app adds it the next time it opens.

enum SharedInbox {
    static let group = "group.my.fvlnzm.TicketMaker"

    struct Item: Codable, Equatable, Identifiable {
        var id = UUID()
        var text = ""            // receipt text for ReceiptParser
        var source: String       // "Shared receipt", "TGV email", …
        var link = ""            // a GSC ticket page, which the app downloads
        var addedAt = Date()
        var tries = 0
    }

    enum Failure: LocalizedError {
        case noFolder
        var errorDescription: String? { "Ticket Maker couldn’t save this. Open the app and use Paste, Screenshot or Scan instead." }
    }

    private static var folder: URL? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        let dir = base.appendingPathComponent("Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func file(_ item: Item) -> URL? { folder?.appendingPathComponent(item.id.uuidString + ".json") }

    /// Adds an item, or replaces it after a failed try.
    static func save(_ item: Item) throws {
        guard let file = file(item) else { throw Failure.noFolder }
        try JSONEncoder().encode(item).write(to: file, options: .atomic)
    }

    static func remove(_ item: Item) {
        if let file = file(item) { try? FileManager.default.removeItem(at: file) }
    }

    /// Everything waiting, oldest first.
    static func waiting() -> [Item] {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Item.self, from: Data(contentsOf: $0)) }
            .sorted { $0.addedAt < $1.addedAt }
    }

    /// A booking in this text, or nil when it doesn't look like one.
    static func read(_ text: String) -> Item? {
        if let url = GSCLink.find(in: text) { return Item(source: "GSC e-ticket", link: url.absoluteString) }
        if let found = CinemaEmail.read(text) { return Item(text: found.text, source: found.source == "cinema email" ? "Shared receipt" : found.source) }
        let p = ReceiptParser.parse(text)
        guard p.title != nil, p.day != nil, p.time != nil || !p.seats.isEmpty else { return nil }
        return Item(text: text, source: "Shared receipt")
    }

    /// What to show before adding: film, day and time, cinema, seats.
    static func summary(_ item: Item) -> (title: String, lines: [String]) {
        guard item.link.isEmpty else { return ("GSC e-ticket", ["The details are read when you open Ticket Maker."]) }
        let p = ReceiptParser.parse(item.text)
        var lines: [String] = []
        if var c = p.day {
            c.hour = p.time?.hour ?? 12
            c.minute = p.time?.minute ?? 0
            if let date = Calendar(identifier: .gregorian).date(from: c) {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = p.time == nil ? "EEE d MMM yyyy" : "EEE d MMM yyyy · h:mm a"
                lines.append(f.string(from: date))
            }
        }
        let place = [p.cinema, p.place].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        if !place.isEmpty { lines.append(place) }
        if !p.seats.isEmpty { lines.append((p.seats.count == 1 ? "Seat " : "Seats ") + p.seats.joined(separator: ", ")) }
        return (p.title ?? "Movie night", lines)
    }
}
