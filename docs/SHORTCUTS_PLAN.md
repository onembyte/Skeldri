# Shortcuts section: design and plan

Status: Gate S0 passed on 2026-12-02; design approved, no feature code yet. Branch
`feature/shortcuts`, rebased on `release/1.0`. Ships in Skeldri 1.1.

## What Franco asked for (2026-12-02)

A section in Skeldri that makes the iPad a shortcut panel for the Mac:

- connect the MacBook to VPN 1 or VPN 2;
- an **Apps** button that lists the Mac's apps, so he picks one and it opens;
- room to add more actions later.

On his Mac, `scutil --nc list` shows two VPN configurations: **Twingate**
(`com.twingate.macos`) and FortiClient's **VPN** (`com.fortinet.forticlient.macos.vpn`).
Franco confirmed these are VPN 1 and VPN 2.

## The design in one paragraph

A fourth iPad mode, **Shortcuts**, next to Draw, Trackpad and Read, shows a grid of
buttons. Each button is an action that the Mac's owner set up on the Mac: either a
shortcut from Apple's Shortcuts app (the VPN buttons run shortcuts that use the
**Set VPN** action), or the built-in **Apps** button, which lists the Mac's
applications and opens the one he taps. The Mac keeps the list. The iPad only ever
sends "run action 3" or "open the app at row 12 of the list you sent me", never a
command, a shortcut name or a path. The section is off until it is turned on in the
Mac's menu, and it works only inside an approved session.

## Decisions

| # | Question | Options | Recommendation |
|---|---|---|---|
| A1 | How the Mac performs an action | **(a)** Run a shortcut from Apple's Shortcuts app, chosen on the Mac. **(b)** Build each action into Skeldri. | **(a)**. A sandboxed App Store app may only manage its own VPN configurations, so (b) cannot switch Twingate or Forti without leaving the App Store. With (a), a new button is a new shortcut, not a new Skeldri release, and Shortcuts holds the permissions, not Skeldri. |
| A2 | The Apps button | Built into Skeldri: list the Mac's apps with icons; tap to open | Yes. Opening another app is allowed in the sandbox (`NSWorkspace.openApplication`). Whether the sandbox can list `/Applications` is spike K2. |
| A3 | Who decides what the iPad may run | **(a)** The Mac holds an allowlist; the iPad sends only identifiers from the list the Mac sent. **(b)** The iPad sends names. | **(a)**. A hijacked or buggy iPad then cannot run anything the owner did not add. |
| A4 | Default state | Off until turned on in the Mac menu ("Allow Shortcuts from iPad") | Off, like "Allow older iPads" (D5). |
| A5 | Per-action confirmation on the Mac | **(a)** None; the session approval covers it, and the Mac shows a brief notice of what ran. **(b)** Confirm every action on the Mac. | **(a)**. (b) defeats a remote panel. The notice keeps it visible. |
| A6 | Protocol versioning | **(a)** Bump to protocol 8; both apps must match, as today. **(b)** Before 1.0 ships, make the handshake tolerate newer peers: carry a list of capabilities in `hello`, and ignore well-formed messages of unknown type instead of dropping the connection. | **(b), and it is a 1.0 question.** Today the Mac accepts only protocol 7 exactly and disconnects on any message it cannot decode (`MacNetworkServer.swift:182-184`). Every later feature would force both apps to update together, and an iPad updated first could not connect. Changing this after 1.0 does not help the 1.0 Macs already installed. |
| A7 | Release | **(a)** Skeldri 1.1, after 1.0. **(b)** Part of 1.0. | **(a)**. 1.0 review already weighs Screen Recording and Accessibility; a remote-action feature adds review questions and testing. Built on this branch, it can still reach Franco early through TestFlight. |

D6 (encryption) matters more with this section: on plain TCP, someone on the same
network who takes over an approved session could press these buttons. With A3 they
can only press buttons the owner created, but they could still switch the VPN.

## Feasibility spikes (before any feature code)

Each spike is a throwaway, sandboxed, development-signed Mac build, as used for the
2026-11-11 entitlement check.

- **K1** `NSWorkspace.shared.open(shortcuts://run-shortcut?name=…)` runs a named
  shortcut from the sandbox, and whether the Shortcuts app comes to the front.
  Also try the x-callback form, to learn whether the shortcut succeeded.
