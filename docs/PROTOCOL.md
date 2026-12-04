# Wire Protocol

Protocol version is `9`, and peers down to `8` are accepted (see Version negotiation). Every TCP message is framed as a 4-byte unsigned big-endian payload length, a 1-byte packet type, then payload bytes. The length includes the type byte. Receivers accept fragmented/coalesced reads and reject zero lengths or payloads above the channel limit (control: 1 MiB; video: 16 MiB).

Packet types: `1` JSON control packet, `2` video configuration JSON, `3` encoded H.264 access unit. Unknown types are rejected. A video-frame payload starts with a 4-byte big-endian JSON-header length, the `VideoFrameHeader` JSON, then the VideoToolbox AVCC access unit.

Two TCP connections are opened to the same Bonjour service. Each begins with a control `hello` declaring protocol version, `control` or `video` channel, and the same freshly generated session UUID. Incompatible versions and mismatched channel sessions are rejected. The Mac sends `authorizationRequired` and waits for a local Allow/Reject decision. No screen data is transmitted and no peer mutation is accepted before approval. The result is returned as `authorizationResult`; unanswered requests expire after 60 seconds. Control messages also include ping/pong, video acknowledgement/recovery requests, display state, drawing mutations, `inputMode`, and `trackpad` events.

Trackpad events carry a monotonically increasing `UInt64` sequence and one of: relative move, pixel scroll, relative magnification, button transition, or reset. The Mac accepts them only while the peer has explicitly selected Trackpad mode, rejects duplicate/out-of-order sequences and non-finite values, clamps untrusted deltas, and releases all held buttons on reset, mode exit, or disconnect. Magnification is accumulated into standard Command-Plus/Minus application zoom steps because macOS does not expose a supported system-wide API for synthesizing native magnify events. Drawing and trackpad surfaces are mutually exclusive on iPad.

## Version negotiation (version 8)

Before version 8 both ends required an identical version and dropped the connection on any control message they could not decode, so every protocol change forced both apps to update together. Version 8, the 1.0 baseline, replaces that with negotiation.

- `hello` gains two optional fields: `minimumVersion`, the oldest peer version the sender still works with, and `capabilities`, the optional features it supports. A hello without them comes from a build before version 8 and is read as "exactly my version, no capabilities".
- Each end runs `ProtocolCompatibility.evaluate`: a peer below the local minimum must update; if the local version is below the peer's minimum, this device must update; otherwise both speak the older of the two versions. The rule is the same on both ends, so they always agree.
- On a mismatch the Mac answers `incompatibleVersion(expected:minimumVersion:)` with its own version and minimum and closes the connection once the iPad has read it (see below). The iPad runs the same rule and tells the person which device to update.
- After accepting a control hello the Mac sends `serverHello(version:minimumVersion:capabilities:)` before `authorizationRequired`, so the iPad knows what this Mac supports. Capabilities are open strings (`draw`, `trackpad`, `read`, `shortcuts`, `volume` today); an unknown capability decodes without error.
- A well-formed control message whose name this build does not know is logged and ignored instead of closing the connection (`ControlPacketDecoding`). A known message with fields that do not decode, a payload that is not a one-key JSON object, or a name longer than 64 characters is still malformed, and the Mac closes the connection. Packet types outside `1`–`3` are still rejected at the framing level.
- The Bonjour TXT record adds `min`, the Mac's minimum, next to `protocol`, so an iPad can tell before connecting whether a Mac is too old.

Raise `ProtocolVersion.current` for additive changes. Raise `minimumCompatible` only for a change older peers cannot survive. Every new feature should announce a capability, so a newer device can hide it when its peer lacks it.

## Shortcuts messages (version 9)

Version `9` adds the `shortcuts` capability while retaining compatibility with version `8`. The shared wire contracts are defined; Mac execution and iPad presentation are not yet connected. The feature must stay off until the Mac's owner enables it and operate only within an approved session, using action or application identifiers the Mac offered.

- The iPad sends `requestShortcuts`; the Mac replies with `shortcutsCatalog(buttons:)` or `shortcutsUnavailable(.turnedOff)`. Buttons carry an action UUID, title, and SF Symbol, never the shortcut's name.
- The iPad sends `requestApps`; the Mac supplies `appsCatalog([AppListing])` and separate `appIcons([AppIcon])` batches. Listings carry a bundle identifier and display name; icons match by bundle identifier.
- The iPad sends `runAction(id:requestID:)` or `openApp(bundleID:requestID:)`. The Mac correlates progress and completion using `actionResult(requestID:outcome:)`.

Decoding rejects blank button titles or symbols, titles longer than 40 characters, and symbols longer than 64 UTF-8 bytes. Application bundle identifiers must be non-empty and at most 255 UTF-8 bytes; listing names must be non-blank and at most 256 UTF-8 bytes. Each icon is drawn 160 pixels square (`AppIcon.pixelSide`) and its PNG data is limited to 48 KiB; on 2026-12-03 the largest of 101 apps measured 31 KiB. Builds 1.1 (1) and (2) capped icons at 16 KiB and 64 pixels, so they reject the newer icon batches and show placeholders. `AppIconBatching` greedily preserves order with a default 512 KiB budget for raw PNG bytes, leaving room for base64 and JSON within the 1 MiB control limit. An icon larger than a requested batch budget travels alone; empty batches are omitted.

`ActionOutcome` preserves synthesized enum JSON: `{"started":{}}`, `{"succeeded":{}}`, `{"failed":{"message":"…"}}`, or `{"refused":{"_0":"featureOff"}}`. Refusals use the case names `featureOff`, `notApproved`, and `unknownAction`. The Mac's `failure(_:)` factory truncates failure text to 200 characters; decoding rejects longer messages. Skeldri Afi stays on its independent protocol `1` and cannot encode any Shortcuts packet.

