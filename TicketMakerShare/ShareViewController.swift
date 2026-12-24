import UIKit
import SwiftUI
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import UserNotifications

/// "Ticket Maker" in the Share menu: reads a shared screenshot, PDF, link or selected text on the iPhone,
/// shows what it found, and leaves it for the app to add.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let context = extensionContext
        let providers = (context?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let page = SharePage(
            read: { await SharedContent.items(from: providers) },
            finish: { context?.completeRequest(returningItems: nil) },
            cancel: { context?.cancelRequest(withError: CocoaError(.userCancelled)) }
        )
        let host = UIHostingController(rootView: page)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
    }
}

// MARK: - The page

struct SharePage: View {
    let read: () async -> [SharedInbox.Item]
    let finish: () -> Void
    let cancel: () -> Void

    private enum Stage { case reading, found([SharedInbox.Item]), nothing, failed(String) }
    @State private var stage: Stage = .reading

    private let maroon = Color(hex: 0x9C1D33)
    private let cream = Color(hex: 0xF6E5C9)

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Ticket Maker")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                }
        }
        .tint(maroon)
        .task {
            let items = await read()
            stage = items.isEmpty ? .nothing : .found(items)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .reading:
            VStack(spacing: 12) {
                ProgressView()
                Text("Reading your booking…").foregroundStyle(.secondary)
            }
        case .found(let items):
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(items) { ticket($0) }
                    Text("Open Ticket Maker afterwards to see your tickets and add who’s coming.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button { add(items) } label: {
                    Text(items.count == 1 ? "Add to My Tickets" : "Add \(items.count) bookings")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(cream)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(maroon, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        case .nothing:
            ContentUnavailableView("No booking found", systemImage: "ticket",
                                   description: Text("Share a screenshot that shows the movie, date, time and seats. You can also open Ticket Maker and use Paste or Scan."))
        case .failed(let message):
            ContentUnavailableView("Couldn’t add it", systemImage: "exclamationmark.triangle", description: Text(message))
        }
    }

    private func ticket(_ item: SharedInbox.Item) -> some View {
        let s = SharedInbox.summary(item)
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: "ticket.fill").font(.title2)
            VStack(alignment: .leading, spacing: 5) {
                Text(s.title).font(.title3.bold())
                ForEach(s.lines, id: \.self) { Text($0).font(.subheadline).opacity(0.85) }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(cream)
        .padding(18)
        .background(maroon, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    private func add(_ items: [SharedInbox.Item]) {
        do {
            for item in items { try SharedInbox.save(item) }
        } catch {
            stage = .failed(error.localizedDescription)
            return
        }
        // A share button can't open the app itself, so a notification offers it (if they're allowed).
        let content = UNMutableNotificationContent()
        content.title = items.count == 1 ? "🎟️ \(SharedInbox.summary(items[0]).title) is ready" : "🎟️ \(items.count) bookings are ready"
        content.body = "Tap to open your tickets."
        Task {
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "shared-\(UUID().uuidString)", content: content, trigger: nil))
            finish()
        }
    }
}

// MARK: - Reading what was shared

enum SharedContent {
    static func items(from providers: [NSItemProvider]) async -> [SharedInbox.Item] {
        var texts: [String] = []
        for p in providers {
            if let t = await text(from: p), !t.isEmpty { texts.append(t) }
        }
        var found: [SharedInbox.Item] = []
        for t in texts {
            if let item = SharedInbox.read(t), !found.contains(where: { $0.text == item.text && $0.link == item.link }) { found.append(item) }
        }
        // One booking spread over several screenshots.
        if found.isEmpty, texts.count > 1, let item = SharedInbox.read(texts.joined(separator: "\n")) { found = [item] }
        return found
    }

    private static func text(from p: NSItemProvider) async -> String? {
        if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            guard let shot = picture(await load(p, .image)) else { return nil }
            return try? await TextRecognizer.text(from: shot)
        }
        if p.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
            return await pdfText(await load(p, .pdf))
        }
        for type in [UTType.html, .plainText, .url] where p.hasItemConformingToTypeIdentifier(type.identifier) {
            if let t = string(await load(p, type)), !t.isEmpty { return t }
        }
        return nil
    }

    private static func load(_ p: NSItemProvider, _ type: UTType) async -> Any? {
        await withCheckedContinuation { done in
            p.loadItem(forTypeIdentifier: type.identifier, options: nil) { item, _ in done.resume(returning: item) }
        }
    }

    private static func string(_ item: Any?) -> String? {
        switch item {
        case let s as String: return s
        case let a as NSAttributedString: return a.string
        case let d as Data: return String(data: d, encoding: .utf8)
        case let u as URL:
            if u.isFileURL { return try? String(contentsOf: u, encoding: .utf8) }
            return u.absoluteString
        default: return nil
        }
    }

    /// Apps hand over a picture as a file, as data or as an image. Big photos are made smaller first,
    /// because a share button gets little memory.
    private static func picture(_ item: Any?) -> UIImage? {
        let source: CGImageSource?
        switch item {
        case let i as UIImage: return i
        case let u as URL: source = CGImageSourceCreateWithURL(u as CFURL, nil)
        case let d as Data: source = CGImageSourceCreateWithData(d as CFData, nil)
        default: return nil
        }
        guard let source else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 3200]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    /// The PDF's own text, or its first two pages read as pictures when it has none.
    private static func pdfText(_ item: Any?) async -> String? {
        let pdf: PDFDocument?
        switch item {
        case let u as URL: pdf = PDFDocument(url: u)
        case let d as Data: pdf = PDFDocument(data: d)
        default: pdf = nil
        }
        guard let pdf else { return nil }
        if let t = pdf.string, t.trimmingCharacters(in: .whitespacesAndNewlines).count > 40 { return t }
        var pages: [String] = []
        for i in 0..<min(2, pdf.pageCount) {
            guard let page = pdf.page(at: i) else { continue }
            let shot = page.thumbnail(of: CGSize(width: 1600, height: 2400), for: .mediaBox)
            if let t = try? await TextRecognizer.text(from: shot) { pages.append(t) }
        }
        return pages.joined(separator: "\n")
    }
}
