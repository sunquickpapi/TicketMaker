import UIKit
import SwiftUI

// MARK: - Root: loading screen, then the five tabs

enum AppTab: Hashable { case home, tickets, create, friends, profile }

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @State private var showSplash = true
    @State private var tab: AppTab = .home
    @State private var homeResets = 0
    @State private var question: SessionQuestion?
    @State private var bar = TabBarState.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                HomePage(tab: $tab, resetCount: homeResets)
                    .tabItem { Label("Home", systemImage: "house") }
                    .tag(AppTab.home)
                MyTicketsView(tab: $tab)
                    .tabItem { Label("My Tickets", systemImage: "rectangle.stack") }
                    .badge(model.upcomingSessions.count)
                    .tag(AppTab.tickets)
                CreateView()
                    .tabItem { Image(uiImage: UIImage()) }      // blank: CreateButton sits here
                    .tag(AppTab.create)
                FriendsView(tab: $tab)
                    .tabItem { Label("Friends", systemImage: "person.2") }
                    .tag(AppTab.friends)
                NavigationStack { SettingsView() }
                    .tabItem { Label("Profile", systemImage: "person.crop.circle") }
                    .tag(AppTab.profile)
            }
            .tint(Mono.text)
            .environment(\.systemColorScheme, systemScheme)
            .onChange(of: model.bookings) { _, _ in model.save() }
            // Watched here, on the page that is always there, so changes made on any Settings page are kept.
            .onChange(of: model.settings) { _, _ in model.saveSettings() }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active {
                    Task {
                        await model.importShared()
                        await model.fetchMissingMovieInfo()
                    }
                }
                if phase == .background {
                    model.backUpBeforeSleep()
                    returnToHome()
                }
            }
            .alert("Couldn’t add that ticket", isPresented: Binding(get: { !model.shareProblem.isEmpty },
                                                                    set: { if !$0 { model.shareProblem = "" } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.shareProblem)
            }
            // An imported ticket for a film that's already there: same session, or a separate one?
            .task(id: QuestionKey(question: model.sessionQuestion, ready: !showSplash, again: model.askSessionAgain)) {
                question = nil
                guard !showSplash, let next = model.sessionQuestion else { return }
                try? await Task.sleep(for: .milliseconds(700))      // after pages have opened or closed
                if !Task.isCancelled { question = next }
            }
            .alert("Same session?", isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }), presenting: question) { q in
                Button("Same session") {
                    model.joinSessions(q)
                    model.openNight = q.oldID
                }
                Button("Separate session") { model.keepSeparate(q) }
            } message: { q in
                Text(q.message)
            }
            // A tapped "How was it?" reminder: go to My Tickets, which opens the page.
            .onChange(of: model.openNight, initial: true) { _, id in if id != nil { tab = .tickets } }
            .onChange(of: model.openFriend, initial: true) { _, id in if id != nil { tab = .friends } }

            // Stands on the middle slot of the tab bar, rising a little above it.
            VStack {
                Spacer()
                if !bar.isHidden {
                    CreateButton(isSelected: tab == .create) { tab = .create }
                        .offset(x: CreateButton.slotOffset)
                        .padding(.bottom, 5)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: bar.isHidden)
            .ignoresSafeArea(.keyboard)

            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(1)
                    .onTapGesture { hideSplash() }      // in a hurry: tap to skip
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Skips the loading screen")
            }
        }
        .task {
            // Loading screen stays for 3 seconds, then fades into Home.
            try? await Task.sleep(for: .seconds(SplashView.duration))
            hideSplash()
        }
        // Opened from a notification: go straight to that page.
        .onChange(of: model.openNight) { _, id in if id != nil { showSplash = false } }
        .onChange(of: model.openFriend) { _, id in if id != nil { showSplash = false } }
    }

    private struct QuestionKey: Equatable {
        let question: SessionQuestion?
        let ready: Bool
        let again: Int
    }

    /// The app always reopens on Home. The one exception is a ticket you're still filling in, so you can
    /// leave to copy a receipt and come back to it. (A tapped notification still opens its own page.)
    private func returnToHome() {
        guard !(bar.editorOpen && !model.booking.isSaved) else { return }
        tab = .home
        homeResets += 1
        bar.reset()
    }

    private func hideSplash() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { showSplash = false }
    }
}