- **K2** Listing applications from the sandbox: reading `/Applications` and
  `/System/Applications`, or a Spotlight query for application bundles; icons
  through `NSWorkspace.icon(forFile:)`.
- **K3** `NSWorkspace.openApplication(at:configuration:)` from the sandbox.
- **K4** The Shortcuts **Set VPN** action connects and disconnects Twingate and
  the Forti configuration. If Forti asks for a password or a code, that prompt
  appears on the Mac.

If K1 fails, A1(a) is not possible in the App Store build and the design comes back
to Franco.

## Architecture (Clean Architecture, per `docs/CLEAN_ARCHITECTURE.md`)

- **Domain** (`Shared/Domain/Shortcuts`, pure and tested):
  - `MacAction`: an identifier, title, SF Symbol and kind (`.shortcut(name)` or
    `.openApp(bundleID)`).
  - `MacActionCatalog`: the owner's list; generates identifiers, rejects
    duplicates, keeps order.
  - `ActionRequestPolicy`: allows a request only if the feature is on, the
    session is approved, and the identifier is in the catalog the Mac last sent
    to this session.
  - `AppCatalogPolicy`: which application bundles are listed (for example,
    skip background-only agents), sorted by name.
- **Protocol** (`Shared/Protocol`): the catalog the Mac sends, the iPad's run and
  open requests by identifier, and the result. Payload sizes are bounded, as
  for the other messages; app icons are sent small, at most 64 pixels.
- **Mac infrastructure**: `ShortcutRunner` (K1), `ApplicationCatalogProvider`
  (K2), `ApplicationLauncher` (K3), the Mac menu toggle, and a settings list to
  add, order and remove actions.
- **iPad presentation**: `ShortcutsScreen` (grid) and `AppsPicker` (full-screen
  searchable grid of 80-point icons, since 1.1 (3)), plus the fourth mode in `ExperienceModeSelector`.

## Checklist

- [x] **Gate S0 [F]** (2026-12-02): every recommendation accepted (A1a, A2,
      A3a, A4 off by default, A5a, A6b, A7a: ships in 1.1); the VPNs are Twingate
      and Forti; `AGENTS.md` widened on this branch.
- [x] K1–K3 spikes [C] (2026-12-02), in an ad-hoc signed app with Skeldri's
      sandbox entitlements (`app-sandbox`, `network.client`, `network.server`):
      - **K2 passes.** The sandbox lists `/Applications` (35 apps),
        `/System/Applications` (47) and `/System/Applications/Utilities` (18),
        and reads each bundle's identifier and name. `NSWorkspace.icon(forFile:)`
        works but returns every size at once (74 MB as TIFF), so the Mac must
        render one small PNG per app before sending it. `~/Applications` and other
        locations are untested.
      - **K3 passes.** `openApplication(at:configuration:)` opened Calculator,
        with `activates = false` keeping it in the background.
      - **K1 passes for the launch path.** `shortcuts://run-shortcut?name=…` is
        handled by `com.apple.shortcuts`, which stayed in the background. The
        test used a name that does not exist, so a real shortcut's behaviour is
        part of K4. A plain URL reports nothing back; to tell the iPad whether
        the action worked, use `shortcuts://x-callback-url/run-shortcut` with
        `x-success`/`x-error`, which needs a `skeldri://` URL scheme on the Mac.
- [ ] K4 [F]: Franco makes the two VPN shortcuts in Shortcuts (Set VPN →
      Twingate on, Set VPN → VPN (Forti) on) and runs each by name.
- [x] A6(b): protocol 8 negotiation, capabilities and tolerant decoding, done on
      `release/1.0` (`d96f178`). Shortcuts announces the `shortcuts`
      capability; an iPad hides the section when the Mac lacks it.
- [x] Domain types and policies, test first (2026-12-02, `a6b7b6c`; Codex gpt-6.1-sol).
- [x] Protocol messages, test first (2026-12-02, `e09a842`, protocol 9; Codex gpt-6.1-sol).
- [x] Mac request handling (2026-12-02): `ShortcutsRequestHandler` with four
      ports; Codex gpt-6.1-sol, 158 tests.
