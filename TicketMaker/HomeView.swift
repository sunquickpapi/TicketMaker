import UIKit
import SwiftUI

// MARK: - Root: loading screen, then the four tabs

enum AppTab: Hashable { case create, tickets, discover, friends, settings }

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @State private var showSplash = true
    @State private var tab: AppTab = .create
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                HomeView()
                    .tabItem { Label("Create", systemImage: "ticket") }
                    .tag(AppTab.create)
                MyTicketsView(tab: $tab)
                    .tabItem { Label("My Tickets", systemImage: "rectangle.stack") }
                    .badge(model.upcomingSessions.count)
                    .tag(AppTab.tickets)
                DiscoverView()
                    .tabItem { Label("Discover", systemImage: "popcorn") }
                    .tag(AppTab.discover)
                FriendsView(tab: $tab)
                    .tabItem { Label("Friends", systemImage: "person.2") }
                    .tag(AppTab.friends)
                NavigationStack { SettingsView() }
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                    .tag(AppTab.settings)
            }
            .tint(Mono.text)
            .environment(\.systemColorScheme, systemScheme)
            .onChange(of: model.bookings) { _, _ in model.save() }
            // A tapped "How was it?" reminder: go to My Tickets, which opens the page.
            .onChange(of: model.openNight, initial: true) { _, id in if id != nil { tab = .tickets } }
            .onChange(of: model.openFriend, initial: true) { _, id in if id != nil { tab = .friends } }

            if showSplash {
                SplashView()
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .task {
            // Loading screen stays for 3 seconds, then fades into Home.
            try? await Task.sleep(for: .seconds(SplashView.duration))
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.6)) { showSplash = false }
        }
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

/// Black-and-white page look shared by Create, My Tickets, Discover and Settings (follows Light/Dark).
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

// MARK: - Home: choose a style

/// Neutral black-and-white palette for the main pages, so the coloured ticket styles stand out.
/// Follows the iPhone's Light/Dark setting: black page + white text in Dark, white page + black text in Light.
enum Mono {
    static let background = adaptive(light: UIColor.white, dark: UIColor.black)
    static let card = adaptive(light: UIColor(white: 0.955, alpha: 1), dark: UIColor(white: 0.075, alpha: 1))
    static let cardRaised = adaptive(light: UIColor(white: 0.925, alpha: 1), dark: UIColor(white: 0.11, alpha: 1))
    static let hairline = adaptive(light: UIColor(white: 0, alpha: 0.09), dark: UIColor(white: 1, alpha: 0.12))
    static let strongLine = adaptive(light: UIColor(white: 0, alpha: 0.35), dark: UIColor(white: 1, alpha: 0.35))
    static let text = adaptive(light: UIColor.black, dark: UIColor.white)
    static let secondary = adaptive(light: UIColor(white: 0, alpha: 0.6), dark: UIColor(white: 1, alpha: 0.6))
    static let tertiary = adaptive(light: UIColor(white: 0, alpha: 0.4), dark: UIColor(white: 1, alpha: 0.35))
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

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path: [TicketStyle] = []
    @State private var shape: TicketShape = .horizontal
    @State private var expanded: TicketStyle?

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
                }
                .background(Mono.background.ignoresSafeArea())
            }
            .navigationTitle("Ticket Maker")
            .navigationDestination(for: TicketStyle.self) { _ in EditorView().modifier(StandardAppearance()) }
            .onChange(of: shape) { _, _ in expanded = nil }
            .onAppear { shape = model.settings.defaultStyle.isPortrait ? .vertical : .horizontal }
            .modifier(MonoPage(title: "Ticket Maker"))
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
                    preview
                    Button(action: use) {
                        Text("Use \(style.name)")
                    }
                    .buttonStyle(MonoButtonStyle())
                }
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
        .fullScreenCover(isPresented: $showingFull) {
            FullTicketPreview(style: style, booking: previewBooking, poster: poster) {
                showingFull = false
                use()
            }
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
