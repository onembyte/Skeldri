import Foundation

/// Keeps Shortcuts' nested callback links testable without opening another app.
enum ShortcutCallbackURL {
    static let scheme = "skeldri"
    static let cancelledMessage = "The shortcut was cancelled on the Mac."
    static let unknownErrorMessage = "The shortcut failed on the Mac."

    struct Result: Equatable, Sendable {
        let token: UUID
        let outcome: ActionOutcome
    }

    /// Each invocation gets distinct callbacks so concurrent runs cannot share results.
    static func run(shortcutNamed name: String, token: UUID) -> URL? {
        var items = [URLQueryItem(name: "name", value: name)]
        for status in ["success", "error", "cancel"] {
            guard let callback = url(scheme: scheme, host: "shortcut-result", queryItems: [
                URLQueryItem(name: "token", value: token.uuidString),
                URLQueryItem(name: "status", value: status),
            ]) else { return nil }
            items.append(URLQueryItem(name: "x-\(status)", value: callback.absoluteString))
        }
        return url(scheme: "shortcuts", host: "x-callback-url", path: "/run-shortcut", queryItems: items)
    }

    /// Any app can send a callback, so only a well-formed result reaches token matching.
    static func result(from url: URL) -> Result? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == scheme, components.host == "shortcut-result" else { return nil }
        let items = components.queryItems ?? []
        let tokens = items.filter { $0.name == "token" }
        let statuses = items.filter { $0.name == "status" }
        guard tokens.count == 1, statuses.count == 1,
              let tokenString = tokens.first?.value, let token = UUID(uuidString: tokenString),
              let status = statuses.first?.value else { return nil }

        let outcome: ActionOutcome
        switch status {
        case "success":
            outcome = .succeeded
        case "error":
            let message = items.first { $0.name == "errorMessage" }?.value
            outcome = .failure(message ?? unknownErrorMessage)
        case "cancel":
            outcome = .failure(cancelledMessage)
        default:
            return nil
        }
        return Result(token: token, outcome: outcome)
    }

    /// Query values must escape delimiters even when URLComponents would allow them.
    private static func url(
        scheme: String, host: String, path: String = "", queryItems: [URLQueryItem]
    ) -> URL? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var encodedItems: [URLQueryItem] = []
        for item in queryItems {
            guard let value = item.value?.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
            encodedItems.append(URLQueryItem(name: item.name, value: value))
        }
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = path
        components.percentEncodedQueryItems = encodedItems
        return components.url
    }
}

/// These are the application folders the sandbox could read in spike K2.
enum InstalledAppFolders {
    static let standard = [
        "/Applications", "/Applications/Utilities",
        "/System/Applications", "/System/Applications/Utilities",
    ]
}
