import UIKit
import SwiftUI

/// One admission ticket, drawn with Canvas so the same drawing is used
/// on screen and when rendering the PNG.
struct TicketArt: View {
    let booking: Booking
    let seat: Seat
    let number: String

    static let aspect: CGFloat = 0.48   // height / width

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
            TicketDrawer(booking: booking, seat: seat, number: number).draw(in: ctx, size: size)
        }
        .aspectRatio(1 / TicketArt.aspect, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        let L = booking.lang.strings
        return "Ticket for \(booking.title), \(booking.dateParts?.text ?? "") \(booking.timeText), \(L.row) \(seat.row), \(L.seat) \(seat.seat)"
    }

    /// Transparent PNG-ready image, 1600 px wide.
    @MainActor
    static func render(_ booking: Booking, seat: Seat, number: String, width: CGFloat = 1600) -> UIImage? {
        let view = TicketArt(booking: booking, seat: seat, number: number)
            .frame(width: width, height: width * aspect)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.isOpaque = false
        return renderer.uiImage
    }
}

// MARK: - Drawing

private struct TicketDrawer {
    let booking: Booking
    let seat: Seat
    let number: String

    private static let huge = CGSize(width: 100_000, height: 100_000)

    private func slab(_ z: CGFloat, _ w: Font.Weight) -> Font { .system(size: z, weight: w, design: .serif) }
    private func cond(_ z: CGFloat, _ w: Font.Weight) -> Font { .system(size: z, weight: w).width(.condensed) }