The Mac adapter opens `shortcuts://x-callback-url/run-shortcut` with the local
shortcut name and three nested callback URLs. Each callback uses
`skeldri://shortcut-result?token=<uuid>&status=success|error|cancel`; query values
escape reserved characters at each nesting level. Opening Shortcuts reports
`started`; a matching pending token reports success or a bounded failure from
`errorMessage`, with fixed fallback text for missing errors and cancellation.
Malformed callbacks, unknown tokens, and replayed results are ignored. Pending
reports older than five minutes are dropped whenever a new run starts. These
are local app-to-app links; neither shortcut names nor callback tokens add fields
to the LAN protocol. The URL scheme is registered, but callback delivery to the
runner and application/session wiring remain pending.

## Volume and VPN keys (version 10)

Version `10` adds the `volume` capability and four messages; the minimum stays
`8`. Older peers ignore the new message names (`ControlPacketDecoding.unknown`),
and a 1.1 (3) iPad shows a VPN key as a plain button that still works.

- The Mac answers `requestShortcuts` (when on) with `shortcutsCatalog`, then
  `toggleStates([ToggleState])`, one per VPN key in list order (an empty array
  when there are none), then `volumeState(VolumeState)`.
- `VolumeState` is `{adjustable, level, muted, canMute}`; `level` is 0...1 and
  decoding rejects anything else. `adjustable == false` means the Mac's output has
  no volume it can set (for example a Scarlett Solo USB interface).
- `ToggleState` is `{actionID, phase}` with phase `off`, `turningOn`, `on` or
  `turningOff`; an unknown phase decodes as `off`.
- The iPad sends `setVolume(level:)` and `setMuted(_:)`, only when the Mac
  announced `volume`, at most one level per 50 ms while a finger drags, and the
  final level on release. The Mac clamps the level, ignores both from an
  unapproved session, answers `shortcutsUnavailable(.turnedOff)` when the section
  is off, and never replies otherwise: its own change notification pushes
  `volumeState`. Read mode refuses both, like `runAction`.
- A VPN key is pressed with `runAction`, like any key. The Mac connects the VPN
  when it is off and disconnects it when it is on or connecting; a VPN that is
  still disconnecting or no longer exists fails with a short reason. A connect
  that falls back to disconnected (the VPN stopped itself) fails; a command with
  no final state after 30 seconds fails.
- After the iPad asked, the Mac pushes `volumeState` and `toggleStates` when they
  change on the Mac, and the whole answer again when the owner edits the list or
  turns the section on; turning it off sends `shortcutsUnavailable(.turnedOff)`.
  A new session receives nothing until it asks.

## Ending a connection with a reason

When the Mac ends a connection for a reason, its last message states that reason: `incompatibleVersion` for a version it cannot work with, or `authorizationResult(approved: false)` when its owner declines or nobody answers in time. It sends that message with `PeerConnection.sendFinal`, which closes the write side after the data, ignores anything more the iPad sends, and cancels once the iPad hangs up or after two seconds. TestFlight builds 1.0 (1) to (3) and 1.1 (1) cancelled straight after sending, which discarded the message: the iPad saw a bare disconnect and told the person to check the network.

The iPad explains an end it did not ask for from what the Mac said on that connection (`ConnectionEndTracker`):

- the Mac gave its reason: the iPad shows that reason and adds nothing;
- the Mac hung up in an orderly way before answering the hello: the Mac turned it away, almost always over versions, so update both;
- the Mac hung up after answering: Skeldri on the Mac quit or stopped;
- the connection failed underneath (reset, timeout, keepalive): the network was lost, which includes a VPN being turned on or off.

## Lecture (Read) mode

Version `7` adds a third, read-only experience alongside Draw and Trackpad. `inputMode` gains a `lecture` case, and four control messages carry its lifecycle: `requestLectureSourceSelection(requestID:)`, `lectureSourceSelected(_:generation:)`, `lectureSourceUnavailable(reason:generation:)`, and `leaveLectureMode`.

Selection is request-correlated. The iPad mints a fresh `requestID` per request, and the Mac must echo it as the `generation` of its reply. The iPad accepts a reply only when its generation matches the outstanding request or the currently active generation; anything else is dropped. Leaving Read mode invalidates the outstanding request, so a delayed reply can never resume presenting captured content after the user has left. `lectureSourceUnavailable` is correlated the same way and therefore cannot move an idle session into an error state.

`LectureSourceDescriptor` is bounded on decode: a non-empty name of at most 256 UTF-8 bytes and both dimensions within `1...16384`. Source identifiers are meaningful only within the current connection. Read mode is strictly read-only — it never carries drawing, pointer, click, keyboard, or remote scroll events. Zoom and pan are applied locally to decoded pixels and are never sent to the Mac.

Skeldri Afi remains on its own protocol version `1` and gains nothing from this bump. Its adapter rejects `inputMode: lecture` as an invalid payload, rejects the lecture message kinds as unknown, and cannot encode them outbound, so an unsupported selection degrades explicitly instead of corrupting a legacy Draw/Trackpad session.

## Display and video

The Mac validates display-selection requests, moves its overlay, restarts capture, and confirms the selected descriptor. Video configuration supplies a stream-generation UUID, width, height, and base64 SPS/PPS. Every frame supplies that UUID, a monotonic `UInt64` sequence, presentation time, and keyframe flag before its VideoToolbox AVCC access unit. The iPad acknowledges a frame only after accepting it for immediate display. At most two frames may remain unacknowledged. If the iPad detects a gap or renderer failure, its acknowledgement requests a keyframe; the Mac drops dependent output until a forced IDR can resume safely.
