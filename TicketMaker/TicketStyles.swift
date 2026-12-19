import UIKit
import SwiftUI

// MARK: - One ticket, any style

/// Shows one ticket in the booking's chosen style, scaled to the width it's given.
struct TicketView: View {
    let booking: Booking
    let seat: Seat
    let number: String
    var poster: UIImage? = nil

    var body: some View {
        FitToWidth(design: booking.style.designSize) {
            TicketView.content(booking, seat: seat, number: number, poster: poster)
        }
        .accessibilityElement()
        .accessibilityLabel("\(booking.style.name) ticket for \(booking.title), \(booking.lang.strings.row) \(seat.row), \(booking.lang.strings.seat) \(seat.seat)")
    }

    /// The ticket at its design size (points).
    @ViewBuilder
    static func content(_ b: Booking, seat: Seat, number: String, poster: UIImage? = nil) -> some View {
        let size = b.style.designSize
        let t = TicketData(b: b, seat: seat, number: number, poster: b.usePoster ? poster : nil)
        Group {
            switch b.style {
            case .classic: TicketArt(booking: b, seat: seat, number: number)
            case .admitOne: AdmitOneTicket(t: t)
            case .express: ExpressTicket(t: t)
            case .vipPass: VipPassTicket(t: t)
            case .festival: FestivalTicket(t: t)
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.dynamicTypeSize, .large)   // ticket text never follows Dynamic Type
    }

    /// Transparent PNG: 1600 px wide for landscape styles, 900 px wide for the tall one.
    @MainActor
    static func render(_ b: Booking, seat: Seat, number: String, poster: UIImage? = nil) -> UIImage? {
        let size = b.style.designSize
        let renderer = ImageRenderer(content: content(b, seat: seat, number: number, poster: poster))
        renderer.scale = (b.style.isPortrait ? 900 : 1600) / size.width
        renderer.isOpaque = false
        return renderer.uiImage
    }
}

/// Lays out content at a fixed design size and scales it to fit the available width.
struct FitToWidth<Content: View>: View {
    let design: CGSize
    @ViewBuilder let content: Content

    var body: some View {
        Color.clear
            .aspectRatio(design.width / design.height, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                GeometryReader { g in
                    content
                        .frame(width: design.width, height: design.height)
                        .scaleEffect(g.size.width / design.width, anchor: .topLeading)
                }
            }
    }
}

/// Values every style needs, worked out once.
struct TicketData {
    let b: Booking
    let seat: Seat
    let number: String
    var poster: UIImage? = nil
    var L: LangStrings { b.lang.strings }
    var titleUpper: String { b.title.isEmpty ? L.heading : b.title.uppercased() }
    var title: String { b.title.isEmpty ? L.heading.capitalized : b.title }
    var hall: String { b.hallNumber.isEmpty ? "—" : b.hallNumber }
    var row: String { seat.row.isEmpty ? "—" : seat.row }
    var seatNo: String { seat.seat.isEmpty ? "—" : seat.seat }
    var seatCode: String { seat.code }
    /// First screen tag, e.g. "Atmos / Infinity Vision" → "ATMOS"; falls back to ticket type.
    var screenShort: (label: String, value: String) {
        let first = b.screen.components(separatedBy: "/").first?.trimmingCharacters(in: .whitespaces) ?? ""
        if !first.isEmpty { return (L.screen, first.uppercased()) }
        return (L.type, (b.ticketType.isEmpty ? "2D" : b.ticketType).uppercased())
    }
    var time: String { b.hasTime ? b.formatted("h:mm a").uppercased() : "" }
    var barcodeText: String { number.filter(\.isNumber) + seatCode }
}

// MARK: - Shared pieces

extension Font {
    /// Condensed sans, standing in for Oswald.
    static func cond(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight).width(.condensed)
    }
}

extension View {
    /// Rotates a run of text by ±90° and gives it the rotated footprint.
    func vertical(_ angle: Angle, length: CGFloat, thickness: CGFloat) -> some View {
        frame(width: length, height: thickness)
            .rotationEffect(angle)
            .frame(width: thickness, height: length)
    }
}

/// Decorative barcode, stable for a given text.
struct Barcode: View {
    let text: String
    var vertical = false
    var color: Color = Color(hex: 0x151515)