    func draw(in context: GraphicsContext, size: CGSize) {
        let ctx = context
        let T = booking.theme
        let L = booking.lang.strings
        let w = size.width, h = size.height, s = w / 950
        let b = 26 * s, r = 40 * s, li = b + 12 * s
        let aw = w * 0.085, sw = w * 0.15
        let xa = li + aw, xs = w - li - sw, nr = 11 * s
        let ih = h - 2 * li

        // Resolve text in the ticket's ink, shrinking until it fits the width.
        func text(_ str: String, _ font: Font, tracking: CGFloat = 0) -> GraphicsContext.ResolvedText {
            ctx.resolve(Text(str).font(font).tracking(tracking).foregroundColor(T.ink))
        }
        func fit(_ str: String, size maxSize: CGFloat, width maxW: CGFloat, min minSize: CGFloat,
                 tracking: CGFloat = 0, font: (CGFloat) -> Font) -> (text: GraphicsContext.ResolvedText, size: CGSize, z: CGFloat) {
            var z = maxSize
            var t = text(str, font(z), tracking: tracking)
            var m = t.measure(in: TicketDrawer.huge)
            let step = Swift.max(0.5, maxSize / 60)
            while z > minSize && m.width > maxW {
                z -= step
                t = text(str, font(z), tracking: tracking)
                m = t.measure(in: TicketDrawer.huge)
            }
            return (t, m, z)
        }

        // Paper and border
        let outer = ticketPath(CGRect(x: 0, y: 0, width: w, height: h), r: r, notches: [xa, xs], nr: nr)
        ctx.fill(outer, with: .color(T.border))
        let inner = ticketPath(CGRect(x: b, y: b, width: w - 2 * b, height: h - 2 * b), r: r - 6 * s, notches: [], nr: 0)
        ctx.fill(inner, with: .radialGradient(Gradient(colors: [T.panel, T.panel2]),
                                             center: CGPoint(x: w / 2, y: h / 2), startRadius: 10, endRadius: w * 0.6))
        do {
            var paper = ctx
            paper.clip(to: inner)
            var rng = SeededRandom(seed: 42)
            for _ in 0..<260 {
                let rect = CGRect(x: rng.next() * w, y: rng.next() * h, width: (1 + rng.next() * 2) * s, height: (1 + rng.next() * 2) * s)
                paper.fill(Path(rect), with: .color(T.speck))
            }
        }
        let lineStyle = StrokeStyle(lineWidth: 2.4 * s)
        ctx.stroke(ticketPath(CGRect(x: li, y: li, width: w - 2 * li, height: ih), r: r - 12 * s, notches: [], nr: 0),
                   with: .color(T.ink), style: lineStyle)

        // Dividers
        let hy = li + ih * 0.6
        let mw = xs - xa, c1 = xa + mw * 0.52, c2 = xa + mw * 0.76
        var grid = Path()
        for x in [xa, xs] { grid.move(to: CGPoint(x: x, y: li)); grid.addLine(to: CGPoint(x: x, y: li + ih)) }
        grid.move(to: CGPoint(x: xa, y: hy)); grid.addLine(to: CGPoint(x: xs, y: hy))
        for x in [c1, c2] { grid.move(to: CGPoint(x: x, y: hy)); grid.addLine(to: CGPoint(x: x, y: li + ih)) }
        ctx.stroke(grid, with: .color(T.ink), style: lineStyle)

        // Left strip: ★ ADMIT ONE ★ (reads bottom to top)
        let admit = "★  \(booking.admitText(for: seat).uppercased())  ★"
        let ad = fit(admit, size: 30 * s, width: ih * 0.82, min: 8 * s, tracking: 2 * s) { slab($0, .bold) }
        var strip = ctx
        strip.translateBy(x: xa - aw / 2, y: li + ih / 2)
        strip.rotate(by: .degrees(-90))
        strip.draw(ad.text, at: .zero, anchor: .center)

        // Stub: ticket number (reads top to bottom)
        let no = fit(number, size: Swift.min(84 * s, sw * 0.62), width: ih * 0.86, min: 10 * s, tracking: 5 * s) { cond($0, .medium) }
        var stub = ctx
        stub.translateBy(x: xs + sw / 2, y: li + ih / 2)
        stub.rotate(by: .degrees(90))
        stub.draw(no.text, at: .zero, anchor: .center)

        // Top block: heading, stars, movie title, info line, invited-by line.
        // Everything is laid out at scale k; if the block is taller than the space
        // above the divider (minus a margin), k shrinks until it fits.
        let mc = xa + mw / 2, topH = hy - li
        let head = booking.heading.uppercased(), sub = booking.title.uppercased(), info = booking.infoLine
        let invite = booking.invitedLine(for: seat).uppercased()
        let margin = 14 * s                         // clear space above the divider and below the frame line

        typealias Line = (text: GraphicsContext.ResolvedText, size: CGSize, z: CGFloat)
        func layout(_ k: CGFloat) -> (hd: Line?, sb: Line?, inf: Line?, invt: Line?, gap: CGFloat, starH: CGFloat, total: CGFloat) {
            let gap = 8 * s * k, starH = 34 * s * k
            let hd = head.isEmpty ? nil : fit(head, size: 72 * s * k, width: mw * 0.88, min: 12 * s, tracking: 1 * s) { slab($0, .heavy) }
            let sb = sub.isEmpty ? nil : fit(sub, size: 50 * s * k, width: mw * 0.88, min: 10 * s, tracking: 1 * s) { cond($0, .light) }
            let inf = info.isEmpty ? nil : fit(info, size: 19 * s * max(k, 0.85), width: mw * 0.88, min: 7 * s, tracking: 2 * s) { cond($0, .medium) }
            let invt = invite.isEmpty ? nil : fit(invite, size: 17 * s * max(k, 0.85), width: mw * 0.88, min: 7 * s, tracking: 2 * s) { cond($0, .regular) }
            var total = starH
            if let hd { total += hd.size.height * 0.9 + gap }
            if let sb { total += gap + sb.size.height * 0.9 }
            if let inf { total += gap + inf.size.height }
            if let invt { total += gap * 0.6 + invt.size.height }
            return (hd, sb, inf, invt, gap, starH, total)
        }
        var k: CGFloat = 1
        var L1 = layout(k)
        while L1.total > topH - margin * 2 && k > 0.6 {
            k -= 0.05
            L1 = layout(k)
        }
        let gap = L1.gap, starH = L1.starH
        var cy = li + max(margin, (topH - L1.total) / 2)
        if let hd = L1.hd {
            ctx.draw(hd.text, at: CGPoint(x: mc, y: cy + hd.size.height * 0.45), anchor: .center)
            cy += hd.size.height * 0.9 + gap
        }
        for i in -1...1 {
            ctx.fill(star(center: CGPoint(x: mc + CGFloat(i) * 50 * s * k, y: cy + starH / 2), radius: 17 * s * k), with: .color(T.ink))
        }
        cy += starH
        if let sb = L1.sb {
            cy += gap
            ctx.draw(sb.text, at: CGPoint(x: mc, y: cy + sb.size.height * 0.45), anchor: .center)
            cy += sb.size.height * 0.9
        }
        if let inf = L1.inf {
            cy += gap
            ctx.draw(inf.text, at: CGPoint(x: mc, y: cy + inf.size.height / 2), anchor: .center)
            cy += inf.size.height
        }
        if let invt = L1.invt {
            cy += gap * 0.6
            ctx.draw(invt.text, at: CGPoint(x: mc, y: cy + invt.size.height / 2), anchor: .center)
        }

        // Bottom row: date + time | row | seat
        let bh = li + ih - hy, cw1 = c1 - xa, ccx = xa + cw1 / 2
        if let dp = booking.dateParts {
            let supProbe = dp.ordinal.isEmpty ? nil : text(dp.ordinal, slab(14 * s, .bold))
            let supW = supProbe?.measure(in: TicketDrawer.huge).width ?? 0
            let dt = fit(dp.text, size: 26 * s, width: cw1 * 0.82 - supW, min: 8 * s) { slab($0, .bold) }
            let dx = ccx - supW / 2
            let dy = hy + bh * 0.32
            ctx.draw(dt.text, at: CGPoint(x: dx, y: dy), anchor: .center)
            if !dp.ordinal.isEmpty {
                let sup = text(dp.ordinal, slab(dt.z * 0.55, .bold))
                ctx.draw(sup, at: CGPoint(x: dx + dt.size.width / 2 + 2 * s, y: dy - dt.size.height * 0.3), anchor: .leading)
            }
        }
        let tm = booking.timeText
        if !tm.isEmpty {
            let tt = fit(tm, size: 40 * s, width: cw1 * 0.8, min: 9 * s, tracking: 2 * s) { slab($0, .bold) }
            ctx.draw(tt.text, at: CGPoint(x: ccx, y: hy + bh * 0.72), anchor: .center)
        }
        for (label, value, a, z) in [(L.row, seat.row, c1, c2), (L.seat, seat.seat, c2, xs)] {
            let m = (a + z) / 2, cw = z - a
            let lt = fit(label.uppercased(), size: 24 * s, width: cw * 0.8, min: 8 * s, tracking: 1 * s) { slab($0, .bold) }
            ctx.draw(lt.text, at: CGPoint(x: m, y: hy + bh * 0.3), anchor: .center)
            let val = value.isEmpty ? "—" : value.uppercased()
            let vt = fit(val, size: 46 * s, width: cw * 0.8, min: 9 * s) { slab($0, .bold) }
            ctx.draw(vt.text, at: CGPoint(x: m, y: hy + bh * 0.7), anchor: .center)
        }
    }

