# Implementation Status

| Milestone | Status |
|---|---|
| 0 — Environment/governance | Complete |
| 1 — Project scaffold | Complete; both targets compile |
| 2 — Shared drawing model | Complete; automated tests pass |
| 3 — Mac overlay | Physical-device drawing, clear, undo, and erasing validated |
| 4 — Mac screen capture | SCStream plus first-frame ScreenCaptureKit fallback implemented; encoded output verified at runtime |
| 5 — Network discovery/control | Bonjour discovery and dual-channel connection validated on physical iPad |
| 6 — Finger drawing synchronization | Finger-to-iPad-to-Mac overlay validated on physical iPad |
| 7 — H.264 encoding | Implemented; outgoing encoded traffic verified at runtime |
| 8 — Video transport | Implemented; sustained video-channel byte flow verified |
| 9 — iPad video decoder | Implemented and visually validated on a physical iPad |
| 10 — Composite video + annotation | Video, annotation alignment, and display switching validated on physical displays |
| 11 — Toolbar | Implemented and installed, including direct clear and active-tool indicators |
| 12 — Resilience | Display switching, reconnect, bounded low-latency video recovery, and trackpad fail-safe release hardened; complete acceptance sweep remains ongoing |
| 13 — Documentation and cleanup | Complete for development-stage publication |

A USB iPad (7th generation, iPadOS 18.6.2) was used for validation. Signed builds install and launch successfully. Bonjour discovery, connection, video mirroring, drawing synchronization, destructive drawing actions, and repeated display switching have been exercised. Display switching serializes capture lifecycle operations, coalesces rapid requests, confirms selection from the Mac, and rejects video frames from obsolete encoder generations. Protocol 7 retains bounded video recovery and sequenced, validated trackpad movement, scroll, click, drag, and accumulated pinch-zoom events, session-bound channels, and explicit Mac-side authorization before video or input. Background, Back-navigation, rejection, timeout, and disconnect paths release pointer and connection state idempotently. The current automated suite contains 48 tests; a final physical acceptance sweep of the release-candidate authorization flow remains open.

Lecture (Read) mode is code-complete and unverified on hardware. The Xcode 27
beta `simdiskimaged` blocker recorded on 2026-08-12 is resolved: the simulator
service responds, `./scripts/test.sh` passes 58 tests in 16 suites,
`./scripts/build.sh` builds both SkeldriMac and SkeldriPad cleanly, and
`./scripts/release-audit.sh` passes with both unsigned App Store-shaped archives
and their privacy manifests intact.

Landed: the Lecture domain reducer with request-correlated source selection, the
pure navigation-rail policy, the bounded protocol 7 messages, the three-state
Draw/Trackpad/Read selector, the iPad viewport and rail, the Mac source catalog
and enumerator, the Mac owner's approval picker, the generalized display-or-window
capture target under the existing single reconciliation owner, and Mac-side
read-only enforcement.

Not yet verified: every Read behavior on physical hardware. No Read session has
been exercised on a real Mac and iPad, so text legibility, frame pacing, decode
memory, bitrate, end-to-end delay, thermal behavior, window minimize/hide/Space
transitions, and reconnect recovery are all unmeasured. Gate B's regression sweep
of existing Draw and Trackpad behavior after this change has also not been run.
Both remain owner actions; see `docs/RECOVERY_AND_LECTURE_CHECKLIST.md`.

Shortcuts (Skeldri 1.1, branch `feature/shortcuts`) is built end to end and
unverified on devices. Protocol 9 keeps 1.0 (protocol 8) as its minimum and adds
the `shortcuts` capability and nine bounded control messages. The Mac keeps the
owner's switch (off by default) and button list, answers requests through
`ShortcutsRequestHandler`, runs shortcuts with Shortcuts' x-callback links
(`skeldri://` callbacks), lists and opens apps from the four folders the sandbox
can read, and caches 160-pixel icons for the iPad's full-screen apps picker. The Skeldri Shortcuts window edits the list.
The iPad shows Shortcuts as a fourth section only when the Mac announces the
capability, keeps the Mac in Draw mode, and reports each request's outcome.
As of 2026-12-02, 185 tests pass and both apps build without warnings. Still
open: K4 (Franco's VPN shortcuts), the first device run, and callback delivery
in a live sandboxed app.

Phase 2 (2026-12-04) makes the section a Touch Bar: no text on the iPad's
Shortcuts screen or apps picker, keys that flash their result, a volume strip
along the bottom, and VPN keys built into Skeldri that light while connected.
Protocol 10 adds the `volume` capability and four messages; the Mac sets its
output volume with CoreAudio and switches VPNs with SystemConfiguration, both
measured in the sandbox (spikes V1, N1, N2 in `docs/SHORTCUTS_PLAN.md`). The
Scarlett Solo USB output has no volume the Mac can set, so the slider greys out
on it. Twingate stopped itself after a start from outside its own app; whether it
accepts one while its app runs is check N2b.

For free Apple accounts, `scripts/install-personal.sh` produces optimized Release builds, packages the Mac app, and refreshes the physical iPad installation. Its project-local Team/device configuration is ignored by Git. Apple still limits Personal Team provisioning to 7 days, so permanent native iPad distribution remains dependent on paid-program signing.