struct SplashView: View {
    static let duration: Double = 3.0

    @State private var appeared = false
    @State private var showText = false
    @State private var progress: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color(hex: 0x9C1D33).ignoresSafeArea()
            VStack(spacing: 22) {
                Image("SplashTicket")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 230)
                    .rotationEffect(.degrees(appeared ? -10 : -24))
                    .scaleEffect(appeared ? 1 : 0.82)
                    .shadow(color: .black.opacity(0.3), radius: 16, y: 10)
                VStack(spacing: 6) {
                    Text("Ticket Maker")
                        .font(TicketFont.rye(38))
                        .foregroundStyle(Color(hex: 0xF6E5C9))
                    Text("Turn your booking into an invitation")
                        .font(.subheadline)
                        .foregroundStyle(Color(hex: 0xF6E5C9).opacity(0.85))
                }
                .opacity(showText ? 1 : 0)
                .offset(y: showText ? 0 : 12)

                // Loading bar that fills over the 3 seconds
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0xF6E5C9).opacity(0.25))
                    Capsule().fill(Color(hex: 0xF6E5C9))
                        .frame(width: 160 * progress)
                }
                .frame(width: 160, height: 4)
                .padding(.top, 14)
                .opacity(showText ? 1 : 0)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Ticket Maker is loading")
        .onAppear {
            if reduceMotion {
                appeared = true; showText = true; progress = 1
                return
            }
            // 1) ticket settles in, 2) name fades up, 3) bar fills until the hand-off
            withAnimation(.spring(response: 0.9, dampingFraction: 0.72)) { appeared = true }
            withAnimation(.easeOut(duration: 0.6).delay(0.45)) { showText = true }
            withAnimation(.easeInOut(duration: SplashView.duration - 0.7).delay(0.6)) { progress = 1 }
        }
    }
}

// MARK: - Appearance helpers

private struct SystemColorSchemeKey: EnvironmentKey { static let defaultValue: ColorScheme = .light }
extension EnvironmentValues {
    /// The phone's own light/dark setting, kept before the black-and-white pages override it.
    var systemColorScheme: ColorScheme {
        get { self[SystemColorSchemeKey.self] }
        set { self[SystemColorSchemeKey.self] = newValue }
    }
}

/// Puts the editor back to the normal app look (phone light/dark + maroon accent)
/// when it is opened from one of the black-and-white pages.
struct StandardAppearance: ViewModifier {
    @Environment(\.systemColorScheme) private var scheme
    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, scheme)
            .tint(Color(hex: 0x9C1D33))
    }
}

/// Black-and-white page look shared by all the main pages (follows Light/Dark).
///
/// On a tab's first page the system navigation bar is hidden and the page draws its own large
/// title, so the title is always visible in Light and Dark mode on every iOS version.
/// When the page is pushed (e.g. Settings opened from the editor) the normal bar with Back is kept.
struct MonoPage: ViewModifier {
    var title: String
    var isRoot = true

    func body(content: Content) -> some View {
        if isRoot {
            content
                .toolbar(.hidden, for: .navigationBar)
                .safeAreaInset(edge: .top, spacing: 0) { PageHeader(title: title) }
                .tint(Mono.text)
        } else {
            content
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .tint(Mono.text)
        }
    }
}