    // MARK: Shapes

    /// Rectangle with concave (scooped) corners and optional half-circle notches
    /// cut into the top and bottom edges at the given x positions.
    private func ticketPath(_ rect: CGRect, r: CGFloat, notches: [CGFloat], nr: CGFloat) -> Path {
        let x = rect.minX, y = rect.minY, w = rect.width, h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: x + r, y: y))
        for nx in notches {
            p.addLine(to: CGPoint(x: nx - nr, y: y))
            arc(&p, CGPoint(x: nx, y: y), nr, .pi, 0)
        }
        p.addLine(to: CGPoint(x: x + w - r, y: y))
        arc(&p, CGPoint(x: x + w, y: y), r, .pi, .pi / 2)
        p.addLine(to: CGPoint(x: x + w, y: y + h - r))
        arc(&p, CGPoint(x: x + w, y: y + h), r, .pi * 1.5, .pi)
        for nx in notches.reversed() {
            p.addLine(to: CGPoint(x: nx + nr, y: y + h))
            arc(&p, CGPoint(x: nx, y: y + h), nr, 0, -.pi)
        }
        p.addLine(to: CGPoint(x: x + r, y: y + h))
        arc(&p, CGPoint(x: x, y: y + h), r, 0, -.pi / 2)
        p.addLine(to: CGPoint(x: x, y: y + r))
        arc(&p, CGPoint(x: x, y: y), r, .pi / 2, 0)
        p.closeSubpath()
        return p
    }

    /// Adds an arc as short line segments, sweeping from a0 to a1 (radians, y pointing down).
    private func arc(_ p: inout Path, _ c: CGPoint, _ radius: CGFloat, _ a0: Double, _ a1: Double) {
        guard radius > 0 else { return }
        let steps = 18
        for i in 0...steps {
            let a = a0 + (a1 - a0) * Double(i) / Double(steps)
            p.addLine(to: CGPoint(x: c.x + radius * CGFloat(cos(a)), y: c.y + radius * CGFloat(sin(a))))
        }
    }

    private func star(center: CGPoint, radius: CGFloat) -> Path {
        var p = Path()
        for i in 0..<10 {
            let rr = i % 2 == 0 ? radius : radius * 0.42
            let a = Double(i) * .pi / 5
            let pt = CGPoint(x: center.x + rr * CGFloat(sin(a)), y: center.y - rr * CGFloat(cos(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

/// Small deterministic random generator so the paper texture never flickers.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 6364136223846793005 &+ 1 }
    mutating func next() -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return CGFloat(state >> 11) / CGFloat(1 << 53)
    }
}
