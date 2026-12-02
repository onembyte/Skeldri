# Skeldri branding

Skeldri's flowing rune mark abstracts Ansuz, representing communication, into the open angle of Kenaz, representing craft. Three parallel ribbons travel through a single controlled turn: a visual shorthand for responsive input moving between iPad and Mac.

The application icon uses a cyan-to-cobalt ribbon on a deep midnight field. The macOS menu-bar asset reduces the same silhouette to a monochrome vector template so AppKit can adapt it to the current menu-bar appearance and keep it legible at small sizes.

The artwork is original rune-inspired branding, not a claim of a historically attested bindrune or a definitive translation of historical rune meanings.

## Icon sources

- **Mac:** `macOS/AppIcon.icon`, an Icon Composer file. Its background is the
  midnight fill as an automatic gradient (sRGB 0.024, 0.047, 0.153), and its only
  layer is the ribbon, lifted onto transparency from the original 1024-pixel
  artwork without redrawing it. Xcode builds the Liquid Glass icon for macOS 26
  and later and a classic rounded `AppIcon.icns` for macOS 15 from this one file.
  Edit it in Icon Composer, which ships inside Xcode.
- **iPad:** `iPadOS/Assets.xcassets/AppIcon.appiconset`, the full-bleed square
  that iPadOS masks itself.