/// Large page title drawn in the page itself.
struct PageHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.largeTitle.bold())
            .foregroundStyle(Mono.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(Mono.background)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Create: choose a style

/// Neutral black-and-white palette for the main pages, so the coloured ticket styles stand out.
/// Follows the iPhone's Light/Dark setting: black page + white text in Dark, white page + black text in Light.
enum Mono {
    static let background = adaptive(light: UIColor.white, dark: UIColor.black)
    static let card = adaptive(light: UIColor(white: 0.955, alpha: 1), dark: UIColor(white: 0.075, alpha: 1))
    static let cardRaised = adaptive(light: UIColor(white: 0.925, alpha: 1), dark: UIColor(white: 0.11, alpha: 1))
    static let hairline = adaptive(light: UIColor(white: 0, alpha: 0.09), dark: UIColor(white: 1, alpha: 0.12))
    static let strongLine = adaptive(light: UIColor(white: 0, alpha: 0.35), dark: UIColor(white: 1, alpha: 0.35))
    static let text = adaptive(light: UIColor.black, dark: UIColor.white)
    static let secondary = adaptive(light: UIColor(white: 0, alpha: 0.68), dark: UIColor(white: 1, alpha: 0.7))
    /// Small print. Still dark enough to read: at least 4.5:1 against the page and cards.
    static let tertiary = adaptive(light: UIColor(white: 0, alpha: 0.58), dark: UIColor(white: 1, alpha: 0.54))
    /// Solid fill for primary buttons/tags (black in Light, white in Dark) and the text on it.
    static let inverse = text
    static let inverseText = background

    static let uiBackground = UIColor { $0.userInterfaceStyle == .dark ? .black : .white }

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// Solid white pill with black text — Home's primary button.
struct MonoButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Mono.inverseText)
            .lineLimit(1)
            .padding(.vertical, 14)
            .padding(.horizontal, 24)          // breathing room so text never touches the edges
            .frame(maxWidth: .infinity)
            .background(Mono.inverse.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Ticket shapes shown as tabs on Home.
enum TicketShape: String, CaseIterable, Identifiable {
    case horizontal, vertical
    var id: String { rawValue }
    var title: String { self == .horizontal ? "Horizontal" : "Vertical" }
    var icon: String { self == .horizontal ? "rectangle" : "rectangle.portrait" }
    var styles: [TicketStyle] { TicketStyle.allCases.filter { $0.isPortrait == (self == .vertical) } }
}

struct CreateView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path: [TicketStyle] = []
    @State private var shape: TicketShape = .horizontal
    @State private var expanded: TicketStyle?
    @State private var appeared = false

    /// Expand/collapse: quick but soft, no bounce. Tab switch: a short cross-fade.
    private var expandAnimation: Animation? { reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.88) }
    private var tabAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.22) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Pick a ticket style")
                                .font(.system(.title2, weight: .semibold))
                                .foregroundStyle(Mono.text)
                            Text("Every style fills itself from your booking receipt, one ticket per seat.")
                                .font(.subheadline)
                                .foregroundStyle(Mono.secondary)
                        }

                        if let last = continueTarget {
                            Button {
                                model.select(last.id)
                                path.append(last.style)
                            } label: { continueCard(last) }
                                .buttonStyle(.plain)
                        }

                        Picker("Ticket shape", selection: $shape.animation(tabAnimation)) {
                            ForEach(TicketShape.allCases) { s in
                                Label("\(s.title) (\(s.styles.count))", systemImage: s.icon).tag(s)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.top, 4)

                        Text("STYLES")
                            .font(.caption.weight(.medium))
                            .tracking(2)
                            .foregroundStyle(Mono.tertiary)
                            .padding(.top, 4)

                        VStack(spacing: 12) {
                            ForEach(shape.styles) { style in
                                StyleRow(
                                    style: style,
                                    booking: model.previewBooking,
                                    poster: model.previewPoster,
                                    inUse: model.settings.defaultStyle == style,
                                    isExpanded: expanded == style,
                                    toggle: { toggle(style, proxy: proxy) },
                                    use: { use(style) }
                                )
                                .id(style)
                            }
                        }
                        .id(shape)   // fresh list per tab so the cross-fade is clean
                        .transition(.opacity)
                    }
                    .padding()
                    .padding(.bottom, 20)       // clear of the raised Create button
                }
                .background(Mono.background.ignoresSafeArea())
            }
            .navigationTitle("Create")
            .navigationDestination(for: TicketStyle.self) { _ in EditorView().modifier(StandardAppearance()) }
            .onChange(of: shape) { _, _ in expanded = nil }
            .onAppear {
                guard !appeared else { return }     // coming back keeps the tab you were on
                appeared = true
                shape = model.settings.defaultStyle.isPortrait ? .vertical : .horizontal
            }
            .modifier(MonoPage(title: "Create"))
        }
    }

    private func toggle(_ style: TicketStyle, proxy: ScrollViewProxy) {
        let opening = expanded != style
        withAnimation(expandAnimation) { expanded = opening ? style : nil }
        if opening {
            // After the row has opened, bring its preview into view.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.35)) { proxy.scrollTo(style, anchor: .top) }
            }
        }
    }

    /// "Use" starts a new ticket in that style (your saved tickets stay in My Tickets).
    private func use(_ style: TicketStyle) {
        model.startNew(style: style)
        path.append(style)
    }

    /// "Continue" only for a booking that has details but hasn't been saved to My Tickets yet.
    /// Saved bookings live in My Tickets, so nothing is left to continue.
    private var continueTarget: Booking? {
        model.bookingNeedsSave ? model.booking : nil
    }

    private func continueCard(_ b: Booking) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "ticket.fill")
                .font(.title3)
                .foregroundStyle(Mono.inverseText)
                .frame(width: 46, height: 46)
                .background(Mono.inverse, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text("Continue your tickets").font(.headline).foregroundStyle(Mono.text)
                Text(["Not saved yet", b.title, b.style.name].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Mono.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Mono.tertiary)
        }
        .padding(14)
        .background(Mono.cardRaised, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Mono.hairline, lineWidth: 1))
    }
}