    var body: some View {
        Canvas { ctx, size in
            var rng = SeededRandom(seed: Barcode.seed(text))
            let length = vertical ? size.height : size.width
            var x: CGFloat = 0
            while true {
                let w = CGFloat(1 + Int(rng.next() * 4))
                if x + w > length { break }
                let rect = vertical ? CGRect(x: 0, y: x, width: size.width, height: w)
                                    : CGRect(x: x, y: 0, width: w, height: size.height)
                ctx.fill(Path(rect), with: .color(color))
                x += w + 1 + CGFloat(Int(rng.next() * 3))
            }
        }
    }

    static func seed(_ s: String) -> UInt64 {
        var h: UInt64 = 5381
        for b in s.utf8 { h = (h &* 33) &+ UInt64(b) }
        return h
    }
}

struct OutlineStar: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0..<10 {
            let rr = i % 2 == 0 ? R : R * 0.42
            let a = Double(i) * .pi / 5
            let pt = CGPoint(x: c.x + rr * CGFloat(sin(a)), y: c.y - rr * CGFloat(cos(a)))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
}

struct DashedLine: Shape {
    var vertical = true
    func path(in r: CGRect) -> Path {
        var p = Path()
        if vertical { p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY)) }
        else { p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) }
        return p
    }
}

// MARK: - 1. Admit One (white, black outline, carnival title)

struct AdmitOneTicket: View {
    let t: TicketData
    private var pal: TicketPalette { t.b.currentPalette }
    private var ink: Color { pal.ink }

    var body: some View {
        let b = t.b, L = t.L
        HStack(spacing: 0) {
            // Stub
            VStack(spacing: 4) {
                Text(t.number).font(.cond(34, .semibold)).tracking(2)
                Text("\(L.hall) \(t.hall) • \(L.row) \(t.row) • \(L.seat) \(t.seatNo)").font(.cond(21))
                Text(b.admitText(for: t.seat)).font(.cond(42, .bold)).tracking(1)
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .vertical(.degrees(-90), length: 320, thickness: 228)
            .frame(width: 228)

            DashedLine().stroke(ink, style: StrokeStyle(lineWidth: 3, dash: [9, 8])).frame(width: 3)

            // Middle
            VStack(spacing: 0) {
                Text("\(L.invited.uppercased()) · \(b.bookingNo)")
                    .font(.cond(30, .medium)).tracking(2).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.bottom, 8)
                Rectangle().fill(ink).frame(height: 2)
                Text((b.invitedLine(for: t.seat).isEmpty ? b.heading : b.invitedLine(for: t.seat)).uppercased())
                    .font(.cond(17, .medium)).tracking(6).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.top, 10)
                HStack(spacing: 22) {
                    OutlineStar().stroke(ink, lineWidth: 1.6).frame(width: 34, height: 34)
                    Text(t.titleUpper)
                        .font(TicketFont.rye(62)).tracking(1)
                        .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.35)
                        .lineSpacing(-6)
                    OutlineStar().stroke(ink, lineWidth: 1.6).frame(width: 34, height: 34)
                }
                .frame(maxHeight: .infinity)
                Rectangle().fill(ink).frame(height: 2)
                HStack(alignment: .lastTextBaseline, spacing: 18) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.formatted("EEE").uppercased()).font(.cond(15))
                        Text(b.formatted("dd.MM.yyyy")).font(.cond(22, .medium))
                    }
                    Text([t.time.isEmpty ? "" : "\(L.showtime.uppercased()) \(t.time)", b.cinema.uppercased(), b.certification]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.cond(22, .medium)).lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(t.screenShort.label).font(.cond(15))
                        Text(t.screenShort.value).font(.cond(32, .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                    }
                }
                .padding(.top, 12)
            }
            .padding(.init(top: 26, leading: 34, bottom: 20, trailing: 34))
            .frame(maxWidth: .infinity)

            // Barcode
            VStack(spacing: 4) {
                Barcode(text: t.barcodeText, color: ink).frame(width: 280, height: 64)
                Text("\(b.bookingNo) · \(t.seatCode)").font(.cond(14)).tracking(6).lineLimit(1)
            }
            .vertical(.degrees(90), length: 290, thickness: 118)
            .frame(width: 118)
        }
        .foregroundStyle(ink)
        .background(RoundedRectangle(cornerRadius: 26).fill(pal.paper))
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(ink, lineWidth: 3))
    }
}

// MARK: - 2. Express (pixel type between blue bands)

