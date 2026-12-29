// Renders Ollo's app icon into an .iconset folder.
//
//   swift scripts/make-icon.swift /tmp/AppIcon.iconset
//   iconutil -c icns /tmp/AppIcon.iconset -o assets/AppIcon.icns
//
// The mark is the flat ring of the menu bar and side bar (HaloGlyph.swift), in white on a
// near-black tile lit by Ollo's violet. It is drawn at 1024 x 1024 and scaled down.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"

// MARK: - The tile

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
        locations: nil)!
}

func draw(in context: CGContext, size: CGFloat) {
    context.saveGState()
    context.scaleBy(x: size / 1024, y: size / 1024)

    // macOS icon grid: an 824 pt tile centred on a 1024 pt canvas.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: CGColor(gray: 0, alpha: 0.4))
    context.addPath(path)
    context.setFillColor(color(0.031, 0.016, 0.051))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(path)
    context.clip()

    // Violet light in two opposite corners, as in the app.
    for (centre, radius, strength) in [
        (CGPoint(x: tile.minX, y: tile.minY), 700.0, 0.95),
        (CGPoint(x: tile.maxX, y: tile.maxY), 420.0, 0.6),
    ] {
        context.drawRadialGradient(
            gradient([color(0.635, 0.294, 0.941, strength), color(0.635, 0.294, 0.941, 0)]),
            startCenter: centre, startRadius: 0, endCenter: centre, endRadius: radius, options: [])
    }

    // The ring, in the proportions of HaloGlyph's 18 point box.
    context.translateBy(x: 512, y: 512)
    context.scaleBy(x: 33, y: 33)
    context.rotate(by: -8 * .pi / 180)
    context.addEllipse(in: CGRect(x: -6.5, y: -8, width: 13, height: 16))
    context.addEllipse(in: CGRect(x: -2.2, y: -4.6, width: 6, height: 9.6))
    context.setFillColor(color(1, 1, 1))
    context.fillPath(using: .evenOdd)
    context.restoreGState()

    context.addPath(path)
    context.setStrokeColor(color(1, 1, 1, 0.12))
    context.setLineWidth(3)
    context.strokePath()

    context.restoreGState()
}

func writePNG(pixels: Int, to url: URL) {
    guard
        let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else {
        fatalError("could not create a \(pixels) px context")
    }

    context.interpolationQuality = .high
    draw(in: context, size: CGFloat(pixels))

    guard
        let image = context.makeImage(),
        let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else {
        fatalError("could not write \(url.path)")
    }

    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("could not finish \(url.path)") }
}

let folder = URL(fileURLWithPath: output)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

// (file name, pixel size) pairs required by iconutil.
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

for (name, pixels) in sizes {
    writePNG(pixels: pixels, to: folder.appendingPathComponent(name))
}

print("Wrote \(sizes.count) images to \(folder.path)")
