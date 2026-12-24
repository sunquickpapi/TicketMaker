import Foundation

// MARK: - Automatic backups
//
// The user picks a folder once (iCloud Drive works without a paid developer account, because it goes
// through the Files picker). Each backup is a new dated file, so a bad day never replaces a good copy;
// only this app's own automatic files are ever removed, the oldest first.

nonisolated enum AutoBackup {
    static let keep = 7
    static let prefix = "Ticket Maker Auto Backup "

    struct State: Codable, Equatable, Sendable {
        var bookmark = Data()          // lasting access to the folder
        var folder = ""                // its name, to show
        var lastBackup: Date?
        var lastCheck: Date?           // last time it ran, also when nothing had changed
        var fingerprint = ""           // of what was backed up last
        var problem = ""

        var isOn: Bool { !bookmark.isEmpty }

        /// Once a day; after a problem, every time.
        func isDue(_ now: Date = Date()) -> Bool {
            guard problem.isEmpty, let lastCheck else { return true }
            return abs(now.timeIntervalSince(lastCheck)) >= 24 * 3600
        }

        private static let key = "autoBackup"
        static func load() -> State {
            UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
        }
        func save() {
            if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
        }
    }

    /// Writes a backup if anything changed since the last one, and returns the new state.
    static func run(_ state: State, fingerprint: String, force: Bool, now: Date = Date(), data: () throws -> Data) -> State {
        var s = state
        do {
            var stale = false
            let folder = try URL(resolvingBookmarkData: state.bookmark, bookmarkDataIsStale: &stale)
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            if stale, let fresh = try? folder.bookmarkData() { s.bookmark = fresh }
            s.folder = folder.lastPathComponent
            if force || fingerprint != state.fingerprint || state.lastBackup == nil {
                try write(try data(), into: folder, on: now)
                s.lastBackup = now
                s.fingerprint = fingerprint
                prune(folder)
            }
            s.lastCheck = now
            s.problem = ""
        } catch {
            s.problem = "Couldn’t save to “\(state.folder)”. Check the folder still exists, or choose another one."
        }
        return s
    }

    /// One file per day: a second backup on the same day replaces the first.
    static func write(_ data: Data, into folder: URL, on day: Date) throws {
        let file = folder.appendingPathComponent(name(day))
        var coordination: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: &coordination) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let error = failure ?? coordination { throw error }
    }

    static func prune(_ folder: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        // Dates are written year first, so the names sort by age.
        let mine = names.filter { $0.hasPrefix(prefix) && $0.hasSuffix(".json") }.sorted()
        for old in mine.dropLast(keep) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(old)) }
    }

    static func name(_ day: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return prefix + f.string(from: day) + ".json"
    }

    /// FNV-1a: only to notice a change, not for security.
    static func hash(_ data: Data) -> String {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in data { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
        return String(h, radix: 16)
    }
}
