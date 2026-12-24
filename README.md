# 🎟️ Ticket Maker

**Turn a cinema booking receipt into beautiful movie-night invitation tickets — one for every seat.**

Ticket Maker is a SwiftUI iPhone app. Paste, screenshot or scan your booking confirmation (GSC, TGV, Mega Cineplex, MBO and similar), and it reads the movie, cinema, date, hall and seats on-device, fetches the poster and age rating from TMDB, and lays everything out on a ticket you can save, share or add to your calendar.

<p align="center">
  <img src="docs/styles/classic.png" width="49%" alt="Classic ticket style">
  <img src="docs/styles/admit-one.png" width="49%" alt="Admit One ticket style">
</p>
<p align="center">
  <img src="docs/styles/express.png" width="49%" alt="Express ticket style">
  <img src="docs/styles/vip-pass.png" width="49%" alt="VIP Movie Pass ticket style">
</p>

> Style previews filled with a sample booking.

---

## ✨ Features

### Receipt to ticket in seconds
- **Share button**: share a screenshot, PDF, selected text or GSC ticket link from any app to Ticket Maker.
- **Paste, Screenshot or Scan**: text recognition runs on the iPhone with Apple Vision. Nothing is uploaded.
- **Smart parsing**: handles label/value layouts, side-by-side columns, after-midnight shows (`2:30AM (Fri 18 Dec)` → the real date), missing years and OCR slips such as `F1O` → `F10` or `licket lype` → *Ticket Type*.
- **One ticket per seat**: `F10, F11` gives two tickets, cross-checked against the ticket count on the receipt.

### Five ticket styles
| Style | Look |
|---|---|
| **Classic** | Maroon border, slab type, tear-off stub |
| **Admit One** | Black and white with a carnival-style title |
| **Express** | Pixel lettering between blue bands, like a train ticket |
| **VIP Movie Pass** | Pink stripes and script, like a boarding pass |
| **Film Festival** | Tall kraft card with the movie poster on top |

Four colour themes, English or Bahasa Melayu wording, and transparent PNG export.

### Movie info from TMDB
- The title, poster, age rating (e.g. *P13 / PG-13*), genre and running time are matched **automatically**.
- **Discover** (from Home): *Now Showing* and *Coming Soon* in Malaysian cinemas. Pick a film, then **Plan a movie night**.

### Invitations
- **Who's coming?**: after a receipt is read, the app asks for a name per seat and who is hosting.
- Guests' tickets say **"ADMIT AISYAH · Invited by Naufal"**; the host's ticket says **"Host · Naufal"**.
- Share or save a single ticket for each guest, or all at once.

### Plan & remember
- **Home**: your next movie night as a ticket, what needs you, films in cinemas, your watchlist and recently watched films.
- **My Tickets**: every booking, with an *Upcoming* countdown (*Tonight*, *Tomorrow*, *In 3 days*) and a *Watched* list.
- **Reminders**: local notifications the day before and 1 hour before the show.
- **Add to Calendar**: the end time uses the film's real running time.

### Polished UI
- Animated loading screen and a neutral black-and-white home that follows **Light/Dark mode**.
- Style picker with expanding previews; VoiceOver labels and Reduce Motion support.

---

## 📱 Screenshots

| Create | Ticket | My Tickets | Discover |
|---|---|---|---|
| <img src="docs/screenshots/create.png" width="200"> | <img src="docs/screenshots/ticket.png" width="200"> | <img src="docs/screenshots/my-tickets.png" width="200"> | <img src="docs/screenshots/discover.png" width="200"> |


---

## 🛠 Built with

- **SwiftUI** (iOS 17+), with `@Observable` state, `NavigationStack` and `TabView`
- **Vision** (`VNRecognizeTextRequest`) and **VisionKit** document scanner for on-device OCR
- **Canvas** and **ImageRenderer** for drawing tickets and exporting PNGs
- **EventKitUI** for Add to Calendar, and **UserNotifications** for reminders
- **TMDB API** for movie data and posters, with the key read from a local file that git ignores, or from the **Keychain** when you add your own
- No third-party packages

---

## 🚀 Getting started

1. Clone the repo and open `TicketMaker.xcodeproj` in **Xcode 16 or newer**.
2. Under **Signing & Capabilities**, choose your Team. A free Apple ID works.
3. Run on an iPhone or the simulator. Document scanning needs a real device.
4. *(Optional)* For posters and Discover, get a free key at [themoviedb.org/settings/api](https://www.themoviedb.org/settings/api) and save it in a file named `TicketMaker/TMDBKey.txt` before you build. Git ignores that file. You can also paste a key in **Profile → Movie info (TMDB)** inside the app.

---

## 🗂 Project structure

```
TicketMaker/
├── TicketMakerApp.swift      App entry, fonts, tab bar look
├── AppModel.swift            Bookings, receipt → booking, TMDB matching
├── AppSettings.swift         New-ticket defaults, local reminders
├── Models.swift              Booking, styles, themes, EN/BM wording
├── ReceiptParser.swift       Receipt text parser (OCR-tolerant)
├── TextRecognizer.swift      Vision OCR, column rebuilding
├── TMDB.swift                TMDB client, Keychain, poster cache
├── TicketArt.swift           Classic style (Canvas)
├── TicketStyles.swift        Admit One, Express, VIP Pass, Film Festival
├── HomeView.swift            Loading screen, tabs, Create page, theme
├── HomePage.swift            Home page
├── CreateButton.swift        Round Create button on the tab bar
├── EditorView.swift          Fill-in screen, guest pop-up
├── MyTicketsView.swift       Saved bookings
├── DiscoverView.swift        Now Showing / Coming Soon
├── SettingsView.swift        Profile and settings
├── SharedInbox.swift         What the Share button leaves for the app
├── SystemSheets.swift        Scanner, calendar, share sheet
├── Assets.xcassets           Icon, artwork
└── Fonts/                    Rye, VT323, Great Vibes
```

---

## 🙏 Credits

- Movie data and images from **[TMDB](https://www.themoviedb.org)**. *This product uses the TMDB API but is not endorsed or certified by TMDB.*
- Fonts **Rye**, **VT323** and **Great Vibes** from [Google Fonts](https://fonts.google.com), under the [SIL Open Font License 1.1](https://openfontlicense.org).
- Ticket layouts inspired by classic admission, train and boarding-pass tickets.

## 📄 License

The code is released under the [MIT License](LICENSE). The bundled fonts keep their own SIL Open Font License, and TMDB data is subject to [TMDB's terms of use](https://www.themoviedb.org/api-terms-of-use).

---

<p align="center">Made by <a href="https://fvlnzm.my">Muhammad Naufal</a> · UiTM Kampus Sungai Petani</p>
