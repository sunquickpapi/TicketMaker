import UIKit
import Security

// MARK: - TMDB (The Movie Database) client
//
// This product uses the TMDB API but is not endorsed or certified by TMDB.
// Free for non-commercial use with attribution (see SettingsView → Credits).
// Keys: the app's own key comes from TMDBKey.txt (left out of git, see BundledKey); a key the user
// adds in Settings is kept in the Keychain and is used instead.

enum TMDB {
    static let apiBase = "https://api.themoviedb.org/3"
    static let imageBase = "https://image.tmdb.org/t/p/"

    enum Failure: LocalizedError {
        case noKey, badKey, network(String), notFound
        var errorDescription: String? {
            switch self {
            case .noKey: "Add a TMDB key in Profile → Movie info first."
            case .badKey: "TMDB didn’t accept that key. Check it in Profile → Movie info."
            case .network(let m): "Couldn’t reach TMDB (\(m))."
            case .notFound: "No movie found with that title on TMDB."
            }
        }
    }

    // MARK: Models

    struct Movie: Codable, Identifiable, Hashable {
        let id: Int
        let title: String
        let releaseDate: String?
        let posterPath: String?
        let overview: String?
        var year: String { String((releaseDate ?? "").prefix(4)) }
    }

    struct Details: Decodable {
        struct Genre: Decodable { let name: String }
        struct ReleaseDates: Decodable { let results: [Country] }
        struct Country: Decodable { let iso31661: String; let releaseDates: [Release] }
        struct Release: Decodable { let certification: String }

        let id: Int
        let title: String
        let runtime: Int?
        let genres: [Genre]
        let posterPath: String?
        let releaseDate: String?
        let releaseDates: ReleaseDates?

        /// Malaysian rating if TMDB has it (e.g. "P13"), else the US one (e.g. "PG-13").
        var certification: String {
            let countries = releaseDates?.results ?? []
            for code in ["MY", "US", "SG", "GB"] {
                if let c = countries.first(where: { $0.iso31661 == code })?
                    .releaseDates.map(\.certification).first(where: { !$0.isEmpty }) { return c }
            }
            return ""
        }
    }

    private struct SearchPage: Decodable { let results: [Movie] }

    // MARK: Calls

    static func search(_ title: String, key: String) async throws -> [Movie] {
        let q = title.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let page: SearchPage = try await get("/search/movie", [
            URLQueryItem(name: "query", value: q),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "page", value: "1")
        ], key: key)
        return page.results
    }

    /// Films in Malaysian cinemas now ("now_playing") or soon ("upcoming").
    static func list(_ kind: String, key: String, region: String = "MY", page: Int = 1) async throws -> [Movie] {
        let result: SearchPage = try await get("/movie/\(kind)", [
            URLQueryItem(name: "region", value: region),
            URLQueryItem(name: "language", value: "en-US"),
            URLQueryItem(name: "page", value: String(page))
        ], key: key)
        return result.results
    }

    /// The first two pages (about 40 films), fetched together, without repeats.
    /// If page 2 fails, page 1 is still returned.
    static func fullList(_ kind: String, key: String) async throws -> [Movie] {
        async let first = list(kind, key: key, page: 1)
        async let second = try? list(kind, key: key, page: 2)
        var seen = Set<Int>()
        return (try await first + (await second ?? [])).filter { seen.insert($0.id).inserted }
    }

    static func details(_ id: Int, key: String) async throws -> Details {
        try await get("/movie/\(id)", [
            URLQueryItem(name: "append_to_response", value: "release_dates"),
            URLQueryItem(name: "language", value: "en-US")
        ], key: key)
    }

    /// Cheap call used by Settings → "Test key".
    static func check(key: String) async throws {
        struct Config: Decodable { let images: Images }
        struct Images: Decodable { let secureBaseUrl: String }
        let _: Config = try await get("/configuration", [], key: key)
    }

    static func imageURL(_ path: String?, size: String) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return URL(string: imageBase + size + path)
    }

    static func downloadPoster(_ path: String) async throws -> UIImage {
        guard let url = imageURL(path, size: "w780") else { throw Failure.notFound }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data) else {
            throw Failure.network("poster")
        }
        return image
    }

    /// Accepts either the short v3 "API Key" or the long v4 "API Read Access Token".
    private static func get<T: Decodable>(_ path: String, _ query: [URLQueryItem], key: String) async throws -> T {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw Failure.noKey }
        var comps = URLComponents(string: apiBase + path)!
        var items = query
        let isToken = key.count > 60
        if !isToken { items.append(URLQueryItem(name: "api_key", value: key)) }
        comps.queryItems = items.isEmpty ? nil : items

        var req = URLRequest(url: comps.url!)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if isToken { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        req.timeoutInterval = 15

        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: req) }
        catch { throw Failure.network(error.localizedDescription) }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw Failure.badKey }
        if status == 404 { throw Failure.notFound }
        guard (200..<300).contains(status) else { throw Failure.network("HTTP \(status)") }

        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }
}

// MARK: - The key that comes with the app

/// Read from TMDBKey.txt in the app, so people don't need a key of their own. The file is in
/// .gitignore because the GitHub repository is public; without it the app still builds and
/// asks for a key in Settings.
enum BundledKey {
    static let value: String = {
        guard let url = Bundle.main.url(forResource: "TMDBKey", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return key(in: text)
    }()

    /// The first line that isn't empty or a "#" note.
    static func key(in text: String) -> String {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty && !$0.hasPrefix("#") } ?? ""
    }
}

// MARK: - Keychain for the user's own TMDB key

enum KeyStore {
    private static let service = "my.fvlnzm.TicketMaker"
    private static let account = "tmdb"

    static func read() -> String {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ key: String) {
        SecItemDelete(base as CFDictionary)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

// MARK: - Poster cache on the device

enum PosterStore {
    private static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func file(_ id: Int) -> URL { folder.appendingPathComponent("\(id).jpg") }

    private static let cache = NSCache<NSNumber, UIImage>()

    static func has(_ id: Int) -> Bool { FileManager.default.fileExists(atPath: file(id).path) }

    static func load(_ id: Int?) -> UIImage? {
        guard let id else { return nil }
        if let hit = cache.object(forKey: NSNumber(value: id)) { return hit }
        guard let data = try? Data(contentsOf: file(id)), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: NSNumber(value: id))
        return image
    }

    static func save(_ image: UIImage, id: Int) {
        cache.setObject(image, forKey: NSNumber(value: id))
        if let data = image.jpegData(compressionQuality: 0.88) { try? data.write(to: file(id)) }
    }
}
