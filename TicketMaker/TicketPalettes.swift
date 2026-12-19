import SwiftUI

// MARK: - Palettes for Admit One, Express, VIP Movie Pass and Film Festival
//
// Classic uses `TicketTheme` (four colours). The other styles each keep their own look and
// get three palettes that suit it. Option 0 is today's colours, so existing tickets
// (palette 0) look as before. Film Festival's palettes are card stocks: the movie poster
// fills its top panel, so the colour changes the card, title and ink instead.

struct TicketPalette: Identifiable, Equatable {
    let id: Int
    let name: String
    // Admit One
    var paper = Color(hex: 0xFFFFFF)
    var ink = Color(hex: 0x111111)
    // Express
    var band = Color(hex: 0x2D5D8E)
    // VIP Movie Pass
    var base = Color(hex: 0xF7D6DE)
    var side = Color(hex: 0xF3C3CF)
    var edge = Color(hex: 0xE59CB0)
    var stripeA = Color(hex: 0xF0B7C5)
    var stripeB = Color(hex: 0xF9E1E7)
    // Film Festival (card stock; `ink` is the body text)
    var card = Color(hex: 0xD8C3A5)
    var accent = Color(hex: 0x7A4A30)      // title, "You're invited to", invited line
    var panel = Color(hex: 0x2F6B68)       // behind the clapperboard art until the poster loads
    var glow = 0.25                        // soft light on the card
}

extension TicketStyle {
    var palettes: [TicketPalette] {
        switch self {
        case .admitOne:
            [TicketPalette(id: 0, name: "Black & white", paper: Color(hex: 0xFFFFFF), ink: Color(hex: 0x111111)),
             TicketPalette(id: 1, name: "Reverse", paper: Color(hex: 0x141414), ink: Color(hex: 0xF5F2EA)),
             TicketPalette(id: 2, name: "Carnival red", paper: Color(hex: 0xFBF6EC), ink: Color(hex: 0xB3202A))]
        case .express:
            [TicketPalette(id: 0, name: "Blue line", band: Color(hex: 0x2D5D8E)),
             TicketPalette(id: 1, name: "Green line", band: Color(hex: 0x2E7D4F)),
             TicketPalette(id: 2, name: "Red line", band: Color(hex: 0xB23A3A))]
        case .vipPass:
            [TicketPalette(id: 0, name: "Pink", ink: Color(hex: 0x151515),
                           base: Color(hex: 0xF7D6DE), side: Color(hex: 0xF3C3CF), edge: Color(hex: 0xE59CB0),
                           stripeA: Color(hex: 0xF0B7C5), stripeB: Color(hex: 0xF9E1E7)),
             TicketPalette(id: 1, name: "Gold", ink: Color(hex: 0x2A2112),
                           base: Color(hex: 0xF4E9CF), side: Color(hex: 0xEEDDB0), edge: Color(hex: 0xC9A44C),
                           stripeA: Color(hex: 0xE2C67F), stripeB: Color(hex: 0xF8F0DC)),
             TicketPalette(id: 2, name: "Midnight", ink: Color(hex: 0xF1DFA8),
                           base: Color(hex: 0x1E1E22), side: Color(hex: 0x2A2A30), edge: Color(hex: 0x4A4A52),
                           stripeA: Color(hex: 0x33333A), stripeB: Color(hex: 0x1A1A1D))]
        case .festival:
            [TicketPalette(id: 0, name: "Kraft", ink: Color(hex: 0x1C1712),
                           card: Color(hex: 0xD8C3A5), accent: Color(hex: 0x7A4A30), panel: Color(hex: 0x2F6B68), glow: 0.25),
             TicketPalette(id: 1, name: "Ivory", ink: Color(hex: 0x1C1712),
                           card: Color(hex: 0xF2EADB), accent: Color(hex: 0x7A1F2B), panel: Color(hex: 0x7A1F2B), glow: 0.35),
             TicketPalette(id: 2, name: "Noir", ink: Color(hex: 0xEDE6D6),
                           card: Color(hex: 0x1B1A18), accent: Color(hex: 0xC9A45C), panel: Color(hex: 0x3B3428), glow: 0.05)]
        case .classic:
            []
        }
    }

    /// Admit One, Express, VIP and Film Festival choose a palette; Classic chooses a theme.
    var hasPalettes: Bool { !palettes.isEmpty }

    /// The palette at `index`, kept in range (an unknown index falls back to today's colours).
    func palette(_ index: Int) -> TicketPalette {
        let list = palettes
        guard !list.isEmpty else { return TicketPalette(id: 0, name: "") }
        return list[min(max(index, 0), list.count - 1)]
    }
}

extension Booking {
    var currentPalette: TicketPalette { style.palette(palette) }

    /// The colour's name for this ticket: its palette, or the theme for Classic.
    var colourName: String { style.hasPalettes ? currentPalette.name : theme.label }

    /// The ticket's main colour, for small things drawn around it (poster placeholder, Wall cards).
    var accentColour: Color {
        switch style {
        case .admitOne: currentPalette.ink
        case .express: currentPalette.band
        case .vipPass: currentPalette.edge
        case .festival: currentPalette.accent
        case .classic: theme.border
        }
    }

    /// A colour that reads on top of `accentColour`.
    var accentText: Color {
        switch style {
        case .admitOne: currentPalette.paper
        case .express: .white
        case .vipPass: currentPalette.base
        case .festival: currentPalette.card
        case .classic: theme.panel
        }
    }
}

/// What a palette looks like in a swatch: paper and ink split diagonally (Admit One),
/// the band colour (Express), the stripes (VIP), or card and title colour (Film Festival).
struct PaletteFill: View {
    let style: TicketStyle
    let palette: TicketPalette

    var body: some View {
        switch style {
        case .admitOne:
            ZStack {
                palette.paper
                DiagonalHalf().fill(palette.ink)
            }
        case .express:
            palette.band
        case .vipPass:
            Canvas { ctx, size in
                var x: CGFloat = 0
                var flip = false
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 6, height: size.height)),
                             with: .color(flip ? palette.stripeB : palette.stripeA))
                    x += 6
                    flip.toggle()
                }
            }
            .background(palette.base)
        case .festival:
            ZStack {
                palette.card
                DiagonalHalf().fill(palette.accent)
            }
        case .classic:
            Color.clear
        }
    }
}

/// The lower-right half of a rectangle, split corner to corner.
struct DiagonalHalf: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
        }
    }
}
