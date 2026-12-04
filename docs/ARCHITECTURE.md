# Architecture

## Legacy compatibility

When the Mac's owner turns on **Allow older iPads** in the menu-bar popover (off by default), Skeldri Mac advertises a second `_skeldri-afi._tcp` Bonjour service for the separately installed Skeldri Afi client. With the setting off, nothing listens on that service type; turning it off also drops any connected Afi client. `LegacyCompatibilityPolicy` decides whether to start or stop the listener, and the listener swaps on its own serial queue, so a rapid off-and-on cannot cancel the new listener. Its listener uses an explicit versioned JSON envelope and translates accepted messages into the same `ControlPacket` domain actions used by the modern client. The modern `_skeldri._tcp` protocol is unchanged. Capture, encoding, display reconciliation, annotation state, and trackpad injection remain single-owner services shared at the application layer.

Compatibility is additive and failure-isolated: inability to start the Afi listener does not prevent the modern listener or display setup. A modern Skeldri session has explicit priority; connecting it disconnects a legacy session and temporarily rejects new Afi clients, preventing legacy state or input from interfering with the current product.

Skeldri has native macOS and iPadOS apps plus shared models and protocol code. The Mac is authoritative for display and connection configuration.

The Shortcuts domain keeps the owner's action names on the Mac and exposes only identifiers and button metadata to the iPad. Protocol 9 adds Foundation-only catalog, icon, request, and result values; decoding bounds peer-supplied text and image data, and icon batching leaves room for base64 within control frames. `ActionOutcome` reuses the domain's named refusal reasons while preserving Swift's synthesized enum JSON shape. These shared contracts do not execute actions: Mac adapters and iPad presentation remain to be connected. Execution must remain off until enabled by the Mac's owner, require an approved session, and accept only identifiers previously offered by that Mac. Afi's codec rejects all Shortcuts packets.

`ShortcutsRequestHandler` composes those policies on the main actor behind four
Foundation-only ports for shortcut execution, app discovery, app launching, and
icon rendering. It reads settings for every request, retains only the latest
offers for its session, sends app names before bounded icon batches, and forwards
each correlated outcome. Resetting it clears both catalogs' offered identifiers.

Phase 2 (protocol 10) adds two more ports, `OutputVolumeControlling` and
`VPNControlling`, and a `kind` on `MacAction`: a shortcut by name, or a VPN by
SystemConfiguration service ID (saved 1.1 (3) lists, without a kind, still read as
shortcuts). The handler answers a request with the keys, the VPN keys' states and
the volume, toggles a VPN key through `VPNStatus.command`, and pushes changes
the Mac app reports (`volumeDidChange`, `vpnStatusDidChange`, `settingsDidChange`)
only to a session that asked. The iPad's `ShortcutsPanelState` replaces the
status line with per-key feedback (`ShortcutKey` to `KeyFeedback`) and a VoiceOver
announcement, and `VolumeSendThrottle` paces slider moves. `CoreAudioOutputVolume`
follows the default output's virtual main volume and mute with CoreAudio
listeners; `SystemConfigurationVPN` lists VPN services, watches their state with
`SCNetworkConnection` callbacks, and judges a connect by the states that follow.

`macOS/Shortcuts` implements the four ports on the main actor without changing
the composition root yet. `ShortcutsURLRunner` matches x-callback results to
pending UUIDs and prunes abandoned reports after five minutes when another run
starts. The Foundation-only `ShortcutCallbackURL` owns URL escaping and result
validation. `InstalledApplications` scans only the K2 application folders;
`WorkspaceAppLauncher` activates the local app selected from that catalog.
`CachedAppIconRenderer` renders 160-pixel sRGB RGBA PNGs (`AppIcon.pixelSide`, shown at
80 points on the iPad) within the protocol's 48 KiB size limit and caches them by bundle ID, local URL, and content-modification date,
including unavailable icons. Its asynchronous prewarm yields every four entries
so preparing the catalog leaves time for the menu. AppKit completion handlers
hop to the main actor before reporting outcomes. URL delivery, session wiring,
and the owner's toggle remain separate work.

The shipping bundle identifier is `com.onembyte.skeldri`, shared by the Mac and iPad apps so the App Store offers them as one record and one universal purchase. Development builds before 1.0 used `com.onembyte.skeldri.mac` and `com.onembyte.skeldri.ipad` (and, earlier still, `com.example.drawpad.*`). Because the identifier changed, 1.0 installs as a new app rather than replacing a development build: macOS treats the Mac app as a new subject for Screen Recording and pointer-control permission, and the Mac's stable Bonjour identity, kept in its `UserDefaults` domain, is generated afresh.

The macOS target is a menu-bar-only application (`LSUIElement`). Its app delegate owns startup so Bonjour discovery begins when the process launches, independently of whether the menu-bar popover is open. Display enumeration waits for Screen Recording permission (`DisplayEnumerationPolicy`), because ScreenCaptureKit would otherwise raise the system prompt at launch.

First-run setup is a separate window owned by the app delegate (`SetupGuideWindowController`), because a menu-bar-only app otherwise shows nothing on first launch. It opens by itself until a guide revision has been seen (`SetupGuidePresentation`). It also opens from the popover, when an iPad is approved without Screen Recording, and when an iPad selects Trackpad without pointer permission. macOS shows each permission prompt only once, so `PermissionPrompting` turns a second request into a link to the right System Settings pane. The trackpad system prompt is raised only from the guide's **Allow…** button, after its explanation. `SetupGuideView` takes a plain `SetupGuideState`, so it can be rendered without the app's services.

