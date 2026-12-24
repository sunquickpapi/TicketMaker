import UIKit
import SwiftUI

// MARK: - Ticket wall
//
// Every show as a scrapbook of its tickets, drawn live from the saved bookings in their own
// styles (nothing new is stored). One card per show; extra seats are fanned behind it.
// "Hide names" shows ADMIT ONE and no host, for screenshots you want to post.

extension AppModel {
    /// Every saved show (upcoming and watched), newest first, its bookings oldest receipt first.
    var allShows: [[Booking]] {
        var groups: [[Booking]] = []
        for b in savedBookings.sorted(by: { $0.date > $1.date }) {
            if let i = groups.firstIndex(where: { $0[0].sameShow(as: b) }) { groups[i].append(b) }
            else { groups.append([b]) }
        }
        return groups.map { $0.sorted { $0.createdAt < $1.createdAt } }
    }
}

extension Booking {
    /// The same ticket without guest or host names ("ADMIT ONE").
    var withoutNames: Booking {
        var b = self
        b.guests = [:]; b.host = ""; b.hostSeat = ""
        return b
    }
}

struct TicketWallView: View {
    @Environment(AppModel.self) private var model
    var open: (UUID) -> Void
    @AppStorage("wallHideNames") private var hideNames = false

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        let shows = model.allShows
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text(summary(shows))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Mono.secondary)
                    Spacer()
                    Button { hideNames.toggle() } label: {
                        Label(hideNames ? "Names hidden" : "Hide names",
                              systemImage: hideNames ? "eye.slash.fill" : "eye.slash")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(hideNames ? Mono.inverseText : Mono.text)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(hideNames ? Mono.inverse : Color.clear, in: Capsule())
                            .overlay(Capsule().strokeBorder(hideNames ? Color.clear : Mono.strongLine, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(hideNames ? .isSelected : [])
                    .accessibilityHint("Shows ADMIT ONE instead of names, for screenshots")
                }

                ForEach(years(shows), id: \.year) { section in
                    Text(String(section.year))
                        .font(.caption.weight(.medium)).tracking(2)
                        .foregroundStyle(Mono.tertiary)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: columns, alignment: .center, spacing: 26) {
                        ForEach(section.shows, id: \.first!.id) { group in
                            Button { open(group[0].id) } label: {
                                WallCard(group: group, hideNames: hideNames)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 30)
        }
    }

    private func summary(_ shows: [[Booking]]) -> String {
        let tickets = shows.reduce(0) { $0 + ShowTicket.all($1).count }
        let s = shows.count == 1 ? "1 show" : "\(shows.count) shows"
        return "\(s) · \(tickets == 1 ? "1 ticket" : "\(tickets) tickets")"
    }

    private func years(_ shows: [[Booking]]) -> [(year: Int, shows: [[Booking]])] {
        let cal = Calendar.current
        var result: [(year: Int, shows: [[Booking]])] = []
        for g in shows {
            let y = cal.component(.year, from: g[0].date)
            if let last = result.last, last.year == y { result[result.count - 1].shows.append(g) }
            else { result.append((y, [g])) }
        }
        return result
    }
}

/// One show on the wall: its first ticket, slightly tilted, with any other seats fanned behind.
struct WallCard: View {
    let group: [Booking]
    let hideNames: Bool
    @Environment(AppModel.self) private var model
    @State private var poster: UIImage?
    @State private var photo: UIImage?

    var body: some View {
        let tickets = ShowTicket.all(group)
        let front = tickets[0]
        let booking = hideNames ? front.booking.withoutNames : front.booking
        let portrait = booking.style.isPortrait
        let tilt = Self.tilt(group[0].id)
        let extra = min(tickets.count - 1, 2)

        VStack(spacing: 8) {
            ZStack {
                // Other seats: plain cards in the ticket's colour peeking out behind.
                ForEach(Array((0..<extra).reversed()), id: \.self) { i in
                    RoundedRectangle(cornerRadius: 6)
                        .fill(booking.accentColour.opacity(i == 0 ? 0.55 : 0.3))
                        .aspectRatio(booking.style.designSize.width / booking.style.designSize.height, contentMode: .fit)
                        .rotationEffect(.degrees(tilt + Double(i + 1) * (tilt >= 0 ? 3.5 : -3.5)))
                        .offset(x: CGFloat(i + 1) * 4, y: CGFloat(i + 1) * -3)
                }
                TicketView(booking: booking, seat: front.seat, number: front.number, poster: poster)
                    .overlay { if group[0].showHasEnded { AdmittedStamp(date: group[0].date) } }
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                    .rotationEffect(.degrees(tilt))
            }
            .frame(maxWidth: portrait ? 110 : .infinity)
            .overlay(alignment: .bottomLeading) {
                // First photo from the night, pinned like a polaroid.
                if let photo {
                    Image(uiImage: photo)
                        .resizable().scaledToFill()
                        .frame(width: 40, height: 40).clipped()
                        .padding(3).padding(.bottom, 6)
                        .background(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                        .rotationEffect(.degrees(-tilt * 2 - 6))
                        .offset(x: -6, y: 10)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topTrailing) {
                if tickets.count > 1 {
                    Text("×\(tickets.count)")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(Mono.inverseText)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Mono.inverse, in: Capsule())
                        .offset(x: 6, y: -8)
                }
            }

            VStack(spacing: 1) {
                Text(booking.displayTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Mono.text)
                    .lineLimit(1)
                Text(booking.formatted("d MMM yyyy"))
                    .font(.caption2)
                    .foregroundStyle(Mono.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .task(id: [group[0].tmdbID ?? 0, model.posterRevision]) { poster = PosterStore.load(group[0].tmdbID) }
        .task(id: group.flatMap(\.photos).first) { photo = group.flatMap(\.photos).first.flatMap(NightPhotos.load) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(booking.displayTitle), \(booking.formatted("d MMMM yyyy")), \(tickets.count == 1 ? "1 ticket" : "\(tickets.count) tickets")")
        .accessibilityHint("Opens this movie night")
    }

    /// A small tilt between −2° and 2° that is always the same for a show.
    static func tilt(_ id: UUID) -> Double {
        Double(Int(id.uuid.0) % 9 - 4) * 0.5
    }
}
