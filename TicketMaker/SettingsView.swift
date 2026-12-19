import UIKit
import SwiftUI

/// Settings: new-ticket defaults, reminders, TMDB key, credits.
struct SettingsView: View {
    /// True on the Settings tab; false when opened from the editor (keeps the Back button).
    var isRoot = true
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var notificationsDenied = false
    @State private var draft = ""
    @State private var reveal = false
    @State private var checking = false
    @State private var result: (ok: Bool, text: String)?

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                LabeledContent("Your name") {
                    TextField("Host name", text: $model.settings.hostName)
                        .multilineTextAlignment(.trailing)
                }
                Picker("Style", selection: $model.settings.defaultStyle) {
                    ForEach(TicketStyle.allCases) { Text($0.name).tag($0) }
                }
                Picker("Colour", selection: $model.settings.defaultTheme) {
                    ForEach(TicketTheme.allCases) { Text($0.label).tag($0) }
                }
                Picker("Language", selection: $model.settings.defaultLang) {
                    ForEach(TicketLang.allCases) { Text($0.label).tag($0) }
                }
            } header: {
                Text("New tickets")
            } footer: {
                Text("Used whenever you start a new ticket. Your name is filled in as the host, so tickets say “Invited by” you. You can change the host for each booking in the “Who’s coming?” pop-up.")
            }

            Section {
                Toggle("Remind me before the show", isOn: Binding(
                    get: { model.settings.remindersOn },
                    set: { on in Task { await setReminders(on) } }
                ))
                .tint(.green)
                if model.settings.remindersOn {
                    Toggle("The day before", isOn: $model.settings.remindDayBefore).tint(.green)
                    Toggle("1 hour before", isOn: $model.settings.remindHourBefore).tint(.green)
                    Toggle("Release day (Watchlist)", isOn: $model.settings.remindRelease).tint(.green)
                    Toggle("After the film: “How was it?”", isOn: $model.settings.remindRate).tint(.green)
                    Toggle("Movie-night anniversaries", isOn: $model.settings.remindAnniversary).tint(.green)
                }
                if notificationsDenied {
                    Button("Notifications are off for Ticket Maker — open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .font(.footnote)
                }
            } header: {
                Text("Reminders")
            } footer: {
                Text("Reminders are scheduled on this iPhone for every upcoming ticket, 30 minutes after each film to rate it, and at 9 am on release day for Coming Soon films on your Watchlist. No account or internet needed.")
            }

            Section {
                Group {
                    if reveal {
                        TextField("API Key or Read Access Token", text: $draft, axis: .vertical)
                    } else {
                        SecureField("API Key or Read Access Token", text: $draft)
                    }
                }
                .font(.callout.monospaced())
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                Toggle("Show key", isOn: $reveal)

                Button {
                    Task { await saveAndTest() }
                } label: {
                    HStack {
                        Text(model.hasTMDBKey && draft == model.tmdbKey ? "Test key" : "Save and test key")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || checking)

                if let result {
                    Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(result.ok ? Color.green : Color.orange)
                        .font(.footnote)
                }

                if model.hasTMDBKey {
                    Button("Remove key", role: .destructive) {
                        model.saveKey("")
                        draft = ""
                        result = nil
                    }
                }
            } header: {
                Text("Movie info (TMDB)")
            } footer: {
                Text("Used to find the poster, age rating, genre and running time for your movie. Get a free key at themoviedb.org → Settings → API. The key is stored only in this iPhone’s Keychain.")
            }

            Section {
                Link(destination: URL(string: "https://www.themoviedb.org/settings/api")!) {
                    Label("Get a free TMDB key", systemImage: "key")
                }
            }

            Section("Credits") {
                VStack(alignment: .leading, spacing: 10) {
                    if UIImage(named: "TMDBLogo") != nil {
                        Image("TMDBLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 22)
                            .accessibilityLabel("TMDB")
                    }
                    Text("This product uses the TMDB API but is not endorsed or certified by TMDB.")
                        .font(.footnote)
                    Link("themoviedb.org", destination: URL(string: "https://www.themoviedb.org")!)
                        .font(.footnote)
                }
                .padding(.vertical, 4)

                Text("Fonts: Rye, VT323 and Great Vibes, from Google Fonts, under the SIL Open Font License.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("Receipt text is read on this iPhone with Apple Vision. Only the movie title is sent to TMDB when you look a movie up.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Mono.background.ignoresSafeArea())
        .modifier(MonoPage(title: "Settings", isRoot: isRoot))
        .onAppear { draft = model.tmdbKey }
        .onChange(of: model.settings) { _, _ in model.saveSettings() }
    }

    @MainActor
    private func setReminders(_ on: Bool) async {
        if on {
            let allowed = await Reminders.requestPermission()
            notificationsDenied = !allowed
            model.settings.remindersOn = allowed
        } else {
            model.settings.remindersOn = false
            for b in model.savedBookings { Reminders.cancel(b) }
        }
    }

    @MainActor
    private func saveAndTest() async {
        checking = true
        defer { checking = false }
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await TMDB.check(key: key)
            model.saveKey(key)
            result = (true, "Key works. Movies will be matched automatically after you fill a receipt.")
        } catch {
            result = (false, error.localizedDescription)
        }
    }
}