- [x] Mac adapters (2026-12-02): `ShortcutRunning` (x-callback URL, `skeldri://` scheme),
      `InstalledAppsProviding` (K2 folders), `AppLaunching` (K3),
      `AppIconRendering` with PNG caching and cooperative prewarming. Direct
      Swift 6 compilation passes with strict concurrency and warnings as errors;
      all 167 shared tests pass. App/session wiring and runtime validation remain
      separate steps.
- [x] Mac wiring (2026-12-02): `MacAppModel.apply` hands the four requests to
      the handler; it resets on every approval and disconnect; `ShortcutsPreferences`
      keeps the switch and the list; icons prewarm when the switch is on; the app
      delegate routes `skeldri://` callbacks to the runner. Read mode refuses
      `runAction` and `openApp` (`LectureInputPolicy`). 171 tests; both apps build.
      Not yet run live: callback delivery through `application(_:open:)` and the
      whole request path need the iPad screen and K4.
- Note for the iPad step: the Shortcuts screen must not send a new
  `SkeldriInputMode` case. A 1.0 Mac would read `inputMode(.shortcuts)` as a known
  message with an unknown value, which is malformed, and drop the connection. The
  iPad leaves Read mode first (so `runAction` is not refused) and otherwise keeps
  the Mac in Draw mode while showing Shortcuts, and shows the section only when
  the Mac announced the `shortcuts` capability.
- [x] Mac UI (2026-12-02): "Allow Shortcuts from iPad" in the menu with an
      "Edit Shortcuts…" link, and a Skeldri Shortcuts window to switch the section,
      add (name, shortcut name, symbol), reorder by dragging, and remove buttons,
      plus "Open Shortcuts". Rendered off-screen in light, dark and empty states
      and checked; errors and symbol names come from `ShortcutsEditorCopy`
      (tested). 174 tests; both apps build.
- [x] iPad (2026-12-02): Shortcuts as a fourth section in the selector, shown
      only with the Mac's `shortcuts` capability; it sets the Mac to Draw mode and
      covers the canvas, under Back and the selector. The screen shows an Apps
      tile and the owner's buttons in an adaptive grid, a turned-off state with
      Try Again, an empty-list hint, and the status line; Apps opens a searchable
      icon grid. Both apps build; 185 tests. **Not yet seen on a device or
      simulator** (no simulator space, and the iPad runs TestFlight); check it
      in the first TestFlight build from this branch, including Split View.
- [x] Docs (2026-12-02): `PROTOCOL.md` and `ARCHITECTURE.md` (with each step),
      `IMPLEMENTATION_STATUS.md`, `PRIVACY_POLICY.md`, the in-app notice and the
      review notes (3,591 of 4,000 characters).
- [ ] TestFlight build from this branch for Franco [F says go before upload].

## Phase 2: Touch Bar look, volume and VPN keys (2026-12-04)

Franco, after 1.1 (3) worked on his iPad: "now create me VPN shortcuts. create a
volume slider, and motsly almost like the macbookpro keyboard display had on
previous versions. remove "shortcuts" and all text from skeldri."

### His answers (Gate T0, 2026-12-04)

- **Volume:** build a slider and a mute key for the Mac's current output, greyed
  out when that output has no volume the Mac can set. This narrows `AGENTS.md`'s
  "no audio" to "no audio streaming or recording".
- **No text:** on the Shortcuts screen and in the Apps picker. Keys are symbols,
  like the Touch Bar; a key flashes soft green or red to show whether its action
  worked; VoiceOver keeps every name. The Apps picker keeps its search field.
- **Layout:** the whole screen is keys. A Touch Bar strip with the volume runs
  along the bottom; the Apps key and the owner's keys fill the space above it.
- **VPN:** test whether Skeldri can switch a VPN itself (approved: connect
  Twingate for a few seconds from a throwaway app, then disconnect).

### Spikes (2026-12-04)

Ad-hoc signed test apps with Skeldri's three entitlements (`app-sandbox`,
`network.client`, `network.server`); the sandbox applied (home was the container).

- **V1 volume: passes, with one device that can never work.** CoreAudio's
  virtual main volume and mute were read and written back unchanged on the
  MacBook Air speakers, "USB Audio" and BlackHole 2ch. The Scarlett Solo USB,
  the Mac's default output, has no volume or mute property at all, sandboxed or
  not: only the knob on the Scarlett sets it.
