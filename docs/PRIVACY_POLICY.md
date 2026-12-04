# Skeldri Privacy Policy

Last updated: December 2, 2026

<!-- Before publishing: settle the [D6] paragraph and fill in the [D4] contact,
then delete this comment and every bracketed marker. The in-app notice
(Shared/UI/PrivacyNoticeView.swift) must keep saying the same things. -->

Skeldri is a Mac app and an iPad app that work together on your own local network. It does not collect, keep, sell or share personal data. It has no accounts, servers, advertising, analytics, tracking or third-party code.

## What travels between your devices

Nothing is shared until you choose **Allow** on the Mac for a specific iPad. After that, and only while the session lasts:

- the Mac sends the iPad a live picture of the display you selected, or, in Read mode, of the one window or display you chose to share;
- the iPad sends the Mac your drawing strokes and, only in Trackpad mode, pointer movements, clicks, scrolling and zoom.

This content goes directly between the two devices on your local network. It never passes through the developer or any server, and Skeldri does not record it or save it to disk. Ending the session on the iPad stops it at once.

[D6] The connection is encrypted with TLS 1.3, using a pairing code shown on your Mac.
[D6] The connection is not encrypted, so use Skeldri on networks you trust, such as your home or office network.

To be found by the iPad, the Mac announces itself on the local network with Bonjour while Skeldri is open. The announcement carries the Mac's computer name, the same name it uses for file sharing and AirDrop, and a random identifier that Skeldri creates on first launch so the iPad can tell two Macs with the same name apart. The identifier is not derived from your device or your identity, and it is never sent anywhere else.

## Older iPads

The **Allow older iPads** setting on the Mac is off by default. When you turn it on, the Mac also accepts Skeldri Afi, a companion app for iPads that cannot run current iPadOS. Afi sends and receives the same kinds of content under the same **Allow** step. It is not distributed through the App Store; owners install it over USB.

## Shortcuts

**Allow Shortcuts from iPad** on the Mac is off by default. When you turn it on, an approved iPad can show buttons you created on the Mac and the apps in the Mac's Applications folders:

- the Mac sends the iPad each button's name and symbol, and each app's name, identifier and a small icon;
- the iPad sends which button or app you tapped, and the Mac sends back whether it worked;
- for each VPN key you add, the Mac sends whether that VPN is connected; the VPN's settings stay on the Mac;
- the Mac sends its output volume and whether it is muted, and the iPad sends the volume or mute you set. No sound travels between the devices.

The names of your shortcuts never leave the Mac. The Mac runs them through Apple's Shortcuts app, which may ask for its own permissions the first time a shortcut does something new. The iPad can only run buttons you added and open apps from the list the Mac sent; it cannot name anything else.

## What stays on each device

The apps store only their own settings: drawing colors, trackpad speed and sensitivity, whether older iPads are allowed, which setup steps you have completed, the Shortcuts switch and your list of buttons, and the Mac's random network identifier described above. These settings stay on the device, and deleting the app removes them.

## Permissions

- **Screen Recording (Mac):** to show the selected display or window on your iPad.
- **Accessibility (Mac, optional):** to move the pointer, click and scroll, only while Trackpad mode is in use.
- **Local Network (Mac and iPad):** to find each other and connect directly.

Skeldri never asks for your camera, microphone, location, contacts or photos, and never types text on your Mac.

## Contact

Questions about this policy: [D4 support contact].
