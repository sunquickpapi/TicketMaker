import UIKit
import SwiftUI
import CoreText
import UserNotifications

@main
struct TicketMakerApp: App {
    @State private var model = AppModel.shared

    init() {
        FontLoader.registerBundledFonts()
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        // Tab bar matches the black-and-white pages and follows Light/Dark:
        // white bar + black selected items in Light, black bar + white selected items in Dark.
        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? .black : .white }
        bar.shadowColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 0, alpha: 0.09) }
        let dim = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.45) : UIColor(white: 0, alpha: 0.4) }
        for item in [bar.stackedLayoutAppearance, bar.inlineLayoutAppearance, bar.compactInlineLayoutAppearance] {
            item.normal.iconColor = dim
            item.normal.titleTextAttributes = [.foregroundColor: dim]
            item.selected.iconColor = .label
            item.selected.titleTextAttributes = [.foregroundColor: UIColor.label]
        }
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Color(hex: 0x9C1D33))
        }
    }
}

/// Registers the .ttf files shipped in the app (Rye, VT323, Great Vibes) at launch,
/// so no Info.plist font list is needed.
enum FontLoader {
    static func registerBundledFonts() {
        var urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
        urls += Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? []
        for url in Set(urls) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

/// Custom fonts with a system fallback if a font is missing.
enum TicketFont {
    static func rye(_ size: CGFloat) -> Font { custom("Rye-Regular", size, fallback: .system(size: size, weight: .black, design: .serif)) }
    static func pixel(_ size: CGFloat) -> Font { custom("VT323-Regular", size, fallback: .system(size: size * 0.8, weight: .regular, design: .monospaced)) }
    static func script(_ size: CGFloat) -> Font { custom("GreatVibes-Regular", size, fallback: .system(size: size * 0.7, weight: .regular, design: .serif).italic()) }
    static func times(_ size: CGFloat) -> Font { custom("TimesNewRomanPSMT", size, fallback: .system(size: size, design: .serif)) }

    private static func custom(_ name: String, _ size: CGFloat, fallback: Font) -> Font {
        UIFont(name: name, size: size) != nil ? .custom(name, fixedSize: size) : fallback
    }
}
