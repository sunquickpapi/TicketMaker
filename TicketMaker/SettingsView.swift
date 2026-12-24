import UIKit
import SwiftUI

/// Profile: you and your movie life, then the settings, one row per area.
/// Opened from the editor it is only the settings.
struct SettingsView: View {
    /// True on the Profile tab; false when opened from the editor (keeps the Back button).
    var isRoot = true
    @Environment(AppModel.self) private var model
    @State private var showRecap = false

    var body: some View {
        List {
            Section {
                YouCard()
                if isRoot { ProfileStats() }
            }
            .listRowBackground(Mono.card)
            .listRowSeparator(.hidden)

            if isRoot {
                Section {
                    Button { showRecap = true } label: {
                        SettingsRow(icon: "sparkles", title: "Your \(String(yearStats.year)) recap", value: yearStats.filmsText)
                    }
                    .disabled(yearStats.films.isEmpty)
                }
                .listRowBackground(Mono.card)
            }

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
            } header: {
                if isRoot { settingsHeader("Settings") }
            }
            .listRowBackground(Mono.card)

            Section {
                NavigationLink { SavedCinemasPage() } label: {
                    SettingsRow(icon: "mappin.and.ellipse", title: "Saved cinemas",
                                value: CinemaPlaces.count == 0 ? "None" : "\(CinemaPlaces.count)")
                }
                NavigationLink { BackupPage() } label: {
                    SettingsRow(icon: "externaldrive", title: "Back up & restore",
                                value: !model.autoBackup.isOn ? "Manual" : model.autoBackup.problem.isEmpty ? "Automatic" : "Check folder")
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
        .modifier(MonoPage(title: isRoot ? "Profile" : "Settings", isRoot: isRoot))
        .contentMargins(.bottom, isRoot ? 24 : 0, for: .scrollContent)      // clear of the raised Create button
        .sheet(isPresented: $showRecap) { RecapView(stats: yearStats, owner: model.settings.hostName) }
    }

    private var yearStats: DiaryStats { DiaryStats(watched: model.watchedNights, me: model.settings.hostName) }

    private func settingsHeader(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.medium))
            .tracking(2)
            .foregroundStyle(Mono.tertiary)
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

/// Everything you've watched, in three numbers.
struct ProfileStats: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let nights = model.watchedNights
        let minutes = nights.compactMap(\.runtime).reduce(0, +)
        HStack(spacing: 8) {
            tile("\(nights.count)", nights.count == 1 ? "movie night" : "movie nights")
            tile("\(minutes / 60)h", "in the cinema")
            tile("\(model.friends.count)", model.friends.count == 1 ? "friend" : "friends")
        }
        .padding(.bottom, 8)
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.weight(.heavy)).foregroundStyle(Mono.text)
            Text(label).font(.caption).foregroundStyle(Mono.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Mono.cardRaised, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// Your emoji or initials in a circle.
struct MyAvatar: View {
    @Environment(AppModel.self) private var model
    var size: CGFloat = 56

    var body: some View {
        let e = model.settings.myEmoji
        if e.isEmpty {
            Monogram(initials: initials, size: size)
        } else {
            Text(e).font(.system(size: size * 0.54))
                .frame(width: size, height: size)
                .background(Mono.background, in: Circle())
                .overlay(Circle().strokeBorder(Mono.hairline, lineWidth: 1))
        }
    }

    private var initials: String {
        let parts = model.settings.hostName.split(separator: " ").prefix(2)
        let s = parts.compactMap(\.first).map(String.init).joined().uppercased()
        return s.isEmpty ? "?" : s
    }
}

/// The user at the top of Profile: avatar (emoji or initials) and the name used as host.
struct YouCard: View {
    @Environment(AppModel.self) private var model
    @State private var editingEmoji = false
    @State private var emoji = ""

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 14) {
            Button { emoji = model.settings.myEmoji; editingEmoji = true } label: { MyAvatar(size: 56) }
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
}
