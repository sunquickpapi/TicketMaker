import SwiftUI

// MARK: - The round Create button in the middle of the tab bar
//
// The bar itself stays Apple's own TabView bar (glass on iOS 26). Its middle item is left blank and
// this button sits on top of it, standing a little above the bar.

/// Pages that use the whole screen (the editor, Movie night) hide the tab bar; the button goes with it.
@Observable
final class TabBarState {
    static let shared = TabBarState()
    private var coveredBy: Set<UUID> = []
    /// The editor is on screen.
    var editorOpen = false

    var isHidden: Bool { !coveredBy.isEmpty }
    func cover(_ id: UUID) { coveredBy.insert(id) }
    func uncover(_ id: UUID) { coveredBy.remove(id) }
    /// Back on Home, where nothing covers the bar.
    func reset() { coveredBy = [] }
}

private struct HidesTabBar: ViewModifier {
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .toolbar(.hidden, for: .tabBar)
            .onAppear { TabBarState.shared.cover(id) }
            .onDisappear { TabBarState.shared.uncover(id) }
    }
}

extension View {
    /// Hides the tab bar and the Create button on this page. Use instead of `.toolbar(.hidden, for: .tabBar)`.
    func hidesTabBar() -> some View { modifier(HidesTabBar()) }
}

/// The app's own colours, as on the loading screen.
enum Brand {
    static let maroon = Color(hex: 0x9C1D33)
    static let cream = Color(hex: 0xF6E5C9)
}

/// Maroon with a cream ticket; the colours swap while the Create page is open.
struct CreateButton: View {
    let isSelected: Bool
    let action: () -> Void
    static let size: CGFloat = 60

    /// The glass bar gives longer names more room, so its middle slot sits a little right of centre.
    static var slotOffset: CGFloat {
        if #available(iOS 26.0, *) { return 6.5 } else { return 0 }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fill: Color { isSelected ? Brand.cream : Brand.maroon }
    private var icon: Color { isSelected ? Brand.maroon : Brand.cream }

    var body: some View {
        Button(action: action) {
            Image(systemName: "ticket.fill")
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(icon)
                .frame(width: Self.size, height: Self.size)
                .modifier(GlossyCircle(fill: fill))
                .contentShape(Circle())
        }
        .buttonStyle(CreateButtonStyle())
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: isSelected)
        .sensoryFeedback(.selection, trigger: isSelected) { _, now in now }
        .accessibilityLabel("Create")
        .accessibilityHint("Makes tickets from a booking receipt")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Apple's own glass, tinted, on iOS 26; a glossy circle drawn by hand before that.
private struct GlossyCircle: ViewModifier {
    let fill: Color

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.tint(fill).interactive(), in: .circle)
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
        } else {
            content
                .background {
                    Circle().fill(fill)
                        .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: .center)))
                        .overlay(Circle().strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                }
                .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
        }
    }
}

private struct CreateButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
