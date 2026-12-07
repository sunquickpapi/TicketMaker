# Ticket Maker (iOS, SwiftUI)

Turn a cinema booking receipt into printable-style admission tickets, one per seat.

## Open and run

1. Unzip, then double-click `TicketMaker.xcodeproj` (needs **Xcode 16 or newer**).
2. Select the **TicketMaker** target → **Signing & Capabilities** → choose your **Team**.
   If Xcode says the bundle ID is taken, change `my.fvlnzm.TicketMaker` to something unique.
3. Pick your iPhone (or a simulator) and press **Run**. Minimum iOS: 17.0.

Camera scanning only works on a real iPhone; everything else works in the simulator.

## Screens

1. **Loading screen** — maroon splash with the ticket logo while the app starts.
2. **Home** — pick one of five ticket styles (live previews using your current booking): Classic, Admit One, Express, VIP Movie Pass, Film Festival. "Continue your tickets" reopens the last one.
3. **Editor** — paste/scan the receipt, check details, change style, colour (Classic and Film Festival), language and host name, then save or share.

Fonts Rye, VT323 and Great Vibes (SIL Open Font License, from Google Fonts) are in `TicketMaker/Fonts` and registered at launch in `TicketMakerApp.swift`.

## How it works

| Step | What happens |
|---|---|
| **Paste** | Reads text (or a screenshot) you copied, e.g. from the GSC / TGV / MBO booking email or app. |
| **Screenshot** | Pick a receipt screenshot from Photos; text is recognised on-device with Apple Vision. |
| **Scan** | Scan a printed receipt with the camera (VisionKit document scanner). |
| **Fill tickets** | `ReceiptParser` finds cinema, date, time, hall, seats, ticket type and booking number. |

Parser rules worth knowing:
- `Penang - Queensbay Mall` → Location *Penang*, Cinema *Queensbay Mall*.
- After-midnight shows such as `Thu 17 Dec · 2:30AM (Fri 18 Dec)` use the real date (Fri 18 Dec).
- No year on the receipt → the next time that date comes round.
- `F10,F11` → two tickets: Row F Seat 10 and Row F Seat 11. With 2+ tickets the booking number counts up per ticket.
- Most receipts don't include the movie title, so the app jumps to the title field for you.

Then: **Save** (to Photos, transparent PNG, 1600 px wide), **Share**, **Add to Calendar** (system editor with a 1-hour alert; no calendar permission needed on iOS 17+) or **Copy message** for WhatsApp.

## Files

| File | Purpose |
|---|---|
| `TicketMakerApp.swift` | App entry |
| `AppModel.swift` | State, saving, receipt → booking |
| `Models.swift` | `Booking`, styles, English / Bahasa Melayu wording, regex helper |
| `ReceiptParser.swift` | Receipt text parser |
| `TextRecognizer.swift` | Vision OCR, rebuilds side-by-side columns |
| `TicketArt.swift` | Classic style drawing (Canvas) |
| `HomeView.swift` | Loading screen, Home style picker |
| `EditorView.swift` | Fill-in screen for the chosen style |
| `TicketStyles.swift` | Admit One, Express, VIP Movie Pass and Film Festival layouts, PNG rendering |
| `SystemSheets.swift` | Camera scanner, calendar editor, share sheet |