- **N1 VPN list and state: passes.** `SCPreferences` lists the services, and
  `SCNetworkConnectionGetStatus` reads Twingate and Forti ("VPN"), both
  disconnected, matching `scutil --nc list`.
- **N2 VPN start: the system accepts it; Twingate stopped itself.**
  `SCNetworkConnectionStart` from the sandbox returned success; the session went
  to connecting, the tunnel created `utun8`, and one second later
  `nesessionmanager` logged "last stop reason Plugin initiated".
  `scutil --nc start Twingate` outside the sandbox did exactly the same, so the
  sandbox is not the limit. Only Twingate's tunnel extension was running, not
  its app. Shortcuts' Set VPN starts a VPN the same way, so Apple Shortcuts
  would meet the same refusal.

### Decisions

| # | Decision | Why |
|---|---|---|
| B1 | VPN keys are built into Skeldri (SystemConfiguration), not Apple Shortcuts. The owner adds a VPN key on the Mac by picking from the Mac's VPN list; the iPad still sends only the key's identifier. | Same system start as Set VPN, plus the key can light while the VPN is on, and nothing to set up in Shortcuts. |
| B2 | Volume: Skeldri sets the current default output's volume and mute through CoreAudio, follows output changes, and pushes changes made on the Mac. | V1. A shortcut per slider movement would lag. |
| B3 | Protocol 10, minimum still 8. Capability `volume`. Mac to iPad: `volumeState`, `toggleStates`. iPad to Mac: `setVolume(level)`, `setMuted`. VPN keys run through `runAction`. | Additive; older peers ignore unknown messages, and a 1.1 (3) iPad shows a VPN key as a plain button that still works. |
| B4 | The Mac pushes the list, the key states and the volume when they change; the Refresh button goes. | Nothing to read or press without text. |
| B5 | Feedback without text: a key flashes soft green or red; VoiceOver labels and announcements carry the words. | Franco's "no text"; accessibility stays. |

### Checklist

- [x] Gate T0 [F] (2026-12-04): answers above.
- [x] Spikes V1, N1, N2 [C] (2026-12-04).
- [ ] N2b [F]: Franco opens the Twingate app and signs in; Claude reruns the
      start and stop test. If Twingate still stops itself, its key can show
      whether it is on but not switch it: back to Franco.
- [x] `AGENTS.md` narrowed (2026-12-04).
- [x] Domain and protocol, test first: `VolumeState`, the iPad's slider
      throttle, `MacAction.Kind` (reads 1.1 (3)'s saved list), VPN keys in the
      catalog, `VPNStatus`, `ToggleState`, key feedback in the panel, the new
      packets, capability `volume`, protocol 10 (2026-12-04, `e106a24`; Codex
      gpt-6.1-sol).
- [x] Mac request handling: volume and VPN requests, the same refusals as
      `runAction` (off, not approved, Read mode), pushes on change (`e106a24`).
      238 tests pass.
- [x] Mac adapters: CoreAudio output volume with listeners; SystemConfiguration
      VPN list, state callbacks, connect and disconnect (`e97e058`). Run
      read-only against this Mac: the Scarlett output reads as not adjustable;
      Twingate and "VPN" are listed, both off.
- [x] Mac editor: a key is a Shortcut or a VPN; VPNs picked from the Mac's list
      (`e97e058`).
- [x] iPad: the Touch Bar screen (keys above, volume strip below, no text,
      flashes, lit VPN keys), the Apps picker with icons only (`87a056c`). Both
      apps build without warnings. **Not yet seen on a screen** (no room for a
      simulator): check it in the first TestFlight build.
- [x] Docs: `PROTOCOL.md`, `ARCHITECTURE.md`, `IMPLEMENTATION_STATUS.md`, the
      privacy policy, the in-app notice, the review notes (`d3e7c8a`).
- [x] A key's result shows for 3 seconds only (Franco, 2026-12-04, after
      1.1 (3)'s "Dictation: Done" stayed on screen); a key whose result never
      arrives stops looking busy after 35 seconds.
- [x] TestFlight 1.1 (4): Franco said go on 2026-12-04; both apps uploaded
      at 12:41 (241 tests, distribution-signed, entitlements unchanged).
- [ ] Franco checks 1.1 (4) on his iPad and Mac: the Touch Bar screen, the
      3-second flashes, the volume strip (greyed on the Scarlett), VPN keys.
