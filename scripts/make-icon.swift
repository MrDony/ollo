// Renders Ollo's app icon into an .iconset folder.
//
//   swift scripts/make-icon.swift /tmp/AppIcon.iconset
//   iconutil -c icns /tmp/AppIcon.iconset -o assets/AppIcon.icns
//
// The design matches the launcher header: a violet gradient tile with a white
// viewfinder. It is drawn at 1024 x 1024 and scaled for the other sizes.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"

func draw(in context: CGContext, size: CGFloat) {
    context.saveGState()
    context.scaleBy(x: size / 1024, y: size / 1024)

    // macOS icon grid: an 824 pt tile centred on a 1024 pt canvas.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    // Soft shadow under the tile.
    context.saveGState()
    context.setShadow(
        offset: CGSize(width: 0, height: -14),
        blur: 28,
        color: CGColor(gray: 0, alpha: 0.35)
    )
    context.addPath(path)
    context.setFillColor(CGColor(red: 0.37, green: 0.36, blue: 0.91, alpha: 1))
    context.fillPath()
    context.restoreGState()

    // Gradient fill, top-left to bottom-right (same colours as the header).
    context.saveGState()
    context.addPath(path)
    context.clip()

    let colors =
        [
            CGColor(red: 0.62, green: 0.57, blue: 1.0, alpha: 1),
            CGColor(red: 0.37, green: 0.36, blue: 0.91, alpha: 1),
        ] as CFArray

    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])
    {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: tile.minX, y: tile.maxY),
            end: CGPoint(x: tile.maxX, y: tile.minY),
            options: []
        )
    }

    // A faint highlight along the top edge.
    let highlight =
        [
            CGColor(gray: 1, alpha: 0.18),
            CGColor(gray: 1, alpha: 0),
        ] as CFArray

    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceGray(), colors: highlight, locations: [0, 1])
    {
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: tile.maxY),
            end: CGPoint(x: 0, y: tile.midY),
            options: []
        )
    }

    context.restoreGState()

    // Viewfinder: four corner brackets.
    let side: CGFloat = 430
    let arm: CGFloat = 150
    let box = CGRect(x: 512 - side / 2, y: 512 - side / 2, width: side, height: side)

    context.setStrokeColor(CGColor(gray: 1, alpha: 1))
    context.setLineWidth(58)
    context.setLineCap(.round)
    context.setLineJoin(.round)

    func corner(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
        context.move(to: CGPoint(x: x + dx * arm, y: y))
        context.addLine(to: CGPoint(x: x, y: y))
        context.addLine(to: CGPoint(x: x, y: y + dy * arm))
        context.strokePath()
    }

    corner(box.minX, box.minY, 1, 1)
    corner(box.maxX, box.minY, -1, 1)
    corner(box.minX, box.maxY, 1, -1)
    corner(box.maxX, box.maxY, -1, -1)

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
