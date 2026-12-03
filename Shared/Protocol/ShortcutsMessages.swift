import Foundation

/// The Mac offers application metadata without exposing filesystem paths.
struct AppListing: Codable, Equatable, Sendable {
    static let maximumBundleIDBytes = 255
    static let maximumNameBytes = 256

    let bundleID: String
    let name: String

    init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case bundleID, name
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let bundleID = try container.decode(String.self, forKey: .bundleID)
        let name = try container.decode(String.self, forKey: .name)

        guard !bundleID.isEmpty, bundleID.utf8.count <= Self.maximumBundleIDBytes else {
            throw DecodingError.dataCorruptedError(
                forKey: .bundleID,
                in: container,
                debugDescription: "Application bundle identifier is outside supported bounds."
            )
        }
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              name.utf8.count <= Self.maximumNameBytes else {
            throw DecodingError.dataCorruptedError(
                forKey: .name,
                in: container,
                debugDescription: "Application name is outside supported bounds."
            )
        }

        self.init(bundleID: bundleID, name: name)
    }
}

/// Icons travel separately so application names can arrive before their images.
struct AppIcon: Codable, Equatable, Sendable {
    /// The Mac draws each icon this many pixels square.
    static let pixelSide = 160
    /// The iPad shows icons this many points square: two pixels per point,
    /// sharp on a Retina screen.
    static let displayPoints = pixelSide / 2
    /// Over the 101 apps on a typical Mac at 160 px, the largest PNG measured
    /// 31 KB (2026-12-03); an icon over this cap is left out, not sent.
    static let maximumPNGBytes = 48 * 1024

    let bundleID: String
    let png: Data

    init(bundleID: String, png: Data) {
        self.bundleID = bundleID
        self.png = png
    }

    private enum CodingKeys: String, CodingKey {
        case bundleID, png
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let bundleID = try container.decode(String.self, forKey: .bundleID)
        let png = try container.decode(Data.self, forKey: .png)

        guard !bundleID.isEmpty, bundleID.utf8.count <= AppListing.maximumBundleIDBytes else {
            throw DecodingError.dataCorruptedError(
                forKey: .bundleID,
                in: container,
                debugDescription: "Application bundle identifier is outside supported bounds."
            )
        }
        guard png.count <= Self.maximumPNGBytes else {
            throw DecodingError.dataCorruptedError(
                forKey: .png,
                in: container,
                debugDescription: "Application icon exceeds the supported PNG size."
            )
        }

        self.init(bundleID: bundleID, png: png)
    }
}

/// The iPad can explain that the Mac's owner has not enabled the section.
enum ShortcutsUnavailableReason: String, Codable, Equatable, Sendable {
    case turnedOff
}

/// Correlated results distinguish launching an action from its eventual completion.
enum ActionOutcome: Codable, Equatable, Sendable {
    case started
    case succeeded
    case failed(message: String)
    case refused(ActionRequestPolicy.RefusalReason)

    static let maximumMessageLength = 200

    /// System errors may be long, so the Mac truncates them before transmission.
    static func failure(_ message: String) -> ActionOutcome {
        .failed(message: String(message.prefix(maximumMessageLength)))
    }

    /// Preserve Swift's enum wire shape while validating untrusted failure text.
    private enum WireOutcome: Decodable {
        case started
        case succeeded
        case failed(message: String)
        case refused(ActionRequestPolicy.RefusalReason)
    }

    private enum FailureCodingKeys: String, CodingKey {
        case failed
    }

    init(from decoder: any Decoder) throws {
        switch try WireOutcome(from: decoder) {
        case .started:
            self = .started
        case .succeeded:
            self = .succeeded
        case let .failed(message):
            guard message.count <= Self.maximumMessageLength else {
                let container = try decoder.container(keyedBy: FailureCodingKeys.self)
                throw DecodingError.dataCorruptedError(
                    forKey: .failed,
                    in: container,
                    debugDescription: "Action failure message exceeds the supported length."
                )
            }
            self = .failed(message: message)
        case let .refused(reason):
            self = .refused(reason)
        }
    }
}

/// Leave room for base64 and JSON overhead within the control frame limit.
enum AppIconBatching {
    static let defaultMaximumBytes = 512 * 1024

    /// Keep icon order and send an icon larger than the budget on its own.
    static func batches(_ icons: [AppIcon], maximumBytes: Int = defaultMaximumBytes) -> [[AppIcon]] {
        let budget = max(0, maximumBytes)
        var result: [[AppIcon]] = []
        var batch: [AppIcon] = []
        var batchBytes = 0

        for icon in icons {
            if !batch.isEmpty, icon.png.count > budget - batchBytes {
                result.append(batch)
                batch = []
                batchBytes = 0
            }
            batch.append(icon)
            batchBytes += icon.png.count
        }
        if !batch.isEmpty { result.append(batch) }
        return result
    }
}