struct ExpressTicket: View {
    let t: TicketData
    private var blue: Color { t.b.currentPalette.band }   // the band colour (Blue / Green / Red line)
    private let paper = Color(hex: 0xFBFBF9)
    private let grey = Color(hex: 0x8A8A88)
    private let ink = Color(hex: 0x141414)

    var body: some View {
        let b = t.b, L = t.L
        ZStack(alignment: .topLeading) {
            paper
            band.frame(height: 62)
            band.frame(height: 62).offset(y: 438)

            HStack(alignment: .top, spacing: 0) {
                // Main part
                VStack(alignment: .leading, spacing: 0) {
                    Text(t.b.cinemaBrand)
                        .font(TicketFont.pixel(46)).tracking(1).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .frame(height: 62)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(b.guest(for: t.seat).isEmpty ? L.watch : "\(b.guest(for: t.seat)), \(L.watch.prefix(1).lowercased() + L.watch.dropFirst())")
                            .font(TicketFont.pixel(24)).foregroundStyle(grey).lineLimit(1).minimumScaleFactor(0.6)
                        Text(t.titleUpper)
                            .font(TicketFont.pixel(84)).tracking(1).lineSpacing(-14)
                            .lineLimit(2).minimumScaleFactor(0.4)
                            .frame(maxHeight: .infinity, alignment: .topLeading)
                        if !b.invitedLine(for: t.seat).isEmpty {
                            Text(b.invitedLine(for: t.seat).uppercased())
                                .font(TicketFont.pixel(26)).foregroundStyle(grey)
                                .lineLimit(1).minimumScaleFactor(0.6)
                                .padding(.bottom, 6)
                        }
                        HStack(alignment: .top, spacing: 18) {
                            field(L.date, b.formatted(b.hasTime ? "d MMM h:mm a" : "d MMM yyyy").uppercased(), 34).frame(maxWidth: .infinity, alignment: .leading)
                            field(L.type, (b.ticketType.isEmpty ? "—" : b.ticketType).uppercased(), 34).frame(width: 140, alignment: .leading)
                            field(L.number, t.number, 34).frame(width: 170, alignment: .leading)
                        }
                        HStack(alignment: .top, spacing: 0) {
                            field(L.hall, t.hall, 34)
                            field(L.row, t.row, 34)
                            field(L.seat, t.seatNo, 34)
                            field(t.screenShort.label, t.screenShort.value, 34)
                        }
                        .padding(.top, 14)
                    }
                    .padding(.init(top: 14, leading: 52, bottom: 18, trailing: 20))
                }
                .frame(width: 692, height: 438)

                DashedLine().stroke(Color(hex: 0xBBBBBB), style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                    .frame(width: 2, height: 376).offset(y: 62)

                // Stub
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.nowShowing).font(TicketFont.pixel(19)).foregroundStyle(grey)
                    Text(t.titleUpper).font(TicketFont.pixel(26)).lineLimit(2).minimumScaleFactor(0.5)
                    field(L.date, b.formatted(b.hasTime ? "d MMM h:mm a" : "d MMM yyyy").uppercased(), 26, label: 19).padding(.top, 6)
                    HStack(alignment: .top) {
                        field(L.type, (b.ticketType.isEmpty ? "—" : b.ticketType).uppercased(), 26, label: 19)
                        field(L.number, t.number, 26, label: 19)
                    }
                    HStack(alignment: .top) {
                        field(L.hall, t.hall, 26, label: 19)
                        field(L.row, t.row, 26, label: 19)
                        field(L.seat, t.seatNo, 26, label: 19)
                    }
                }
                .padding(.init(top: 72, leading: 22, bottom: 0, trailing: 20))
                .frame(width: 306, alignment: .leading)
            }

