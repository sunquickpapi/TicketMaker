import SwiftUI

// MARK: - Palettes for Admit One, Express and VIP Movie Pass
//
// Classic and Film Festival use `TicketTheme` (four colours). The other three styles each
// keep their own look and get three palettes that suit it. Option 0 is today's colours,
// so existing tickets (palette 0) look exactly as before.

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
        case .classic, .festival:
            []
        }
    }

    /// Admit One, Express and VIP choose a palette; Classic and Film Festival choose a theme.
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

    /// The colour's name for this ticket: a palette for Admit One / Express / VIP, else the theme.
    var colourName: String { style.hasPalettes ? currentPalette.name : theme.label }

    /// The ticket's main colour, for small things drawn around it (poster placeholder, Wall cards).
    var accentColour: Color {
        switch style {
        case .admitOne: currentPalette.ink
        case .express: currentPalette.band
        case .vipPass: currentPalette.edge
        case .classic, .festival: theme.border
        }
    }

    /// A colour that reads on top of `accentColour`.
    var accentText: Color {
        switch style {
        case .admitOne: currentPalette.paper
        case .express: .white
        case .vipPass: currentPalette.base
        case .classic, .festival: theme.panel
        }
    }
}

/// What a palette looks like in a swatch: paper and ink split diagonally (Admit One),
/// the band colour (Express), or the stripes (VIP).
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
        case .classic, .festival:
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
