import UIKit
import SwiftUI
import PhotosUI
import VisionKit

/// Fill-in screen for the chosen style: receipt → details → look → save/share.
struct EditorView: View {
    @Environment(AppModel.self) private var model
    @State private var photoItem: PhotosPickerItem?
    @State private var showScanner = false
    @State private var showCalendar = false
    @State private var share: ShareSet?
    @State private var reading = false
    @State private var showAlternates = false
    @State private var showReceiptText = false
    @State private var askGuests = false
    @State private var pendingFocus: Field?
    @State private var photosDenied = false
    @State private var confirmReset = false
    @State private var confirmLeave = false
    @State private var alreadySaved: Booking?
    @State private var question: SessionQuestion?
    @State private var leaveAfterSaving = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: Field?

    enum Field: Hashable { case receipt, title, seats }

    var body: some View {
        @Bindable var model = model
        Group {
            Form {
                ticketsSection
                receiptSection
                movieSection
                cinemaSection
                guestsSection
                lookSection
            }
            .navigationTitle(model.booking.style.name)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) { actionBar }
            .hidesTabBar()   // the editor gets the full screen
            .onAppear { TabBarState.shared.editorOpen = true }
            .onDisappear { TabBarState.shared.editorOpen = false }
            .onAppear(perform: askForNamesIfImported)
            // Not saved yet: Back asks first, so a scanned receipt is never lost by accident.
            .navigationBarBackButtonHidden(model.bookingNeedsSave)
            .confirmationDialog("Save this booking to My Tickets?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Save to My Tickets") { save(thenLeave: true) }
                Button("Discard", role: .destructive) { model.delete(model.currentID); dismiss() }
                Button("Keep editing", role: .cancel) {}
            } message: {
                Text("It isn’t in My Tickets yet.")
            }
            .alert("Already in My Tickets", isPresented: Binding(get: { alreadySaved != nil }, set: { if !$0 { alreadySaved = nil } }),
                   presenting: alreadySaved) { old in
                Button("Open the saved ticket") {
                    model.delete(model.currentID)       // this copy was never saved
                    model.select(old.id)
                }
                Button("Keep editing", role: .cancel) {}
            } message: { old in
                Text("\(old.displayTitle) on \(old.formatted("EEE d MMM")) has the same booking ID or seats, so it won’t be added twice.")
            }
            .alert("Same session?", isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
                   presenting: question) { q in
                Button("Same session") {
                    model.joinSessions(q)
                    model.status = "Joined with the ticket you already had."
                    if leaveAfterSaving { dismiss() }
                }
                Button("Separate session") { finishSaving() }
                Button("Keep editing", role: .cancel) {}
            } message: { q in
                Text(q.message)
            }
            .toolbar {
                if model.bookingNeedsSave {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { confirmLeave = true } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.backward").fontWeight(.semibold)
                                Text("Back")
                            }
                        }
                        .accessibilityLabel("Back")
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .sheet(isPresented: $showScanner) {
                DocumentScanner { image in Task { await read(image, source: "the scan") } }
                    .ignoresSafeArea()
            }
            .sheet(isPresented: $showCalendar) {
                EventEditor(booking: model.booking).ignoresSafeArea()
            }
            .sheet(isPresented: $askGuests, onDismiss: afterGuests) {
                GuestNamesSheet()
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $share) { set in
                ActivityView(items: set.items).presentationDetents([.medium, .large])
            }
            .alert("Photos access is off", isPresented: $photosDenied) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Ticket Maker can’t save tickets until you allow it. In Settings, tap Photos and choose “Add Photos Only”.")
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        await read(image, source: "the screenshot")
                    } else {
                        model.found = "Couldn’t open that image."
                    }
                    photoItem = nil
                }
            }
        }
    }

    // MARK: Tickets

    private var ticketsSection: some View {
        let seats = model.booking.seatList
        let L = model.booking.lang.strings
        return Section {
            ForEach(Array(seats.enumerated()), id: \.offset) { i, seat in
                VStack(spacing: 6) {
                    TicketView(booking: model.booking, seat: seat, number: model.booking.ticketNumber(i, of: seats.count), poster: model.poster)
                        .frame(maxWidth: model.booking.style.isPortrait ? 230 : .infinity)
                        .frame(maxWidth: .infinity)
                        .contextMenu {
                            Button { shareOne(i, seat) } label: { Label("Share this ticket", systemImage: "square.and.arrow.up") }
                            Button { saveOne(i, seat) } label: { Label("Save this ticket to Photos", systemImage: "square.and.arrow.down") }
                        }
                    if seats.count > 1 {
                        let guest = model.booking.guest(for: seat)
                        Text("Ticket \(i + 1) of \(seats.count) · \(L.row) \(seat.row), \(L.seat) \(seat.seat)\(guest.isEmpty ? "" : " · \(guest)")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
                .listRowBackground(Color.clear)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if !model.status.isEmpty { Text(model.status) }
                Text("Touch and hold a ticket to share or save just that one.")
            }
        }
    }

    private func renderOne(_ i: Int, _ seat: Seat) -> UIImage? {
        let b = model.booking
        return TicketView.render(b, seat: seat, number: b.ticketNumber(i, of: b.seatList.count), poster: model.poster)
    }

    private func shareOne(_ i: Int, _ seat: Seat) {
        if let img = renderOne(i, seat) { share = ShareSet(items: [img]) }
    }

    private func saveOne(_ i: Int, _ seat: Seat) {
        guard let img = renderOne(i, seat) else { return }
        Task { await savePhotos([img], label: "Ticket \(seat.code.isEmpty ? "" : seat.code + " ")") }
    }

    /// Saves to Photos and only says "saved" once iOS confirms it.
    @MainActor
    private func savePhotos(_ images: [UIImage], label: String? = nil) async {
        model.status = "Saving…"
        switch await PhotoSaver.save(images) {
        case .saved(let n):
            model.status = label.map { "\($0)saved to Photos." }
                ?? (n == 1 ? "Ticket saved to Photos." : "\(n) tickets saved to Photos.")
        case .denied:
            model.status = "Not saved — Photos access is off."
            photosDenied = true
        case .failed:
            model.status = "Couldn’t save to Photos. Please try again."
        }
    }

    // MARK: Guests

    @ViewBuilder
    private var guestsSection: some View {
        let seats = model.booking.seatList.filter { !$0.code.isEmpty }
        if !seats.isEmpty {
            Section {
                ForEach(seats, id: \.self) { seat in
                    LabeledContent(seat.code == model.booking.hostSeat ? "\(seat.code) · Host" : seat.code) {
                        TextField("Guest name", text: Binding(
                            get: { model.booking.guests[seat.code] ?? "" },
                            set: { name in
                                var b = model.booking
                                b.guests[seat.code] = name
                                if seat.code == b.hostSeat { b.host = name }   // keep "Invited by" in step
                                model.booking = b
                            }
                        ))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.words)
                    }
                }
            } header: {
                Text("Guests")
            } footer: {
                Text("Optional. A seat with a name shows the guest’s name instead of “\(model.booking.admit)”, so each person gets their own ticket.")
            }
        }
    }

    // MARK: Receipt

    /// Made by the Shortcuts automation: show what was read instead of Paste / Screenshot / Scan.
    @ViewBuilder
    private var receiptSection: some View {
        if model.booking.importedFrom.isEmpty { receiptInputSection } else { importedSection }
    }

    private var importedSection: some View {
        let b = model.booking
        return Section {
            ForEach(importedRows(b), id: \.0) { row in
                LabeledContent(row.0) {
                    Text(row.1).multilineTextAlignment(.trailing)
                }
            }
            if let url = URL(string: b.sourceLink), GSCTicket.isGSC(url) {
                Link(destination: url) {
                    Label("Open GSC e-ticket", systemImage: "safari")
                }
            }
        } header: {
            Text("1 · From your \(b.importedFrom)")
        } footer: {
            Text("Added automatically from the booking email. To change anything, edit the sections below.")
        }
    }

    private func importedRows(_ b: Booking) -> [(String, String)] {
        let codes = b.seatList.map(\.code).filter { !$0.isEmpty }
        let rows: [(String, String)] = [
            ("Movie", [b.title, b.screen.isEmpty ? "" : "(\(b.screen))"].filter { !$0.isEmpty }.joined(separator: " ")),
            ("Cinema", [b.place, b.cinema].filter { !$0.isEmpty }.joined(separator: " – ")),
            ("Hall", b.hall),
            ("Date", b.formatted("EEE d MMM yyyy")),
            ("Time", b.hasTime ? b.formatted("h:mm a") : ""),
            ("Seats", codes.joined(separator: ", ")),
            ("Ticket type", b.ticketType),
            ("Confirmation ID", b.bookingNo)
        ]
        return rows.filter { !$0.1.isEmpty }
    }

    private var receiptInputSection: some View {
        @Bindable var model = model
        return Section {
            HStack(spacing: 10) {
                Button { pasteReceipt() } label: { tile("Paste", "doc.on.clipboard") }
                PhotosPicker(selection: $photoItem, matching: .images) { tile("Screenshot", "photo") }
                if VNDocumentCameraViewController.isSupported {
                    Button { showScanner = true } label: { tile("Scan", "doc.viewfinder") }
                }
            }
            .buttonStyle(.borderless)
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

            // Receipt text: collapsed once it has been read, so the page stays short.
            // Before anything has been read, the box stays open so text can be typed or pasted.
            if model.filledReceipt.isEmpty || model.receipt.isEmpty || showReceiptText {
                if !model.filledReceipt.isEmpty && !model.receipt.isEmpty {
                    receiptToggleRow
                }
                receiptEditor
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                receiptToggleRow
            }

            // Only offered when there is text that hasn't been used yet
            // (typed by hand, or the scanned text was edited).
            if reading || model.receiptNeedsFill {
                Button {
                    focus = nil
                    fillTyped()
                    withAnimation(receiptAnimation) { showReceiptText = false }
                } label: {
                    HStack {
                        if reading { ProgressView().padding(.trailing, 4) }
                        Text(reading ? "Reading…" : (model.filledReceipt.isEmpty ? "Fill tickets" : "Update tickets from edited text"))
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                }
                .disabled(reading)
                .transition(.opacity)
            }

            if !model.found.isEmpty {
                Text(model.found).font(.footnote)
            }
        } header: {
            Text("1 · Booking receipt")
        } footer: {
            Text("Screenshots and scans are read on your iPhone. Nothing is uploaded.")
        }
    }

    private var receiptAnimation: Animation? { reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.88) }

    /// "Receipt text · 21 lines   Show ⌄" — tap to show or hide the scanned text.
    private var receiptToggleRow: some View {
        let lines = model.receipt.split(whereSeparator: \.isNewline).count
        return Button {
            if showReceiptText { focus = nil }
            withAnimation(receiptAnimation) { showReceiptText.toggle() }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "doc.text")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Receipt text").foregroundStyle(.primary)
                    Text(model.receiptNeedsFill ? "\(lines) lines · edited" : "\(lines) lines · used for these tickets")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(showReceiptText ? "Hide" : "Show")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .rotationEffect(.degrees(showReceiptText ? 180 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showReceiptText ? "Hide receipt text" : "Show receipt text")
    }

    private var receiptEditor: some View {
        @Bindable var model = model
        return ZStack(alignment: .topLeading) {
            if model.receipt.isEmpty {
                Text("Or type / paste the receipt text here, e.g.\nCinema\nPenang - Queensbay Mall\nDate   Time\nThu 17 Dec   2:30AM (Fri 18 Dec)\nHall\nHALL 1\nSeat(s)\nF10,F11")
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8).padding(.leading, 5)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $model.receipt)
                .font(.callout)
                .frame(minHeight: 120, maxHeight: 320)
                .focused($focus, equals: .receipt)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        }
    }

    private func tile(_ title: String, _ icon: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title3)
            Text(title).font(.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity, minHeight: 58)
        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    // MARK: Details

    private var movieSection: some View {
        @Bindable var model = model
        return Section("2 · Movie") {
            TextField("Movie title", text: $model.booking.title)
                .focused($focus, equals: .title)
                .submitLabel(.search)
                .onSubmit { Task { await model.findMovie() } }
            tmdbRows
            DatePicker("Date", selection: $model.booking.date, displayedComponents: .date)
            Toggle("Show time on ticket", isOn: $model.booking.hasTime)
            if model.booking.hasTime {
                DatePicker("Showtime", selection: $model.booking.date, displayedComponents: .hourAndMinute)
            }
        }
    }

    // MARK: TMDB match

    @ViewBuilder
    private var tmdbRows: some View {
        if !model.hasTMDBKey {
            NavigationLink { SettingsView(isRoot: false) } label: {
                Label("Add a TMDB key to get posters, ratings and runtime", systemImage: "film")
                    .font(.footnote)
            }
        } else {
            if model.booking.tmdbID != nil {
                matchedRow
                if showAlternates {
                    ForEach(model.matches) { movie in
                        Button {
                            showAlternates = false
                            Task { await model.useMovie(movie) }
                        } label: { movieRow(movie) }
                        .buttonStyle(.plain)
                        .disabled(model.tmdbBusy)
                    }
                }
            } else if !model.tmdbBusy {
                Button {
                    focus = nil
                    Task { await model.findMovie() }
                } label: {
                    Label("Get poster and movie info", systemImage: "wand.and.stars")
                }
                .disabled(model.booking.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if model.tmdbBusy || !model.tmdbMessage.isEmpty {
                HStack(spacing: 8) {
                    if model.tmdbBusy { ProgressView() }
                    Text(model.tmdbMessage).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var matchedRow: some View {
        let b = model.booking
        return HStack(spacing: 12) {
            Group {
                if let poster = model.poster {
                    Image(uiImage: poster).resizable().scaledToFill()
                } else {
                    Color.secondary.opacity(0.15).overlay(Image(systemName: "film").foregroundStyle(.secondary))
                }
            }
            .frame(width: 46, height: 69)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(b.releaseYear.isEmpty ? b.title : "\(b.title) (\(b.releaseYear))").font(.subheadline.weight(.semibold))
                Text([b.certification, b.runtimeText, b.genres].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                Text("Added automatically from TMDB").font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            Menu {
                if !model.matches.isEmpty {
                    Button(showAlternates ? "Hide other matches" : "Wrong movie? Show other matches") { showAlternates.toggle() }
                }
                Button("Search again") { showAlternates = false; model.forgetMovie(); Task { await model.findMovie() } }
                Button("Remove poster and info", role: .destructive) { showAlternates = false; model.forgetMovie() }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
            }
            .accessibilityLabel("Movie match options")
        }
    }

    private func movieRow(_ m: TMDB.Movie) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: TMDB.imageURL(m.posterPath, size: "w92")) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.secondary.opacity(0.15).overlay(Image(systemName: "film").foregroundStyle(.secondary))
            }
            .frame(width: 40, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 2) {
                Text(m.year.isEmpty ? m.title : "\(m.title) (\(m.year))").font(.subheadline.weight(.semibold))
                if let o = m.overview, !o.isEmpty {
                    Text(o).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            Text("Switch").font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Uses this movie’s poster, rating and runtime")
    }

    private var cinemaSection: some View {
        @Bindable var model = model
        return Section("Cinema and seats") {
            field("Cinema", "Queensbay Mall", $model.booking.cinema)
            field("Location", "Penang", $model.booking.place)
            field("Hall", "1", $model.booking.hall)
            LabeledContent("Seats") {
                TextField("F10, F11", text: $model.booking.seats)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.characters)
                    .focused($focus, equals: .seats)
            }
            field("Ticket type", "Adult", $model.booking.ticketType)
            field("Screen type", "IMAX, 2D", $model.booking.screen)
        }
    }

    private func field(_ label: String, _ prompt: String, _ text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(prompt, text: text).multilineTextAlignment(.trailing)
        }
    }

    private var lookSection: some View {
        @Bindable var model = model
        return Section("Look") {
            Picker("Style", selection: $model.booking.style) {
                ForEach(TicketStyle.allCases) { Text($0.name).tag($0) }
            }
            LabeledContent("Invited by") {
                TextField("Host name", text: Binding(
                    get: { model.booking.host },
                    set: { name in
                        // The host's seat ticket carries the same name.
                        var b = model.booking
                        b.host = name
                        if !b.hostSeat.isEmpty { b.guests[b.hostSeat] = name }
                        model.booking = b
                    }
                ))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.words)
            }
            if model.booking.style == .festival && model.poster != nil {
                Toggle("Show movie poster", isOn: $model.booking.usePoster)
            }
            if model.booking.style.usesTheme {
                HStack(spacing: 10) {
                    ForEach(TicketTheme.allCases) { theme in
                        Button { model.booking.theme = theme } label: {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(theme.panel)
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.border, lineWidth: 6))
                                .overlay {
                                    if model.booking.theme == theme {
                                        Image(systemName: "checkmark").font(.headline).foregroundStyle(theme.border)
                                    }
                                }
                                .frame(height: 46)
                        }
                        .accessibilityLabel(theme.label)
                        .accessibilityAddTraits(model.booking.theme == theme ? .isSelected : [])
                    }
                }
                .buttonStyle(.borderless)
                Text(model.booking.theme.label).font(.footnote).foregroundStyle(.secondary)
            } else if model.booking.style.hasPalettes {
                // Admit One, Express and VIP: three colour options that suit the style.
                let style = model.booking.style
                HStack(spacing: 10) {
                    ForEach(style.palettes) { p in
                        let selected = model.booking.currentPalette.id == p.id
                        Button { model.booking.palette = p.id } label: {
                            PaletteFill(style: style, palette: p)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.title3)
                                            .symbolRenderingMode(.palette)
                                            .foregroundStyle(.white, .black)
                                    }
                                }
                                .frame(height: 46)
                        }
                        .accessibilityLabel(p.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .buttonStyle(.borderless)
                Text(model.booking.currentPalette.name).font(.footnote).foregroundStyle(.secondary)
            }

            Picker("Language", selection: Binding(get: { model.booking.lang }, set: { model.setLanguage($0) })) {
                ForEach(TicketLang.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)

            field("Heading", "MOVIE NIGHT", $model.booking.heading)
            field("Left strip", "ADMIT ONE", $model.booking.admit)
            field("Booking no.", "0123456789", $model.booking.bookingNo)

            // Only while it isn't in My Tickets, so a real ticket can't be replaced by the sample.
            if !model.booking.isSaved {
                Button("Fill with sample details", role: .destructive) { confirmReset = true }
                .confirmationDialog("Fill this ticket with the sample?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Fill with sample details", role: .destructive) { model.reset() }
                } message: {
                    Text("The movie, date, cinema and seats are replaced with the sample. This can’t be undone.")
                }
            }
        }
    }

    // MARK: Actions

    /// Save to My Tickets, unless it's there already. Another session of the same film is asked about first.
    private func save(thenLeave: Bool) {
        leaveAfterSaving = thenLeave
        let old = model.savedTicket(sameAs: model.booking)
        let other = old == nil ? model.otherSession(of: model.booking) : nil
        guard old != nil || other != nil else { return finishSaving() }
        Task {
            if thenLeave { try? await Task.sleep(for: .milliseconds(400)) }      // the Save/Discard question closes first
            if let old { alreadySaved = old } else if let other { question = SessionQuestion(new: model.booking, old: other) }
        }
    }

    private func finishSaving() {
        model.saveToMyTickets()
        if leaveAfterSaving { dismiss() }
    }

    private var actionBar: some View {
        let count = model.booking.seatList.count
        return HStack(spacing: 8) {
            if model.booking.isSaved {
                Button { saveToPhotos() } label: {
                    Label(count > 1 ? "Save \(count)" : "Save", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(count > 1 ? "Save \(count) tickets to Photos" : "Save ticket to Photos")
            } else {
                Button { save(thenLeave: false) } label: {
                    Label("Save to My Tickets", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.booking.isDraft)
            }
            Button { share = ShareSet(items: model.renderAll()) } label: {
                Image(systemName: "square.and.arrow.up").frame(minWidth: 28)
            }
            .accessibilityLabel("Share tickets")
            Button { showCalendar = true } label: {
                Image(systemName: "calendar.badge.plus").frame(minWidth: 28)
            }
            .accessibilityLabel("Add to calendar")
            Button {
                UIPasteboard.general.string = model.booking.message
                model.status = "Message copied — paste it into WhatsApp."
            } label: {
                Image(systemName: "text.bubble").frame(minWidth: 28)
            }
            .accessibilityLabel("Copy message")
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func saveToPhotos() {
        let images = model.renderAll()
        Task { await savePhotos(images) }
    }

    private func pasteReceipt() {
        let board = UIPasteboard.general
        // A copied GSC "print your ticket" link: open the ticket page and read it.
        if let link = board.url.flatMap({ GSCTicket.isGSC($0) ? $0 : nil }) ?? board.string.flatMap(GSCTicket.link(in:)) {
            Task { await importLink(link) }
            return
        }
        if let text = board.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            model.receipt = text
            afterFill(model.fillFromReceipt(source: "the pasted receipt"))
        } else if let image = board.image {
            Task { await read(image, source: "the copied image") }
        } else {
            model.found = "Nothing to paste. Copy the receipt text or screenshot first."
        }
    }

    /// "Fill tickets" on the receipt text: a GSC link in it is opened, anything else is read as a receipt.
    private func fillTyped() {
        if let link = GSCTicket.link(in: model.receipt) {
            Task { await importLink(link) }
        } else {
            afterFill(model.fillFromReceipt())
        }
    }

    @MainActor
    private func importLink(_ url: URL) async {
        reading = true
        model.found = "Opening the GSC e-ticket…"
        do {
            afterFill(try await model.fillFromGSCLink(url))
        } catch {
            model.found = error.localizedDescription
        }
        reading = false
    }

    @MainActor
    private func read(_ image: UIImage, source: String) async {
        reading = true
        model.found = "Reading the receipt…"
        do {
            model.receipt = try await TextRecognizer.text(from: image)
            afterFill(model.fillFromReceipt(source: source))
        } catch {
            model.found = "Couldn’t read text from that image. Try a clearer screenshot."
        }
        reading = false
    }

    /// A booking added by the Shortcuts automation hasn't had "Who's coming?" yet:
    /// ask straight away when it's opened, then clear the "Add names" tag.
    private func askForNamesIfImported() {
        guard model.booking.needsGuests else { return }
        model.update(model.currentID) { $0.needsGuests = false }
        let seats = model.booking.seatList.filter { !$0.code.isEmpty }
        guard !seats.isEmpty, seats.contains(where: { model.booking.guest(for: $0).isEmpty }) else { return }
        // Wait for the push animation to finish, so the sheet slides up smoothly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { askGuests = true }
    }

    /// After the guest pop-up closes, continue to the field that still needs filling.
    private func afterGuests() {
        if let f = pendingFocus { focus = f }
        pendingFocus = nil
    }

    private func afterFill(_ missing: [String]) {
        withAnimation(receiptAnimation) { showReceiptText = false }   // tuck the scanned text away
        // Seats were found → ask who sits where (unless every seat already has a name).
        let seats = model.booking.seatList.filter { !$0.code.isEmpty }
        if !seats.isEmpty, seats.contains(where: { model.booking.guest(for: $0).isEmpty }) {
            pendingFocus = missing.contains("movie title") ? .title : (missing.contains("seats") ? .seats : nil)
            askGuests = true
        } else if missing.contains("movie title") { focus = .title }
        else if missing.contains("seats") { focus = .seats }
        // Title came from the receipt → look it up straight away.
        if !missing.contains("movie title"), model.booking.tmdbID == nil {
            Task { await model.findMovie() }
        }
    }
}

// MARK: - Guest names pop-up

/// Shown after a receipt is read: who is inviting (the host) and who sits in each seat.
/// With 2+ seats the host is one of the people going, so they pick a seat too.
/// With 1 seat the ticket is yours, or it's for a guest and shows who invited them.
struct GuestNamesSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var names: [String: String] = [:]
    @State private var hostSeat = ""
    @State private var hostOnly = ""          // 1-seat case: you, or the host who isn't going
    @State private var mine = true            // 1-seat case: is the ticket yours?
    @FocusState private var focused: String?

    private var seats: [Seat] { model.booking.seatList.filter { !$0.code.isEmpty } }
    private var shared: Bool { seats.count > 1 }

    var body: some View {
        NavigationStack {
            Form {
                if !suggestions.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(suggestions, id: \.self) { name in
                                    Button { pick(name) } label: {
                                        Label(name, systemImage: "plus")
                                            .font(.subheadline.weight(.semibold))
                                    }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .accessibilityHint("Adds \(name) to the next empty seat")
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                        }
                        .listRowInsets(EdgeInsets())
                    } header: {
                        Text("Tap a friend")
                    }
                }
                if shared {
                    Section {
                        Picker("Host sits in", selection: $hostSeat) {
                            ForEach(seats, id: \.code) { Text($0.code).tag($0.code) }
                        }
                        ForEach(Array(seats.enumerated()), id: \.element) { i, seat in
                            nameRow(seat, index: i, placeholder: seat.code == hostSeat ? "Host name" : "Guest name")
                        }
                    } header: {
                        Text("\(seats.count) seats found")
                    } footer: {
                        Text("The host is going too. Their ticket says “Host”, and everyone else’s says “Invited by” the host’s name. Leave a seat empty to keep “ADMIT ONE”.")
                    }
                } else if let seat = seats.first {
                    Section {
                        Picker("Whose ticket is it?", selection: $mine) {
                            Text("Mine").tag(true)
                            Text("A guest’s").tag(false)
                        }
                        .pickerStyle(.segmented)
                        if !mine { nameRow(seat, index: 0, placeholder: "Guest name") }
                        LabeledContent(mine ? "Your name" : "Invited by") {
                            TextField(mine ? "Your name" : "Host name", text: $hostOnly)
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                .focused($focused, equals: "host")
                                .submitLabel(.done)
                                .onSubmit { save() }
                        }
                    } header: {
                        Text("Seat \(seat.code)")
                    } footer: {
                        Text(mine ? "A solo movie night. The ticket carries your name."
                                  : "The ticket carries your guest’s name and says who invited them.")
                    }
                }
            }
            .navigationTitle("Who’s coming?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
            .onChange(of: hostSeat) { old, new in moveHostName(from: old, to: new) }
        }
    }

    /// Picking a different "Host sits in" seat takes the host's name along,
    /// unless that seat already has someone's name in it.
    private func moveHostName(from old: String, to new: String) {
        guard shared, !old.isEmpty, old != new else { return }
        let name = (names[old] ?? "").trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, (names[new] ?? "").trimmingCharacters(in: .whitespaces).isEmpty else { return }
        names[new] = name
        names[old] = nil
    }

    private func nameRow(_ seat: Seat, index i: Int, placeholder: String) -> some View {
        LabeledContent {
            TextField(placeholder, text: Binding(get: { names[seat.code] ?? "" }, set: { names[seat.code] = $0 }))
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($focused, equals: seat.code)
                .submitLabel(.next)
                .onSubmit { next(after: i) }
        } label: {
            Label(shared && seat.code == hostSeat ? "\(seat.code) · Host" : seat.code,
                  systemImage: shared && seat.code == hostSeat ? "star.fill" : "chair")
        }
    }

    /// Friends not already on this booking, most movie nights first.
    private var suggestions: [String] {
        let used = Set((Array(names.values) + [hostOnly]).map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        return model.friends.map(\.name).filter { !used.contains($0.lowercased()) }
    }

    /// Puts the tapped name in the seat being typed in, else the first empty seat
    /// (guests' seats before the host's), then moves on to the next empty one.
    private func pick(_ name: String) {
        if !shared && mine {        // tapping a friend means the single ticket is for them
            mine = false
            if let seat = seats.first { names[seat.code] = name }
            focused = nil
            return
        }
        if let f = focused, f != "host", seats.contains(where: { $0.code == f }),
           (names[f] ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            names[f] = name
        } else if focused == "host", hostOnly.trimmingCharacters(in: .whitespaces).isEmpty {
            hostOnly = name
        } else {
            let empty = seats.map(\.code).filter { (names[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
            let target = empty.first { !shared || $0 != hostSeat } ?? empty.first
            if let target { names[target] = name } else if !shared, hostOnly.isEmpty { hostOnly = name } else { return }
        }
        focused = seats.first { (names[$0.code] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }?.code
    }

    private func next(after i: Int) {
        if i + 1 < seats.count { focused = seats[i + 1].code }
        else if !shared { focused = "host" }
        else { save() }
    }

    private func load() {
        let b = model.booking
        names = b.guests
        let known = seats.map(\.code)
        hostSeat = known.contains(b.hostSeat) ? b.hostSeat : (known.first ?? "")
        if shared {
            // Pre-fill the host's seat with the saved host name (from Settings → Your name).
            if (names[hostSeat] ?? "").isEmpty, !b.host.isEmpty { names[hostSeat] = b.host }
        } else {
            hostOnly = b.host
            let guest = (seats.first.flatMap { names[$0.code] } ?? "").trimmingCharacters(in: .whitespaces)
            mine = b.invitees.isEmpty && (guest.isEmpty || guest.lowercased() == b.host.lowercased())
            if mine { names = [:] }
        }
        // Planned from a friend's page: put them in the first free guest seat.
        for name in b.invitees where !names.values.contains(where: { $0.lowercased() == name.lowercased() }) {
            let free = seats.map(\.code).filter { (names[$0] ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
            if let seat = free.first(where: { !shared || $0 != hostSeat }) { names[seat] = name }
        }
        if !shared && mine { focused = hostOnly.isEmpty ? "host" : nil; return }
        focused = seats.first { (names[$0.code] ?? "").isEmpty }?.code ?? (shared ? nil : "host")
    }

    private func save() {
        var b = model.booking
        for seat in seats {
            let n = (names[seat.code] ?? "").trimmingCharacters(in: .whitespaces)
            b.guests[seat.code] = n.isEmpty ? nil : n
        }
        b.invitees = []
        if shared {
            b.hostSeat = hostSeat
            b.host = b.guests[hostSeat] ?? ""
        } else if mine, let seat = seats.first {
            let me = hostOnly.trimmingCharacters(in: .whitespaces)
            b.host = me
            b.guests[seat.code] = me.isEmpty ? nil : me
            b.hostSeat = me.isEmpty ? "" : seat.code
            if model.settings.hostName.isEmpty { model.settings.hostName = me }    // so you aren't listed as a friend
        } else {
            b.hostSeat = ""
            b.host = hostOnly.trimmingCharacters(in: .whitespaces)
        }
        b.forgetOldSeats()
        model.booking = b
        dismiss()
    }
}

#Preview {
    NavigationStack { EditorView() }.environment(AppModel())
}