            // Barcode sits inside the bottom band
            VStack(spacing: 1) {
                Barcode(text: t.barcodeText, color: ink).frame(height: 30)
                Text(t.barcodeText).font(.system(size: 11, design: .monospaced)).tracking(4).lineLimit(1).minimumScaleFactor(0.5)
            }
            .padding(.init(top: 3, leading: 6, bottom: 2, trailing: 6))
            .frame(width: 262, height: 48)
            .background(paper)
            .offset(x: 716, y: 445)
        }
        .foregroundStyle(ink)
        .frame(width: 1000, height: 500)
        .mask {
            // Punch the two ticket holes through the bands.
            ZStack {
                Rectangle()
                Circle().frame(width: 34, height: 34).position(x: 692, y: 31).blendMode(.destinationOut)
                Circle().frame(width: 34, height: 34).position(x: 692, y: 469).blendMode(.destinationOut)
            }
            .compositingGroup()
        }
    }

    private var band: some View {
        blue.overlay {
            Canvas { ctx, size in
                var rng = SeededRandom(seed: 7)
                for _ in 0..<Int(size.width * size.height / 40) {
                    let r = CGRect(x: rng.next() * size.width, y: rng.next() * size.height, width: 1.6, height: 1.6)
                    ctx.fill(Path(ellipseIn: r), with: .color(rng.next() > 0.5 ? .white.opacity(0.22) : .black.opacity(0.18)))
                }
            }
        }
    }

    private func field(_ label: String, _ value: String, _ size: CGFloat, label labelSize: CGFloat = 24) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(TicketFont.pixel(labelSize)).foregroundStyle(grey)
            Text(value).font(TicketFont.pixel(size)).lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 3. VIP Movie Pass (pink, stripes, script)

struct VipPassTicket: View {
    let t: TicketData
    private var pal: TicketPalette { t.b.currentPalette }
    private var pink: Color { pal.base }
    private var ink: Color { pal.ink }

    var body: some View {
        let b = t.b, L = t.L
        HStack(spacing: 0) {
            Text(L.vipPass)
                .font(TicketFont.script(44)).lineLimit(1).minimumScaleFactor(0.5)
                .vertical(.degrees(-90), length: 400, thickness: 76)
                .frame(width: 76, height: 424)
                .background(pal.side)
                .overlay(alignment: .trailing) { Rectangle().fill(pal.edge).frame(width: 2) }

            ZStack(alignment: .top) {
                VStack {
                    stripes.padding(.top, 12)
                    Spacer()
                    stripes.padding(.bottom, 12)
                }
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(b.cinemaBrand).font(TicketFont.script(46)).lineLimit(1).minimumScaleFactor(0.5)
                            Spacer(minLength: 12)
                            Text(b.admitText(for: t.seat).capitalized).font(TicketFont.times(22)).lineLimit(1).minimumScaleFactor(0.6)
                        }
                        HStack(alignment: .top, spacing: 16) {
                            Image("VipArt").renderingMode(.template).resizable().scaledToFit()
                                .foregroundStyle(ink)   // one-colour art, drawn in the palette's ink
                                .frame(width: 200, height: 230)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("\(L.nowShowing):").font(TicketFont.times(20))
                                Text(t.title).font(TicketFont.times(46)).lineLimit(2).minimumScaleFactor(0.45)
                                    .padding(.bottom, 10)
                                Text(b.placeLine).font(TicketFont.times(30)).lineLimit(1).minimumScaleFactor(0.5)
                                Text([L.arrive, b.hall.isEmpty ? "" : "\(L.hall) \(t.hall)", b.screen, b.certification, b.runtimeText]
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(TicketFont.times(17)).lineLimit(2).minimumScaleFactor(0.7)
                                    .padding(.vertical, 6)
                                if !b.invitedLine(for: t.seat).isEmpty {
                                    Text(b.invitedLine(for: t.seat)).font(TicketFont.times(24)).lineLimit(1).minimumScaleFactor(0.6)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Barcode(text: t.barcodeText, vertical: true, color: Color(hex: 0x151515))   // always dark on its white box
                        .padding(.horizontal, 6).padding(.vertical, 8)
                        .frame(width: 70, height: 316)
                        .background(.white)

                    VStack(spacing: 0) {
                        Text(L.guestReceipt).font(TicketFont.times(20))
                        HStack(alignment: .lastTextBaseline, spacing: 2) {
                            Text(t.seat.row).font(.cond(30, .medium))
                            Text(t.seat.seat).font(.cond(62, .medium))
                        }
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .frame(width: 118, height: 104)
                        .overlay(Rectangle().strokeBorder(ink, lineWidth: 3))
                        .padding(.vertical, 10)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(L.showtime):\n\(b.formatted("EEEE, MMMM d, yyyy"))\(t.time.isEmpty ? "" : "\n" + b.formatted("h:mm a").lowercased())")
                            Text("\(L.confirmation):\n\(t.number)")
                        }
                        .font(TicketFont.times(19)).lineLimit(4).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 12)
                    }
                    .frame(width: 190)
                }
                .padding(.init(top: 54, leading: 26, bottom: 52, trailing: 22))
            }
        }
        .foregroundStyle(ink)
        .background(pink)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var stripes: some View {
        Canvas { ctx, size in
            var x: CGFloat = 0
            while x < size.width {
                ctx.fill(Path(CGRect(x: x, y: 0, width: 16, height: size.height)), with: .color(pal.stripeA))
                ctx.fill(Path(CGRect(x: x + 16, y: 0, width: 16, height: size.height)), with: .color(pal.stripeB))
                x += 32
            }
        }
        .frame(height: 30)
    }
}

