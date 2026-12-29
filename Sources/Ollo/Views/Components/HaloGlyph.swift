import AppKit

/// Ollo's mark: a flat, slightly tilted ring. The menu bar and the side bar draw it from
/// here; `scripts/make-icon.swift` draws the same shape for the app icon.
enum HaloGlyph {
    /// A template image, so it takes the colour of wherever it is shown.
    static func image(side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            let transform = NSAffineTransform()
            transform.translateX(by: side / 2, yBy: side / 2)
            transform.scale(by: side / 18)
            transform.rotate(byDegrees: -8)
            transform.concat()

            let ring = NSBezierPath(ovalIn: NSRect(x: -6.5, y: -8, width: 13, height: 16))
            ring.appendOval(in: NSRect(x: -2.2, y: -4.6, width: 6, height: 9.6))
            ring.windingRule = .evenOdd
            NSColor.black.setFill()
            ring.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Ollo"
        return image
    }
}
