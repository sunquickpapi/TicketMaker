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
        case noLink, notGSC, download, noDetails, locked

        var errorDescription: String? {
            switch self {
            case .noLink: "There’s no cinema booking in that. It reads GSC, TGV, Mega Cineplex and MBO booking emails, or a GSC “print your ticket” link."
            case .notGSC: "That link isn’t a GSC ticket page."
            case .download: "Couldn’t open the GSC ticket page. Check your internet connection and try again."
            case .noDetails: "The GSC ticket page didn’t have any booking details. The link may have expired."
            case .locked: "Unlock your iPhone once, then run this again."
            }
        }

        var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: errorDescription ?? "Import failed.") }
    }

    static func isGSC(_ url: URL) -> Bool { GSCLink.isGSC(url) }
    static func link(in text: String) -> URL? { GSCLink.find(in: text) }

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

/// "Import Cinema Ticket": for a Shortcuts automation on incoming email, or a copied GSC link.
/// The automation can hand over every email in the account: bookings from any cinema are added and
/// announced with a notification, everything else is ignored without a word. Doesn't open the app.
/// The type keeps its first name, so automations made when it only read GSC emails still work.
struct ImportGSCTicketIntent: AppIntent {
    static var title: LocalizedStringResource = "Import Cinema Ticket"
    static var description = IntentDescription("Reads booking emails from GSC, TGV, Mega Cineplex, MBO and other cinemas and adds the movie nights to My Tickets. Other emails are ignored.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Emails or links", description: "The email(s) from the automation, as HTML, or text with a booking or a GSC ticket link.")
    var texts: [String]

    static var parameterSummary: some ParameterSummary {
        Summary("Import cinema tickets from \(\.$texts)")
    }

    /// Returns what was added, or an empty text when there was no booking.
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        // Every distinct booking across all the emails: a GSC link, or the details themselves.
        var links: [URL] = []
        var emails: [CinemaEmail.Found] = []
        for t in texts {
            if let url = GSCTicket.link(in: t) {
                if !links.contains(url) { links.append(url) }
            } else if let found = CinemaEmail.read(t), !emails.contains(where: { $0.text == found.text }) {
                emails.append(found)
            }
        }

        var failure: Error?
        var imported: [(Booking, isNew: Bool)] = []
        // One bad ticket doesn't stop the others.
        for url in links {
            do { imported.append(try await AppModel.shared.importGSCTicket(from: url)) } catch { failure = error }
        }
        for email in emails {
            do { imported.append(try await AppModel.shared.importEmail(email)) } catch { failure = error }
        }

        var lines: [String] = []
        for (b, isNew) in imported {
            let when = b.formatted(b.hasTime ? "EEE d MMM, h:mm a" : "EEE d MMM")
            lines.append("\(b.displayTitle) · \(when)")
            await Reminders.announceImport(b, when: when, isNew: isNew)
        }
        if let failure { throw failure }        // a real booking that couldn't be added: Shortcuts shows why
        return .result(value: lines.joined(separator: "\n"))
    }
}

struct TicketMakerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ImportGSCTicketIntent(),
            phrases: ["Import a cinema ticket in \(.applicationName)", "Import a GSC ticket in \(.applicationName)"],
            shortTitle: "Import Cinema Ticket",
            systemImageName: "ticket"
        )
    }
}