/// One style as a bar (name + description). Tapping opens a full preview with a Use button.
struct StyleRow: View {
    @Environment(AppModel.self) private var model
    let style: TicketStyle
    let booking: Booking
    var poster: UIImage? = nil
    let inUse: Bool
    let isExpanded: Bool
    let toggle: () -> Void
    let use: () -> Void
    @State private var showingFull = false
    @State private var editingPalette = false
    @State private var draft: Int?            // colour option centred in the slider
    @State private var rowWidth: CGFloat = 330

    /// Tallest a preview may be in the list. Vertical styles (Film Festival) shrink to fit it.
    private static let maxPreviewHeight: CGFloat = 400

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: style.isPortrait ? "rectangle.portrait" : "rectangle")
                        .font(.title3.weight(.light))
                        .foregroundStyle(Mono.text)
                        .frame(width: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(style.name).font(.headline).foregroundStyle(Mono.text)
                            if inUse {
                                Text("DEFAULT")
                                    .font(.caption2.weight(.semibold))
                                    .tracking(1)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .overlay(Capsule().strokeBorder(Mono.secondary, lineWidth: 1))
                                    .foregroundStyle(Mono.secondary)
                            }
                        }
                        Text(style.blurb)
                            .font(.subheadline)
                            .foregroundStyle(Mono.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Mono.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(style.name). \(style.blurb)")
            .accessibilityHint(isExpanded ? "Hides the preview" : "Shows a preview")
            .accessibilityAddTraits(inUse ? AccessibilityTraits.isSelected : AccessibilityTraits())

            if isExpanded {
                VStack(spacing: 14) {
                    if editingPalette {
                        paletteSlider
                            .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        Text("Swipe to try each colour, or tap a ticket at the side. Save Palette makes it the colour for every new \(style.name) ticket.")
                            .font(.footnote)
                            .foregroundStyle(Mono.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    } else {
                        preview
                            .transition(.opacity)
                    }
                    // While editing, Save Palette grows to the left over the Use button,
                    // so a ticket can't be started before the colour is saved.
                    HStack(spacing: editingPalette ? 0 : 10) {
                        if !editingPalette {
                            Button(action: use) {
                                Text("Use \(style.name)").minimumScaleFactor(0.75)
                            }
                            .buttonStyle(MonoButtonStyle())
                            .transition(.asymmetric(
                                insertion: .opacity.animation(.easeOut(duration: 0.22).delay(0.2)),
                                removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .leading))
                                    .animation(.easeOut(duration: 0.18))
                            ))
                        }

                        Button {
                            if editingPalette { savePalette() } else { startEditing() }
                        } label: {
                            Label(editingPalette ? "Save Palette" : "Edit Palette",
                                  systemImage: editingPalette ? "checkmark" : "paintpalette")
                                .font(.callout.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize()
                                .foregroundStyle(editingPalette ? Mono.inverseText : Mono.text)
                                .padding(.vertical, 15)
                                .padding(.horizontal, 12)
                                .frame(maxWidth: .infinity)
                                .background(editingPalette ? Mono.inverse : Color.clear, in: Capsule())
                                .overlay(Capsule().strokeBorder(editingPalette ? Color.clear : Mono.strongLine, lineWidth: 1))
                                .contentShape(Capsule())
                                .contentTransition(.interpolate)
                        }
                        .buttonStyle(.plain)
                        .zIndex(1)   // grows over the fading Use button, never under it
                        .accessibilityHint(editingPalette ? "Keeps the colour in the middle of the slider" : "Shows every colour for this style")
                    }
                }
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { rowWidth = g.size.width }
                        .onChange(of: g.size.width) { _, w in rowWidth = w }
                })
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)),
                    removal: .opacity.animation(.easeOut(duration: 0.15))
                ))
            }
        }
        .background(isExpanded ? Mono.cardRaised : Mono.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(isExpanded ? Mono.strongLine : Mono.hairline, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .onChange(of: isExpanded) { _, open in if !open { editingPalette = false } }   // closing the card drops unsaved changes
        .sensoryFeedback(.selection, trigger: draft) { old, new in
            editingPalette && old != nil && new != nil && old != new
        }
        .fullScreenCover(isPresented: $showingFull) {
            FullTicketPreview(style: style, booking: previewBooking, poster: poster) {
                showingFull = false
                use()
            }
        }
    }

    // MARK: Palette editing

    /// Every colour this style offers: the four themes for Classic, else the style's palettes.
    private struct ColourOption: Identifiable {
        let id: Int
        let name: String
        let booking: Booking
    }

    private var options: [ColourOption] {
        var base = booking
        base.style = style
        if style.usesTheme {
            return TicketTheme.allCases.enumerated().map { i, theme in
                var b = base; b.theme = theme
                return ColourOption(id: i, name: theme.label, booking: b)
            }
        }
        return style.palettes.map { p in
            var b = base; b.palette = p.id
            return ColourOption(id: p.id, name: p.name, booking: b)
        }
    }

    /// The saved colour for this style, as an option id.
    private var savedOption: Int {
        style.usesTheme ? (TicketTheme.allCases.firstIndex(of: model.settings.defaultTheme) ?? 0)
                        : model.settings.defaultPalette(for: style)
    }

    /// One calm, no-bounce spring for everything that changes together.
    private static let editMotion = Animation.smooth(duration: 0.42)

    private func startEditing() {
        draft = savedOption          // set before the slider exists, so it opens on the saved colour
        withAnimation(Self.editMotion) { editingPalette = true }
    }

    private func savePalette() {
        let chosen = draft ?? savedOption
        if style.usesTheme {
            let all = TicketTheme.allCases
            model.settings.defaultTheme = all[min(max(chosen, 0), all.count - 1)]
        } else {
            model.settings.stylePalettes[style.rawValue] = chosen
        }
        model.saveSettings()
        withAnimation(Self.editMotion) { editingPalette = false }
    }

    /// One ticket per colour, swiped sideways; it snaps so one sits in the middle,
    /// with its neighbours peeking at the sides, slightly smaller and dimmer.
    private var paletteSlider: some View {
        let ratio = style.designSize.height / style.designSize.width
        let pageWidth = style.isPortrait ? Self.maxPreviewHeight / ratio : rowWidth * 0.8
        let pageHeight = pageWidth * ratio
        let side = max(0, (rowWidth + 28 - pageWidth) / 2)   // the slider reaches 14 pt past each side
        let opts = options
        let current = opts.first { $0.id == (draft ?? savedOption) } ?? opts[0]

        return VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(opts) { opt in
                        let b = opt.booking
                        let seat = b.seatList.first ?? Seat(row: "", seat: "")
                        TicketView(booking: b, seat: seat, number: b.ticketNumber(0, of: b.seatList.count), poster: poster)
                            .allowsHitTesting(false)
                            .frame(width: pageWidth, height: pageHeight)
                            .contentShape(Rectangle())
                            .onTapGesture { withAnimation(.smooth(duration: 0.4)) { draft = opt.id } }
                            .scrollTransition(.interactive, axis: .horizontal) { content, phase in
                                content
                                    .scaleEffect(phase.isIdentity ? 1 : 0.9)
                                    .opacity(phase.isIdentity ? 1 : 0.55)
                            }
                            .accessibilityLabel(opt.name)
                            .accessibilityAddTraits(opt.id == current.id ? .isSelected : [])
                            .id(opt.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, side, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))   // one ticket per swipe
            .scrollPosition(id: $draft, anchor: .center)
            .frame(height: pageHeight)

            .padding(.horizontal, -14)   // let neighbours peek right to the card's edges

            // Name and position of the colour in the middle.
            HStack(spacing: 8) {
                Text(current.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Mono.text)
                    .contentTransition(.opacity)
                HStack(spacing: 5) {
                    ForEach(opts) { opt in
                        Capsule()
                            .fill(opt.id == current.id ? Mono.text : Mono.tertiary)
                            .frame(width: opt.id == current.id ? 16 : 6, height: 6)
                    }
                }
                .accessibilityHidden(true)
            }
            .animation(.smooth(duration: 0.3), value: current.id)
        }
    }

    private var previewBooking: Booking {
        var b = booking
        b.style = style
        b.palette = model.settings.defaultPalette(for: style)
        return b
    }

    /// The whole ticket, never taller than `maxPreviewHeight`; tap it to see it full screen.
    private var preview: some View {
        let b = previewBooking
        let seat = b.seatList.first ?? Seat(row: "", seat: "")
        let ratio = style.designSize.width / style.designSize.height
        let maxWidth = style.isPortrait ? Self.maxPreviewHeight * ratio : .infinity
        return Button { showingFull = true } label: {
            TicketView(booking: b, seat: seat, number: b.ticketNumber(0, of: b.seatList.count), poster: poster)
                .allowsHitTesting(false)
                .frame(maxWidth: maxWidth)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.black.opacity(0.55), in: Circle())
                        .padding(6)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Preview of \(style.name)")
        .accessibilityHint("Opens the ticket full size")
    }
}

/// One style's sample ticket as large as the screen allows, with "Use" and Close.
struct FullTicketPreview: View {
    let style: TicketStyle
    let booking: Booking
    var poster: UIImage?
    let use: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 18) {
                HStack {
                    Text(style.name)
                        .font(.headline)
                        .foregroundStyle(.white)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.white.opacity(0.14), in: Circle())
                    }
                    .accessibilityLabel("Close")
                }

                GeometryReader { geo in
                    let ratio = style.designSize.width / style.designSize.height
                    let width = min(geo.size.width, geo.size.height * ratio)
                    let seat = booking.seatList.first ?? Seat(row: "", seat: "")
                    TicketView(booking: booking, seat: seat, number: booking.ticketNumber(0, of: booking.seatList.count), poster: poster)
                        .frame(width: width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("\(style.name) ticket, full size")
                }

                Button(action: use) { Text("Use \(style.name)") }
                    .buttonStyle(MonoButtonStyle())
                    .colorScheme(.dark)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
    }
}
