import Foundation
import Testing

struct ShortcutCallbackURLTests {
    private let token = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!

    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    /// Shortcuts' x-callback form runs a shortcut by name and reports back by
    /// opening one of the three callback links.
    @Test func buildsAnXCallbackRunLink() throws {
        let url = try #require(ShortcutCallbackURL.run(shortcutNamed: "Twingate On", token: token))
        #expect(url.scheme == "shortcuts")
        #expect(url.host == "x-callback-url")
        #expect(url.path == "/run-shortcut")
        let items = query(url)
        #expect(items["name"] == "Twingate On")
        for (key, status) in [("x-success", "success"), ("x-error", "error"), ("x-cancel", "cancel")] {
            let callback = try #require(items[key].flatMap(URL.init(string:)))
            #expect(callback.scheme == ShortcutCallbackURL.scheme)
            #expect(callback.host == "shortcut-result")
            #expect(query(callback) == ["token": token.uuidString, "status": status])
        }
    }

    @Test func namesWithReservedCharactersSurvive() throws {
        let url = try #require(ShortcutCallbackURL.run(shortcutNamed: "VPN & Work? #2", token: token))
        #expect(query(url)["name"] == "VPN & Work? #2")
    }

    @Test func readsSuccess() throws {
        let url = try #require(URL(string: "skeldri://shortcut-result?token=\(token.uuidString)&status=success"))
        let result = try #require(ShortcutCallbackURL.result(from: url))
        #expect(result.token == token)
        #expect(result.outcome == .succeeded)
    }

    /// Shortcuts adds `errorMessage` to the x-error link.
    @Test func readsAnErrorWithItsMessage() throws {
        let url = try #require(URL(string:
            "skeldri://shortcut-result?token=\(token.uuidString)&status=error&errorMessage=Needs%20a%20password"))
        #expect(ShortcutCallbackURL.result(from: url)?.outcome == .failed(message: "Needs a password"))
    }

    @Test func anErrorWithoutAMessageStillFails() throws {
        let url = try #require(URL(string: "skeldri://shortcut-result?token=\(token.uuidString)&status=error"))
        #expect(ShortcutCallbackURL.result(from: url)?.outcome == .failed(message: ShortcutCallbackURL.unknownErrorMessage))
    }

    @Test func readsACancel() throws {
        let url = try #require(URL(string: "skeldri://shortcut-result?token=\(token.uuidString)&status=cancel"))
        #expect(ShortcutCallbackURL.result(from: url)?.outcome == .failed(message: ShortcutCallbackURL.cancelledMessage))
    }

    @Test func cutsALongErrorMessage() throws {
        let long = String(repeating: "x", count: ActionOutcome.maximumMessageLength + 20)
        let url = try #require(URL(string: "skeldri://shortcut-result?token=\(token.uuidString)&status=error&errorMessage=\(long)"))
        guard case let .failed(message)? = ShortcutCallbackURL.result(from: url)?.outcome else {
            Issue.record("expected a failure"); return
        }
        #expect(message.count == ActionOutcome.maximumMessageLength)
    }

    /// Any app can open a skeldri:// link, so anything malformed is ignored.
    @Test func ignoresLinksThatAreNotOurs() {
        for text in [
            "https://shortcut-result?token=\(token.uuidString)&status=success",
            "skeldri://elsewhere?token=\(token.uuidString)&status=success",
            "skeldri://shortcut-result?status=success",
            "skeldri://shortcut-result?token=not-a-uuid&status=success",
            "skeldri://shortcut-result?token=\(token.uuidString)&status=maybe",
        ] {
            #expect(ShortcutCallbackURL.result(from: URL(string: text)!) == nil, "\(text)")
        }
    }

    @Test func standardApplicationFoldersAreTheOnesTheSandboxCanRead() {
        #expect(InstalledAppFolders.standard == [
            "/Applications", "/Applications/Utilities",
            "/System/Applications", "/System/Applications/Utilities",
        ])
    }
}