ScreenCaptureKit captures the selected display with Skeldri windows excluded. VideoToolbox encodes low-latency H.264 and sends it over a dedicated TCP channel. The iPad displays samples with `AVSampleBufferDisplayLayer`. A separate control TCP channel carries normalized vector drawing events, keeping input responsive when video is delayed. The Mac publishes and validates display descriptors; the iPad sidebar requests selection by stable display ID, after which the Mac moves the overlay and restarts capture. One main-actor reconciliation loop owns capture start/stop and coalesces rapid display taps with latest-request-wins behavior. The iPad marks a display selected only after the Mac confirms it.

Lecture (Read) mode reuses that same single-owner capture path rather than adding a second one. The reconciliation loop's state generalizes from a display identifier to a capture target that is either a display or an approved Lecture source, so display and window streams are torn down and started through one serial owner and their `SCStream` lifecycles can never overlap. Lecture ownership takes precedence while it is active; clearing it lets the loop fall back to the owner's selected display, which is what restores the previous stream without a separate restore path.

The Mac is authoritative over what may be read. The iPad sends only a freshly minted request identifier; it never enumerates or names a source. `LectureSourceCatalog` decides eligibility — Skeldri's own windows are excluded by bundle identifier so the annotation overlay cannot be captured back into the stream, and off-screen, non-document-layer, and too-small windows are dropped. `LectureSourceEnumerator` retains ScreenCaptureKit handles only for windows that survived those rules, so an excluded window cannot be started later. The Mac's owner picks from that catalog in the menu-bar popover, and the reply echoes the request identifier as its generation. Window and display identifiers are both `UInt32` and share no namespace, so every lookup keys on kind together with id.

Read mode is read-only on both ends. The iPad hides both input surfaces, and the Mac independently refuses drawing mutations and pointer events while the peer's declared mode is Lecture; only a trackpad reset passes, because it releases buttons an earlier mode may have left held. A source that fails to start is re-enumerated to distinguish a window that closed from one still present but uncapturable, so the iPad reports which happened instead of waiting on frames that never arrive. Zoom and pan are applied locally to decoded pixels and are never sent to the Mac. Lecture is a reading viewport over captured pixels, not a virtual display: it uses no private virtual-display API and cannot reveal off-screen pages of a document without the Mac application scrolling.

The normal quality profile scales the captured display to a maximum dimension of 1600 pixels, requests 30 FPS, encodes at approximately 4 Mbps with a 5 Mbps data-rate ceiling, disables frame reordering, and emits a keyframe at least once per second. Capture retains two surfaces. The encoder permits one VideoToolbox frame in flight and one replaceable newest raw frame, so overload is discarded before encoding where it cannot break H.264 references.

Client capability selects the capture and encoder profile without changing either wire protocol. Modern sessions retain the normal 1600 px / 30 FPS / 4 Mbps profile. A legacy-only Skeldri Afi video session uses 1024 px / 24 FPS / 2 Mbps for the A1458's A6X decoder and older Wi-Fi stack. Switching client generations forces an orderly capture/encoder restart; reconciliation still converges on the newest display request and modern sessions keep priority.

VideoToolbox AVCC access units are kept length-prefixed end-to-end. SPS/PPS is resent on keyframes, but the iPad flushes only for a new encoder-generation UUID. Each encoded frame has a monotonic sequence number. The Mac permits at most two frames that the iPad has not acknowledged; a rejected frame forces the next encoded frame to be an IDR. The decoder rejects old generations, duplicates, and dependent frames after a sequence gap, then requests keyframe recovery. A saturated or failed display renderer is flushed instead of accumulating stale video. Video acknowledgements stay on the network/encoder path and never trigger main-actor annotation work.

`SCStream` is primary; a first-frame watchdog uses ScreenCaptureKit's screenshot API as a temporary 30 FPS fallback on SDK/OS combinations where a started stream emits no samples, and exits if stream output recovers.

The iPad applies touches locally before transmission. Both peers maintain deterministic `DrawingState`. Coordinates use a top-left origin in `[0, 1]`; `CoordinateMapper` accounts for aspect-fit letterboxing. The Mac overlay is transparent, non-activating, mouse-transparent, and excluded from capture.

Network.framework advertises/browses `_skeldri._tcp` on the LAN. There is no cloud endpoint, telemetry, or audio stream. The optional trackpad path is isolated behind an explicit iPad mode, validates and sequences every relative event, and uses macOS's permission-gated Quartz posting API. It does not transmit arbitrary keyboard input; magnification is represented only by the focused app's standard Command-plus/Command-minus zoom shortcut. Mode exit, disconnection, navigation Back, and iPad suspension all release held buttons. Screen recording and pointer control remain governed solely by macOS privacy controls.

Each Mac installation persists a stable, non-secret service UUID in `UserDefaults` and advertises it in the Bonjour TXT record. The iPad reconciles browse results by this identity, with a compatibility fallback for Bonjour's numeric auto-rename suffixes. Browser refreshes use generation tokens so callbacks from a cancelled browser cannot restore stale entries. macOS Launch Services is also instructed to prohibit multiple SkeldriMac instances.
