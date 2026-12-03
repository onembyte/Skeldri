import AppKit

/// Reuses bounded PNGs so repeated app requests do not redraw every workspace icon.
@MainActor
final class CachedAppIconRenderer: AppIconRendering {
    private struct CachedIcon {
        let url: URL
        let modifiedAt: Date?
        let png: Data?
    }

    private var cache: [String: CachedIcon] = [:]

    func png(for entry: AppEntry) -> Data? {
        let modifiedAt = (try? entry.url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate
        if let cached = cache[entry.bundleID], cached.url == entry.url, cached.modifiedAt == modifiedAt {
            return cached.png
        }
        let png = render(entry.url)
        cache[entry.bundleID] = CachedIcon(url: entry.url, modifiedAt: modifiedAt, png: png)
        return png
    }

    /// Yields after four icons so AppKit rendering leaves time for menu interaction.
    func prewarm(_ entries: [AppEntry]) async {
        for (index, entry) in entries.enumerated() {
            guard !Task.isCancelled else { return }
            _ = png(for: entry)
            if (index + 1).isMultiple(of: 4) {
                await Task.yield()
            }
        }
    }

    private func render(_ url: URL) -> Data? {
        autoreleasepool {
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: AppIcon.pixelSide, pixelsHigh: AppIcon.pixelSide,
                bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB,
                bitmapFormat: [], bytesPerRow: 0, bitsPerPixel: 0
            )?.retagging(with: .sRGB),
                  let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }

            let side = CGFloat(AppIcon.pixelSide)
            bitmap.size = NSSize(width: side, height: side)
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            let bounds = NSRect(x: 0, y: 0, width: side, height: side)
            NSColor.clear.setFill()
            bounds.fill(using: .copy)
            NSWorkspace.shared.icon(forFile: url.path).draw(
                in: bounds, from: .zero, operation: .sourceOver, fraction: 1
            )
            guard let png = bitmap.representation(using: .png, properties: [:]),
                  png.count <= AppIcon.maximumPNGBytes else { return nil }
            return png
        }
    }
}