// MARK: - 4. Film Festival (tall kraft card, artwork tinted by Look)

struct FestivalTicket: View {
    let t: TicketData
    private var pal: TicketPalette { t.b.currentPalette }   // card stock: Kraft, Ivory or Noir
    private var ink: Color { pal.ink }
    private var brown: Color { pal.accent }

    var body: some View {
        let b = t.b, L = t.L
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                pal.panel
                if let poster = t.poster {
                    Image(uiImage: poster).resizable().scaledToFill()
                } else {
                    Image("ClapperArt").resizable().scaledToFill()
                }
            }
            .frame(width: 364, height: 430)
            .clipShape(RoundedRectangle(cornerRadius: 22))

            HStack(alignment: .center, spacing: 10) {
                Text(b.formatted("dd")).font(.system(size: 48))
                Rectangle().fill(ink).frame(height: 2)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(b.formatted("MM")).font(.system(size: 48))
                    Text(b.formatted("yyyy")).font(.system(size: 15))
                }
            }
            .padding(.top, 22)

            Text(L.invitedTo.uppercased()).font(.system(size: 16)).tracking(4).foregroundStyle(brown)
                .padding(.top, 22)
            Text(t.title)
                .font(.system(size: 70, weight: .regular, design: .serif)).foregroundStyle(brown)
                .lineLimit(3).minimumScaleFactor(0.45).lineSpacing(-8)
                .padding(.top, 14)
                .padding(.bottom, b.invitedLine(for: t.seat).isEmpty ? 20 : 6)
            if !b.invitedLine(for: t.seat).isEmpty {
                Text(b.invitedLine(for: t.seat))
                    .font(.system(size: 20, weight: .regular, design: .serif)).italic()
                    .foregroundStyle(brown)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.bottom, 16)
            }
            VStack(alignment: .leading, spacing: 2) {
                if !b.cinema.isEmpty { Text(b.cinema) }
                if !b.place.isEmpty { Text(b.place) }
            }
            .font(.system(size: 27)).lineLimit(1).minimumScaleFactor(0.6)
            VStack(alignment: .leading, spacing: 2) {
                Text([b.formatted("EEE") + (t.time.isEmpty ? "" : ", \(t.time)"), "\(L.hall) \(t.hall)", "\(L.row) \(t.row)", "\(L.seat) \(t.seatNo)"]
                        .joined(separator: " · "))
                Text([b.certification, b.runtimeText, b.screen, b.admitText(for: t.seat).capitalized].filter { !$0.isEmpty }.joined(separator: " · "))
            }
            .font(.system(size: 20)).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.top, 12)

            Spacer(minLength: 12)

            DashedLine(vertical: false).stroke(ink.opacity(0.8), style: StrokeStyle(lineWidth: 3, dash: [9, 7]))
                .frame(height: 3).padding(.horizontal, -28)
            Barcode(text: t.barcodeText, color: ink).frame(height: 96).padding(.top, 36)
            Text("\(b.bookingNo)   \(t.seatCode)").font(.system(size: 20)).tracking(10)
                .frame(maxWidth: .infinity).padding(.top, 4)
        }
        .foregroundStyle(ink)
        .padding(.init(top: 28, leading: 28, bottom: 36, trailing: 28))
        .frame(width: 420, height: 1180, alignment: .top)
        .background {
            RoundedRectangle(cornerRadius: 26)
                .fill(pal.card)
                .overlay(RadialGradient(colors: [.white.opacity(pal.glow), .clear], center: UnitPoint(x: 0.2, y: 0.3), startRadius: 0, endRadius: 260))
                .overlay(RadialGradient(colors: [Color(hex: 0x785028, opacity: 0.12), .clear], center: UnitPoint(x: 0.8, y: 0.7), startRadius: 0, endRadius: 300))
                .clipShape(RoundedRectangle(cornerRadius: 26))
        }
    }
}
