import Foundation
import AppIntents

// MARK: - GSC SelfPrint e-ticket
//
// The "GSC e-Payment Ticketing : Ticket Purchase Status" email has no booking details, only a
// "Click here to print your ticket" link to epayment.gsc.com.my/ETicketWs/Ticket.cshtml?value=….
// That page needs no sign-in and lists each field as  Label<br><b>Value</b>.
// We download it and turn it into "Label: value" lines that ReceiptParser already reads.

enum GSCTicket {
    enum ImportError: Error, LocalizedError, CustomLocalizedStringResourceConvertible {
        case noLink, notGSC, download, noDetails

        var errorDescription: String? {
            switch self {
            case .noLink: "There’s no GSC ticket link in that. Copy the “Click here to print your ticket” link from the GSC email."
            case .notGSC: "That link isn’t a GSC ticket page."
            case .download: "Couldn’t open the GSC ticket page. Check your internet connection and try again."
            case .noDetails: "The GSC ticket page didn’t have any booking details. The link may have expired."
            }
        }

        var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: errorDescription ?? "Import failed.") }
    }

    /// Only GSC's own site, over HTTPS.
    static func isGSC(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "gsc.com.my" || host.hasSuffix(".gsc.com.my")
    }

    /// The SelfPrint ticket link inside any text: a copied link, an email body, or a list of URLs.
    /// Also finds it inside an email's HTML (href="…"), or percent-encoded inside a redirect link.
    static func link(in text: String) -> URL? {
        for candidate in [text, text.removingPercentEncoding ?? ""] where !candidate.isEmpty {
            guard let m = Rx.groups("https?://[a-z0-9.-]*gsc\\.com\\.my/ETicket[^\\s\"'<>&]*(?:&amp;[^\\s\"'<>&]*)*", in: candidate) else { continue }
            var raw = m[0].replacingOccurrences(of: "&amp;", with: "&")
            if raw.lowercased().hasPrefix("http://") { raw = "https://" + raw.dropFirst("http://".count) }
            if let url = URL(string: raw), isGSC(url) { return url }
        }
        return nil
    }

    /// Downloads the ticket page and returns it as receipt text.
    static func receiptText(from url: URL) async throws -> String {
        guard isGSC(url) else { throw ImportError.notGSC }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        let data: Data
        do {
            let (d, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ImportError.download }
            data = d
        } catch let e as ImportError {
            throw e
        } catch {
            throw ImportError.download
        }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let text = receiptText(fromHTML: html)
        guard !text.isEmpty else { throw ImportError.noDetails }
        return text
    }

    /// "Cinema Name<br><b>Penang - Queensbay Mall</b>" … → "Cinema: Penang - Queensbay Mall" …
    static func receiptText(fromHTML html: String) -> String {
        var fields: [String: String] = [:]
        for m in Rx.all("<p[^>]*>\\s*([^<]{2,40}?)\\s*<br\\s*/?>\\s*<b[^>]*>([\\s\\S]*?)</b>", in: html) {
            let key = clean(m[1]).lowercased()
            if fields[key] == nil { fields[key] = clean(m[2]) }
        }
        let wanted: [(String, String)] = [
            ("movie name", "Movie"),
            ("cinema name", "Cinema"),
            ("hall name", "Hall"),
            ("movie date", "Date"),
            ("movie time", "Time"),      // "2:30 AM (18 Dec 2026)" — the date in brackets is the real one
            ("seat no.", "Seats"),
            ("ticket type", "Ticket Type")
        ]
        var lines = wanted.compactMap { key, label -> String? in
            guard let value = fields[key], !value.isEmpty else { return nil }
            return "\(label): \(value)"
        }
        if let c = Rx.groups("CONFIRMATION\\s*ID\\s*:?\\s*([A-Za-z0-9-]+)", in: html) {
            lines.append("Booking ID: \(c[1])")
        }
        return lines.joined(separator: "\n")
    }

    /// Tags out, common entities decoded, spaces collapsed.
    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (entity, char) in [("&nbsp;", " "), ("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">")] {
            t = t.replacingOccurrences(of: entity, with: char)
        }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Shortcuts action

/// "Import GSC Ticket": for a Shortcuts automation on the GSC email (Get URLs from Input → this),
/// or a shared/copied link. Adds the movie night to My Tickets without opening the app.
struct ImportGSCTicketIntent: AppIntent {
    static var title: LocalizedStringResource = "Import GSC Ticket"
    static var description = IntentDescription("Reads a GSC booking email or its “print your ticket” link and adds the movie night to My Tickets.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Email or link", description: "The GSC “Ticket Purchase Status” email’s link, or text containing it.")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Import GSC ticket from \(\.$text)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let url = GSCTicket.link(in: text) else { throw GSCTicket.ImportError.noLink }
        let (b, isNew) = try await AppModel.shared.importGSCTicket(from: url)
        let when = b.formatted(b.hasTime ? "EEE d MMM, h:mm a" : "EEE d MMM")
        return .result(dialog: isNew
            ? "Added \(b.displayTitle) · \(when) to My Tickets."
            : "\(b.displayTitle) · \(when) is already in My Tickets.")
    }
}

struct TicketMakerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ImportGSCTicketIntent(),
            phrases: ["Import a GSC ticket in \(.applicationName)"],
            shortTitle: "Import GSC Ticket",
            systemImageName: "ticket"
        )
    }
}
