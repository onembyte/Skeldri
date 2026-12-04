import SwiftUI

/// In-app disclosure required for a feature that transmits screen and pointer
/// data. It intentionally mirrors the App Store privacy answers so the product,
/// metadata, and runtime behavior cannot drift unnoticed.
struct PrivacyNoticeView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Data collection") {
                    Text("Skeldri does not collect analytics, diagnostics, advertising data, account data, or personal information. It has no cloud service or third-party SDK.")
                }
                Section("Local connection") {
                    Text("After you approve a connection on the Mac, screen video, annotations, and optional pointer commands travel directly between your Mac and iPad on the same local network. Skeldri does not store or forward the screen stream. Older iPads can connect only if Allow older iPads is turned on in the Mac menu.")
                }
                Section("Shortcuts") {
                    Text("Off until you turn on Allow Shortcuts from iPad on the Mac. Then the iPad receives your buttons' names and symbols and the names and icons of the Mac's apps, and can run only those buttons or open those apps. It also sees whether each VPN you added is connected and the Mac's volume, and can switch those VPNs and set the volume. Shortcut names and VPN settings stay on the Mac; no sound is sent.")
                }
                Section("On-device storage") {
                    Text("The apps store only local preferences, such as trackpad sensitivity, and a random identifier the Mac announces on the local network so the iPad can tell Macs apart. Removing the app removes them.")
                }
                Section("Permissions") {
                    Text("Screen Recording is used only to show the display or window you select. Local Network is used only to discover and connect Skeldri devices. Pointer Control is optional and is active only while Trackpad mode is selected.")
                }
            }
            .navigationTitle("Privacy")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 420)
    }
}
