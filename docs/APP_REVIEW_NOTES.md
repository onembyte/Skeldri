# App Review Notes

The text between the rules goes into App Store Connect → App Review Information →
Notes, for the Mac and the iPad versions of the same submission. App Store Connect
allows 4,000 characters; with the Shortcuts paragraph (1.1, with VPN keys and volume) this text is under 3,900 even with both [D6] lines.

Before submitting, settle the marked lines:

- **[D6]** keep the sentence that matches what ships: encrypted, or plain TCP for
  trusted networks.
- **[D7]** keep, rewrite or delete the zoom paragraph to match the decision.
- **[D8]** delete step 6 and the Read sentence if Read mode is hidden for 1.0.
- Attach the demo video as a file under App Review Information, and delete the
  last line if there is none.
- Delete every bracketed marker before pasting.

Facts checked against the code on 2026-12-02 (`release/1.0` at `d6f063e`).

---

Skeldri is one purchase with a Mac app and an iPad app. Please review both together: neither does anything without the other. Both devices must be on the same local network, as Guideline 4.2.7 requires for apps that show a computer's screen. Skeldri uses no account, server or internet connection.

How to test (about five minutes):

1. Mac: open Skeldri. It lives in the menu bar and has no Dock icon, so a Setup window opens on first launch to say so. Press Allow… next to Screen Recording and turn Skeldri on in System Settings; macOS then asks to quit and reopen it.
2. iPad: open Skeldri and allow Local Network access. The Mac appears in the list under its computer name; tap it.
3. Mac: open the Skeldri menu-bar icon. It asks: "Allow [iPad] to view this Mac and send annotations or pointer input?" Choose Allow. Nothing is shared before this, and an unanswered request expires after 60 seconds.
4. Draw: write with a finger; Apple Pencil is not required. Strokes appear on the iPad and in a transparent overlay on the Mac that never intercepts clicks. Undo and Clear apply to both devices. The sidebar on the left switches between the Mac's displays.
5. Trackpad (optional): choose Trackpad at the top right of the iPad. Only this mode needs Accessibility on the Mac, requested from the Setup window. One finger moves the pointer, a tap clicks, touch-and-hold then move drags, a two-finger tap right-clicks, two fingers scroll, and a pinch zooms.
6. [D8] Read: choose Read. On the Mac, the owner picks one window or display to share, or chooses Don't share. The iPad can only view, zoom and pan that picture; it sends no input to the Mac.
7. Back on the iPad ends the session at once and releases any held mouse button.

Permissions:

- Screen Recording (Mac): shows the chosen display or window on the iPad. Only that source is captured, and nothing is saved.
- Accessibility (Mac, optional): moves the pointer, clicks and scrolls in Trackpad mode only.
- Local Network (iPad and Mac): the two apps find each other with Bonjour and connect directly.

[D7] Keyboard events: Skeldri never types text. A pinch in Trackpad mode sends only Command-plus or Command-minus, the standard zoom shortcuts of the app in front.

Older iPads: "Allow older iPads" in the Mac menu is off by default. When turned on, the Mac also accepts Skeldri Afi, a companion app for iPads that cannot run iPadOS 18. Afi is not distributed through the App Store; owners install it over USB. It needs the same Allow step on the Mac.

[D6] Network security: the connection between the Mac and the iPad is encrypted with TLS 1.3, keyed by a pairing code shown on the Mac.
[D6] Network security: the connection is not encrypted, so Skeldri is meant for trusted home and office networks; every session still needs Allow on the Mac.

Shortcuts (new in 1.1): "Allow Shortcuts from iPad" in the Mac menu is off by default. When on, the Mac's owner adds buttons in Edit Shortcuts…, each running a shortcut from Apple's Shortcuts app by name; the iPad shows those buttons and an Apps button listing the apps in the Mac's Applications folders. The iPad sends only the identifier of a button or app the Mac offered, never a name or a path. To test: make a simple shortcut (for example, Show Notification), add it as a button, choose Shortcuts on the iPad and tap it; tap Apps and open Calculator. The owner can also add VPN keys, picked from the Mac's own VPN configurations, which connect or disconnect that VPN and light while it is on; a strip sets the Mac's output volume and mute. Skeldri registers skeldri:// only to receive Shortcuts' success or error callbacks.

Skeldri has no accounts, analytics, advertising, tracking, audio streaming, cloud relay or recording. A demo video of the whole flow is attached.

---
