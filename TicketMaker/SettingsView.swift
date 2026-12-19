import UIKit
import SwiftUI

/// Settings: a short main page — "You", then one row per area, each opening its own page.
struct SettingsView: View {
    /// True on the Settings tab; false when opened from the editor (keeps the Back button).
    var isRoot = true
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section { YouCard() }
                .listRowBackground(Mono.card)

            Section {
                NavigationLink { TicketDefaultsPage() } label: {
                    SettingsRow(icon: "ticket", title: "Ticket defaults", value: defaultsSummary)
                }
                NavigationLink { RemindersPage() } label: {
                    SettingsRow(icon: "bell", title: "Reminders", value: remindersSummary)
                }
                NavigationLink { TMDBPage() } label: {
                    SettingsRow(icon: "film", title: "Movie info (TMDB)",
                                value: model.hasTMDBKey ? "Connected" : "Set up",
                                valueIcon: model.hasTMDBKey ? "checkmark.circle.fill" : nil)
                }
            }
            .listRowBackground(Mono.card)

            Section {
                NavigationLink { SavedCinemasPage() } label: {
                    SettingsRow(icon: "mappin.and.ellipse", title: "Saved cinemas",
                                value: CinemaPlaces.count == 0 ? "None" : "\(CinemaPlaces.count)")
                }
                NavigationLink { BackupPage() } label: {
                    SettingsRow(icon: "externaldrive", title: "Back up & restore", value: "")
                }
            }
            .listRowBackground(Mono.card)

            Section {
                NavigationLink { AboutPage() } label: {
                    SettingsRow(icon: "info.circle", title: "About", value: "v\(AboutPage.version)")
                }
            }
            .listRowBackground(Mono.card)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Mono.background.ignoresSafeArea())
        .modifier(MonoPage(title: "Settings", isRoot: isRoot))
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
    }

    private var defaultsSummary: String {
        let s = model.settings
        // Classic and Film Festival show their theme; the others their palette.
        let colour = s.defaultStyle.usesTheme ? s.defaultTheme.label
                   : s.defaultStyle.palette(s.defaultPalette(for: s.defaultStyle)).name
        return "\(s.defaultStyle.name) · \(colour)"
    }

    private var remindersSummary: String {
        let s = model.settings
        guard s.remindersOn else { return "Off" }
        let on = [s.remindDayBefore, s.remindHourBefore, s.remindRate, s.remindRelease, s.remindAnniversary].filter { $0 }.count
        return on == 5 ? "All on" : "\(on) of 5"
    }
}

// MARK: - Pieces shared by the Settings pages

/// One row: a small icon tile, a title and its current value on the right.
struct SettingsRow: View {
    let icon: String
    let title: String
    var value: String = ""
    var valueIcon: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Mono.inverseText)
                .frame(width: 30, height: 30)
                .background(Mono.inverse, in: RoundedRectangle(cornerRadius: 8))
            Text(title)
                .foregroundStyle(Mono.text)
            Spacer(minLength: 8)
            if let valueIcon {
                Image(systemName: valueIcon)
                    .font(.footnote)
                    .foregroundStyle(.green)
            }
            if !value.isEmpty {
                Text(value)
                    .foregroundStyle(Mono.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

/// The user at the top of Settings: avatar (emoji or initials) and the name used as host.
struct YouCard: View {
    @Environment(AppModel.self) private var model
    @State private var editingEmoji = false
    @State private var emoji = ""

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 14) {
            Button { emoji = model.settings.myEmoji; editingEmoji = true } label: { avatar }
                .buttonStyle(.plain)
                .accessibilityLabel("Change your emoji")
            VStack(alignment: .leading, spacing: 2) {
                TextField("Your name", text: $model.settings.hostName)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Mono.text)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                Text("Host on new tickets · shown as “You”")
                    .font(.caption)
                    .foregroundStyle(Mono.secondary)
            }
        }
        .padding(.vertical, 6)
        .alert("Your emoji", isPresented: $editingEmoji) {
            TextField("e.g. 🍿", text: $emoji)
            Button("Save") { model.settings.myEmoji = String(emoji.trimmingCharacters(in: .whitespaces).suffix(1)) }
            if !model.settings.myEmoji.isEmpty {
                Button("Use initials", role: .destructive) { model.settings.myEmoji = "" }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Shown instead of your initials.")
        }
    }

    private var avatar: some View {
        let e = model.settings.myEmoji
        return Group {
            if e.isEmpty {
                Monogram(initials: initials, size: 56)
            } else {
                Text(e).font(.system(size: 30))
                    .frame(width: 56, height: 56)
                    .background(Mono.background, in: Circle())
                    .overlay(Circle().strokeBorder(Mono.hairline, lineWidth: 1))
            }
        }
    }

    private var initials: String {
        let parts = model.settings.hostName.split(separator: " ").prefix(2)
        let s = parts.compactMap(\.first).map(String.init).joined().uppercased()
        return s.isEmpty ? "?" : s
    }
}
