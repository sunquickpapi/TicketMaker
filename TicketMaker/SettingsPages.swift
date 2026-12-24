import UIKit
import SwiftUI
import MapKit
import UserNotifications
import UniformTypeIdentifiers

// The pages behind each Settings row. They share the mono look: inset list, card rows,
// short one-line footers.

private extension View {
    func settingsPage(_ title: String) -> some View {
        self
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Mono.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .tint(Mono.text)
    }
}

// MARK: - Ticket defaults (with a live preview)

struct TicketDefaultsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List {
            Section {
                preview
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                Picker("Style", selection: $model.settings.defaultStyle) {
                    ForEach(TicketStyle.allCases) { Text($0.name).tag($0) }
                }
                Picker("Language", selection: $model.settings.defaultLang) {
                    ForEach(TicketLang.allCases) { Text($0.label).tag($0) }
                }
            }
            .listRowBackground(Mono.card)

            // Only Classic and Film Festival can change colour (same as the editor).
            if model.settings.defaultStyle.usesTheme {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(TicketTheme.allCases) { theme in swatch(theme) }
                        }
                        .padding(.vertical, 6)
                        .padding(.horizontal, 2)
                    }
                } header: {
                    Text("Colour · \(model.settings.defaultTheme.label)")
                } footer: {
                    Text("Used for every new Classic ticket. You can still change each ticket in the editor.")
                }
                .listRowBackground(Mono.card)
            } else if model.settings.defaultStyle.hasPalettes {
                // Admit One, Express, VIP and Film Festival: each remembers its own colour.
                let style = model.settings.defaultStyle
                Section {
                    HStack(spacing: 12) {
                        ForEach(style.palettes) { p in paletteSwatch(style, p) }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    .padding(.horizontal, 2)
                } header: {
                    Text("Colour · \(style.palette(model.settings.defaultPalette(for: style)).name)")
                } footer: {
                    Text("Used for every new \(style.name) ticket. Each style keeps its own colour.")
                }
                .listRowBackground(Mono.card)
            }
        }
        .settingsPage("Ticket defaults")
        .animation(.default, value: model.settings.defaultStyle)
    }

    private var sample: Booking {
        var b = Booking.sample
        let s = model.settings
        b.style = s.defaultStyle
        b.theme = s.defaultTheme
        b.lang = s.defaultLang
        b.heading = s.defaultLang.strings.heading
        b.admit = s.defaultLang.strings.admit
        b.host = s.hostName
        b.palette = s.defaultPalette(for: s.defaultStyle)
        return b
    }

    private var preview: some View {
        let b = sample
        let seat = b.seatList.first ?? Seat(row: "F", seat: "10")
        return TicketView(booking: b, seat: seat, number: b.ticketNumber(0, of: 1), poster: nil)
            .frame(maxWidth: b.style.isPortrait ? 170 : 340)
            .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
            .animation(.easeInOut(duration: 0.2), value: model.settings)
            .accessibilityLabel("Preview of a new ticket")
    }

    private func paletteSwatch(_ style: TicketStyle, _ p: TicketPalette) -> some View {
        let selected = model.settings.defaultPalette(for: style) == p.id
        return Button { model.settings.stylePalettes[style.rawValue] = p.id } label: {
            PaletteFill(style: style, palette: p)
                .frame(width: 34, height: 34)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Mono.hairline, lineWidth: 1))
                .padding(4)
                .overlay(Circle().strokeBorder(selected ? Mono.text : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func swatch(_ theme: TicketTheme) -> some View {
        let selected = model.settings.defaultTheme == theme
        return Button { model.settings.defaultTheme = theme } label: {
            Circle()
                .fill(theme.border)
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(Mono.hairline, lineWidth: 1))
                .padding(4)
                .overlay(Circle().strokeBorder(selected ? Mono.text : Color.clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Reminders

struct RemindersPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var denied = false

    var body: some View {
        @Bindable var model = model
        List {
            Section {
                Toggle("Reminders", isOn: Binding(
                    get: { model.settings.remindersOn },
                    set: { on in Task { await setReminders(on) } }
                ))
                if denied {
                    Button("Notifications are off for Ticket Maker. Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .font(.footnote)
                }
            } footer: {
                Text("Set on this iPhone. No account or internet needed.")
            }
            .listRowBackground(Mono.card)

            if model.settings.remindersOn {
                Section("Before the show") {
                    Toggle("The day before", isOn: $model.settings.remindDayBefore)
                    Toggle("1 hour before", isOn: $model.settings.remindHourBefore)
                }
                .listRowBackground(Mono.card)

                Section {
                    Toggle("“How was it?”", isOn: $model.settings.remindRate)
                } header: {
                    Text("After the film")
                } footer: {
                    Text("30 minutes after the film ends, or 10 am if that’s during the night.")
                }
                .listRowBackground(Mono.card)

                Section {
                    Toggle("Release day", isOn: $model.settings.remindRelease)
                } header: {
                    Text("Watchlist")
                } footer: {
                    Text("9 am on the day a Coming Soon film comes out.")
                }
                .listRowBackground(Mono.card)

                Section {
                    Toggle("Movie-night anniversaries", isOn: $model.settings.remindAnniversary)
                } header: {
                    Text("Friends")
                } footer: {
                    Text("A year after your first movie night with someone.")
                }
                .listRowBackground(Mono.card)
            }
        }
        .toggleStyle(SwitchToggleStyle(tint: .green))
        .settingsPage("Reminders")
        .task {
            let status = await Reminders.status()
            denied = model.settings.remindersOn && status == .denied
        }
        .animation(.default, value: model.settings.remindersOn)
    }

    @MainActor
    private func setReminders(_ on: Bool) async {
        if on {
            let allowed = await Reminders.requestPermission()
            denied = !allowed
            model.settings.remindersOn = allowed
        } else {
            model.settings.remindersOn = false      // saving the setting also removes the pending reminders
        }
    }
}

// MARK: - Movie info (TMDB)

struct TMDBPage: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @State private var reveal = false
    @State private var checking = false
    @State private var result: (ok: Bool, text: String)?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: model.hasTMDBKey ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .font(.title2)
                        .foregroundStyle(model.hasTMDBKey ? Color.green : Mono.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(!model.hasTMDBKey ? "Not set up" : model.ownTMDBKey.isEmpty ? "Ready to use" : "Using your key")
                            .font(.headline)
                            .foregroundStyle(Mono.text)
                        Text("Posters, age rating, genre and running time")
                            .font(.caption)
                            .foregroundStyle(Mono.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            .listRowBackground(Mono.card)

            Section {
                HStack {
                    Group {
                        if reveal {
                            TextField("API key or read access token", text: $draft, axis: .vertical)
                        } else {
                            SecureField("API key or read access token", text: $draft)
                        }
                    }
                    .font(.callout.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    Button { reveal.toggle() } label: {
                        Image(systemName: reveal ? "eye.slash" : "eye").foregroundStyle(Mono.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(reveal ? "Hide key" : "Show key")
                }

                Button {
                    Task { await saveAndTest() }
                } label: {
                    HStack {
                        Text(!model.ownTMDBKey.isEmpty && draft == model.ownTMDBKey ? "Test key" : "Save and test key")
                        if checking { Spacer(); ProgressView() }
                    }
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || checking)

                if let result {
                    Label(result.text, systemImage: result.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(result.ok ? Color.green : Color.orange)
                        .font(.footnote)
                }
            } header: {
                Text(BundledKey.value.isEmpty ? "Your key" : "Your own key (optional)")
            } footer: {
                Text(BundledKey.value.isEmpty ? "Kept only in this iPhone’s Keychain."
                     : "Movie info already works without one. A key you add is used instead, and is kept only in this iPhone’s Keychain.")
            }
            .listRowBackground(Mono.card)

            Section {
                Link(destination: URL(string: "https://www.themoviedb.org/settings/api")!) {
                    Label("Get a free key at themoviedb.org", systemImage: "key")
                }
                if !model.ownTMDBKey.isEmpty {
                    Button("Remove key", role: .destructive) {
                        model.saveKey("")
                        draft = ""
                        result = nil
                    }
                }
            }
            .listRowBackground(Mono.card)
        }
        .settingsPage("Movie info")
        .onAppear { draft = model.ownTMDBKey }
    }

    @MainActor
    private func saveAndTest() async {
        checking = true
        defer { checking = false }
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await TMDB.check(key: key)
            model.saveKey(key)
            result = (true, "Key works. Movies are matched automatically after you fill a receipt.")
        } catch {
            result = (false, error.localizedDescription)
        }
    }
}

// MARK: - Saved cinemas

struct SavedCinemasPage: View {
    @Environment(\.openURL) private var openURL
    @State private var places: [SavedCinema] = []

    var body: some View {
        List {
            if places.isEmpty {
                ContentUnavailableView("No saved cinemas yet",
                                       systemImage: "mappin.slash",
                                       description: Text("A cinema is saved the first time its Movie night page shows the map."))
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(places, id: \.key) { item in
                        Button { openInMaps(item.place) } label: { row(item.place) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) { forget(item.key) } label: { Label("Forget", systemImage: "trash") }
                                    .tint(.red)
                            }
                            .contextMenu {
                                Button { openInMaps(item.place) } label: { Label("Open in Maps", systemImage: "map") }
                                Button(role: .destructive) { forget(item.key) } label: { Label("Forget", systemImage: "trash") }
                            }
                    }
                } footer: {
                    Text("Wrong pin? Swipe left to forget it. The cinema is looked up again next time.")
                }
                .listRowBackground(Mono.card)
            }
        }
        .settingsPage("Saved cinemas")
        .onAppear { places = CinemaPlaces.saved }
    }

    private func row(_ p: CinemaPlace) -> some View {
        HStack(spacing: 12) {
            Map(initialPosition: .region(MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 600, longitudinalMeters: 600)),
                interactionModes: []) {
                Marker(p.name, coordinate: p.coordinate).tint(.black)
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Mono.text)
                    .lineLimit(1)
                if !p.address.isEmpty {
                    Text(p.address)
                        .font(.caption)
                        .foregroundStyle(Mono.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func forget(_ key: String) {
        CinemaPlaces.forget(key: key)
        withAnimation { places = CinemaPlaces.saved }
    }

    private func openInMaps(_ p: CinemaPlace) {
        let name = p.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "https://maps.apple.com/?ll=\(p.latitude),\(p.longitude)&q=\(name)") { openURL(url) }
    }
}

// MARK: - Back up & restore

/// Everything the app keeps on this iPhone, in one JSON file (photos inside, as base64).
struct TicketMakerBackup: Codable {
    var version = 1
    var createdAt = Date()
    var bookings: [Booking]
    var settings: AppSettings
    var watchlist: [WatchItem]
    var friends: [String: FriendProfile]
    var cinemas: [String: CinemaPlace]
    var photos: [String: Data]

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    /// Changes whenever something in the backup does. Photos never change under the same name, so names are enough.
    func fingerprint() -> String {
        var copy = self
        copy.createdAt = Date(timeIntervalSince1970: 0)
        copy.photos = photos.mapValues { _ in Data() }
        return (try? copy.encoded()).map(AutoBackup.hash) ?? ""
    }
}

extension AppModel {
    @MainActor
    func makeBackup() -> TicketMakerBackup {
        let saved = savedBookings
        let names = Set(saved.flatMap(\.photos) + friendProfiles.values.map(\.photo)).filter { !$0.isEmpty }
        var photos: [String: Data] = [:]
        for n in names { if let d = NightPhotos.data(n) { photos[n] = d } }
        return TicketMakerBackup(bookings: saved, settings: settings, watchlist: watchlist,
                                 friends: friendProfiles, cinemas: CinemaPlaces.all, photos: photos)
    }

    // MARK: Automatic backups

    /// Uses this folder from now on, and backs up to it straight away.
    @MainActor
    func startAutoBackup(in folder: URL) async {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var state = AutoBackup.State()
        state.folder = folder.lastPathComponent
        do { state.bookmark = try folder.bookmarkData() } catch { state.problem = "Couldn’t keep access to that folder. Choose another one." }
        autoBackup = state
        autoBackup.save()
        if state.isOn { await runAutoBackup(force: true) }
    }

    /// Stops automatic backups. The files already made stay in the folder.
    func stopAutoBackup() {
        autoBackup = AutoBackup.State()
        autoBackup.save()
    }

    /// Writes a backup if a day has passed and something changed; `force` writes one now.
    @MainActor
    func runAutoBackup(force: Bool = false) async {
        guard !storageLocked, !backingUp, autoBackup.isOn, force || autoBackup.isDue(), !savedBookings.isEmpty else { return }
        backingUp = true
        defer { backingUp = false }
        let before = autoBackup
        let backup = makeBackup()
        let after = await Task.detached(priority: .utility) {
            AutoBackup.run(before, fingerprint: backup.fingerprint(), force: force) { try backup.encoded() }
        }.value
        guard autoBackup.bookmark == before.bookmark else { return }     // folder changed or turned off meanwhile
        autoBackup = after
        autoBackup.save()
    }

    /// Called when the app is left: iOS gives it a little time to finish.
    @MainActor
    func backUpBeforeSleep() {
        guard autoBackup.isOn, autoBackup.isDue() else { return }
        var id = UIBackgroundTaskIdentifier.invalid
        id = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
        Task { @MainActor in
            await runAutoBackup()
            if id != .invalid { UIApplication.shared.endBackgroundTask(id); id = .invalid }
        }
    }

    /// Replaces what's on this iPhone with the backup. The TMDB key stays as it is.
    @MainActor
    func restore(_ backup: TicketMakerBackup) {
        for (name, data) in backup.photos { NightPhotos.write(data, name: name) }
        bookings = backup.bookings
        if let first = bookings.first { select(first.id) } else { startNew() }
        settings = backup.settings
        settings.save()
        watchlist = backup.watchlist
        WatchlistStore.save(watchlist)
        friendProfiles = backup.friends
        FriendProfileStore.save(friendProfiles)
        CinemaPlaces.replaceAll(backup.cinemas)
        save()
        saveSettings()   // also sets the restored reminders
        Task { await fetchMissingMovieInfo() }      // posters aren't in the file; download them again
    }
}

struct BackupPage: View {
    @Environment(AppModel.self) private var model
    @State private var share: ShareSet?
    @State private var working = false
    @State private var importing = false
    @State private var choosingFolder = false
    @State private var pending: TicketMakerBackup?
    @State private var message: (ok: Bool, text: String)?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .font(.title)
                        .foregroundStyle(Mono.text)
                    Text("Keep a copy of your movie nights")
                        .font(.headline)
                        .foregroundStyle(Mono.text)
                    Text("Everything lives only on this iPhone. A backup is one file with your tickets, notes, ratings, photos, friends, Watchlist and saved cinemas.")
                        .font(.subheadline)
                        .foregroundStyle(Mono.secondary)
                }
                .padding(.vertical, 6)

                HStack(spacing: 0) {
                    stat("\(model.savedBookings.count)", "tickets")
                    stat("\(Set(model.savedBookings.flatMap(\.photos)).count)", "photos")
                    stat("\(model.friends.count)", "friends")
                    stat("\(model.watchlist.count)", "watchlist")
                }
                .padding(.vertical, 4)
            }
            .listRowBackground(Mono.card)

            automaticSection

            Section {
                Button { Task { await export() } } label: {
                    HStack {
                        Label("Save or share a backup", systemImage: "square.and.arrow.up")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(working)

                Button { importing = true } label: {
                    Label("Restore from a backup", systemImage: "arrow.counterclockwise")
                }
                .disabled(working)

                if let message {
                    Label(message.text, systemImage: message.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(message.ok ? Color.green : Color.orange)
                }
            } footer: {
                Text("Restoring replaces what’s on this iPhone. If you added your own TMDB key, add it again under Movie info.")
            }
            .listRowBackground(Mono.card)
        }
        .settingsPage("Back up & restore")
        .sheet(item: $share) { set in ActivityView(items: set.items).presentationDetents([.medium, .large]) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { read(url) }
        }
        .confirmationDialog("Restore this backup?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { backup in
            Button("Replace with backup", role: .destructive) {
                model.restore(backup)
                message = (true, "Restored \(backup.bookings.count) tickets and \(backup.photos.count) photos.")
                pending = nil
            }
        } message: { backup in
            Text("From \(Self.day.string(from: backup.createdAt)): \(backup.bookings.count) tickets, \(backup.photos.count) photos. What’s on this iPhone now will be replaced.")
        }
    }

    @ViewBuilder
    private var automaticSection: some View {
        let state = model.autoBackup
        Section {
            if state.isOn {
                LabeledContent("Folder", value: state.folder)
                LabeledContent("Last backup", value: state.lastBackup.map { Self.day.string(from: $0) } ?? "Not yet")
                Button {
                    Task {
                        working = true
                        await model.runAutoBackup(force: true)
                        working = false
                    }
                } label: {
                    HStack {
                        Label("Back up now", systemImage: "arrow.clockwise")
                        if working { Spacer(); ProgressView() }
                    }
                }
                .disabled(working || model.savedBookings.isEmpty)
            }
            if !state.problem.isEmpty {
                Label(state.problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Color.orange)
            }
            Button { choosingFolder = true } label: {
                Label(state.isOn ? "Change folder" : "Choose a folder", systemImage: "folder")
            }
            .disabled(working)
            .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
                guard case .success(let url) = result else { return }
                Task {
                    working = true
                    await model.startAutoBackup(in: url)
                    working = false
                }
            }
            if state.isOn {
                Button("Turn off", role: .destructive) { model.stopAutoBackup() }
                    .disabled(working)
            }
        } header: {
            Text("Automatic")
        } footer: {
            Text(state.isOn ? "Once a day, when you leave the app and something has changed. The \(AutoBackup.keep) newest are kept."
                            : "Pick a folder in iCloud Drive, so the backups are still there if you lose this iPhone or delete the app.")
        }
        .listRowBackground(Mono.card)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline).foregroundStyle(Mono.text)
            Text(label).font(.caption).foregroundStyle(Mono.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    @MainActor
    private func export() async {
        working = true
        defer { working = false }
        await Task.yield()
        guard let data = try? model.makeBackup().encoded() else {
            message = (false, "Couldn’t make the backup.")
            return
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ticket Maker Backup \(Self.fileDay.string(from: Date())).json")
        do {
            try data.write(to: url, options: .atomic)
            share = ShareSet(items: [url])
            message = nil
        } catch {
            message = (false, "Couldn’t save the backup file.")
        }
    }

    private func read(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let backup = try? decoder.decode(TicketMakerBackup.self, from: data) else {
            message = (false, "That file isn’t a Ticket Maker backup.")
            return
        }
        pending = backup
    }

    private static let day: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMM yyyy, h:mm a"; return f
    }()
    private static let fileDay: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMM yyyy"; return f
    }()
}

// MARK: - About

struct AboutPage: View {
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    Image(systemName: "ticket.fill")
                        .font(.system(size: 34))
                        .foregroundStyle(Mono.text)
                    Text("Ticket Maker")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Mono.text)
                    Text("Version \(Self.version)")
                        .font(.caption)
                        .foregroundStyle(Mono.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }

            Section("Movie data") {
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
                        .foregroundStyle(Mono.secondary)
                }
                .padding(.vertical, 4)
                Link(destination: URL(string: "https://www.themoviedb.org")!) {
                    Label("themoviedb.org", systemImage: "globe")
                }
            }
            .listRowBackground(Mono.card)

            Section("Privacy") {
                Label("Receipts are read on this iPhone with Apple Vision.", systemImage: "text.viewfinder")
                Label("Only the movie title is sent to TMDB to look it up.", systemImage: "film")
                Label("Tickets, photos and friends stay on this iPhone.", systemImage: "iphone")
            }
            .font(.footnote)
            .foregroundStyle(Mono.text)
            .listRowBackground(Mono.card)

            Section("Credits") {
                Text("Fonts: Rye, VT323 and Great Vibes, from Google Fonts, under the SIL Open Font License.")
                    .font(.footnote)
                    .foregroundStyle(Mono.secondary)
                Link(destination: URL(string: "https://github.com/sunquickpapi/TicketMaker")!) {
                    Label("Source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
            .listRowBackground(Mono.card)
        }
        .settingsPage("About")
    }
}
