import Foundation

/// Finds GSC's "print your ticket" link. Shared by the app and its Share button.
enum GSCLink {
    /// Only GSC's own site, over HTTPS.
    static func isGSC(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "gsc.com.my" || host.hasSuffix(".gsc.com.my")
    }

    /// The SelfPrint ticket link inside any text: a copied link, an email body, or a list of URLs.
    /// Also finds it inside an email's HTML (href="…"), or percent-encoded inside a redirect link.
    static func find(in text: String) -> URL? {
        for candidate in [text, text.removingPercentEncoding ?? ""] where !candidate.isEmpty {
            guard let m = Rx.groups("https?://[a-z0-9.-]*gsc\\.com\\.my/ETicket[^\\s\"'<>&]*(?:&amp;[^\\s\"'<>&]*)*", in: candidate) else { continue }
            var raw = m[0].replacingOccurrences(of: "&amp;", with: "&")
            if raw.lowercased().hasPrefix("http://") { raw = "https://" + raw.dropFirst("http://".count) }
            if let url = URL(string: raw), isGSC(url) { return url }
        }
        return nil
    }
}
