# App Store Metadata

The text to enter in App Store Connect for Skeldri 1.0, one record for both
platforms (universal purchase, `com.onembyte.skeldri`), language English (U.S.).
This file creates nothing by itself. Limits are App Store Connect's; every count
was measured on 2026-12-02.

Lines marked **[D6]** depend on the transport decision, **[D8]** on whether Read
mode ships in 1.0 and **[D4]** on where the pages are hosted. The app is free (D3).
Nothing here may say "secure" or "securely" unless D6(b) ships.

## App information (shared by both platforms)

| Field | Value | Limit |
|---|---|---|
| Name | Skeldri | 30 |
| Subtitle | Draw and control your Mac | 30 (25 used) |
| Primary category | Graphics & Design | |
| Secondary category | Utilities | |
| Copyright | © 2026 Franco Michetti | |
| Privacy policy URL | [D4] | |
| Support URL | [D4] | |
| Marketing URL | none for 1.0 | |

## Promotional text (both platforms; editable without a new build)

Write on your Mac's screen with a finger, steer its pointer from the iPad, or read any Mac window up close. Everything stays on your own network.

(145 of 170 characters.)

## Keywords (both platforms)

`annotate,whiteboard,trackpad,mirror,presentation,teaching,lecture,highlighter,display,remote,zoom`

(97 of 100 characters. No words from the name or subtitle, which the store
already indexes, and no trademarks.)

## iPad description

Skeldri turns your iPad into a drawing surface and trackpad for your own Mac.

Open Skeldri on both devices, choose your Mac on the iPad and approve it on the Mac. No account, no cloud service and no IP addresses to type.

DRAW
Write over anything on your Mac's screen with your finger; Apple Pencil works too but is never required. Pen, highlighter, eraser, colors, thickness, undo and clear. Pinch to zoom in on the iPad and write finer; strokes still land exactly where you drew them. Your annotations appear on the Mac in a transparent layer that never gets in the way of your clicks. Switch between your Mac's displays from the sidebar.

TRACKPAD
Move the pointer, click, double-click, drag, right-click with two fingers, scroll and zoom, all from the iPad.

[D8] READ
Choose one Mac window, such as slides, a document or a web page, and read it on the iPad with smooth zoom and pan while you keep working on the Mac. The Mac's owner decides what is shared.

PRIVATE BY DESIGN
Your screen, strokes and pointer movements go directly between your two devices on your local network. Nothing passes through a server, nothing is recorded, and Skeldri collects no data.

[D6] The connection between your devices is encrypted.

Requires Skeldri for Mac, included with this purchase, on a Mac on the same network.

## Mac description

Skeldri for Mac is the companion to Skeldri for iPad: draw on your Mac's screen, steer it with the iPad as a trackpad, and read its windows on the iPad.

APPROVAL FIRST
Skeldri waits in the menu bar. Each iPad must be approved on the Mac before it sees or controls anything, and a request that nobody answers expires after a minute.

DRAW AND PRESENT
Annotations from the iPad appear in a transparent layer over your screen that never intercepts your clicks, which makes Skeldri a natural fit for teaching, presenting and screen sharing. Skeldri leaves its own windows and annotations out of what it shows the iPad.

TRACKPAD
Trackpad control is optional and works only after you allow it in macOS settings. Skeldri never types text on your Mac.

[D8] READ
Share one window with the iPad for reading, and keep using your Mac while it is open there. You choose what is shared, or decline.

EFFICIENT
When no approved iPad is connected, Skeldri stops capturing and encoding, so it costs almost nothing in the background.

[D6] The connection between your devices is encrypted.

Requires Skeldri for iPad, included with this purchase, on an iPad on the same network.

## Settings in App Store Connect

- App Privacy: **Data Not Collected**; tracking: **No**.
- Export compliance: `ITSAppUsesNonExemptEncryption = NO` is in both Info.plists.
  **[D6]** If TLS ships, answer the questions again; encryption provided by the
  operating system is normally exempt, but check before uploading.
- Price: **free** (D3, 2026-12-02), all countries.
- Pricing and Availability → turn **off** "Make this app available" for iPhone
  and iPad apps on Apple silicon Macs, and turn off visionOS. TestFlight build 1
  showed why: the Mac installed the iPad app instead of the Mac app.
- Accessibility labels: claim nothing for 1.0. Fixed font sizes ignore Dynamic
  Type (S7), and VoiceOver and Voice Control have not been tested end to end.
- Age rating: no objectionable content, no web browsing, no user-generated
  public content, no messaging between users.
- Release: **manual**, so the Mac and iPad versions go live together.

## Screenshots (still to make)

- iPad: 13-inch display, 2064 × 2752 or 2752 × 2064. This needs the iPadOS
  simulator, which needs about 8 GB more free disk (see the disk gate in
  `RELEASE_PLAN.md`).
- Mac: 2880 × 1800 or 2560 × 1600.
- Show the real release build on a clean demo desktop: no private content,
  device names, email addresses, certificates or network details.
- Suggested set: Draw over a slide, the Mac's approval prompt, Trackpad,
  [D8] Read, and the Setup window.
