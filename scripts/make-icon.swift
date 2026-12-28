// Renders Ollo's app icon into an .iconset folder.
//
//   swift scripts/make-icon.swift /tmp/AppIcon.iconset
//   iconutil -c icns /tmp/AppIcon.iconset -o assets/AppIcon.icns
//
// The mark is the "halo": a polished ring in violet light on a near-black tile.
// It is drawn at 1024 x 1024 and scaled for the other sizes.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"

// MARK: - The halo: a ring lit from two sides, ray traced so its depth is real.

typealias V = SIMD3<Double>

func dot(_ a: V, _ b: V) -> Double { (a * b).sum() }
func unit(_ a: V) -> V { a / dot(a, a).squareRoot() }
func mix(_ a: V, _ b: V, _ t: Double) -> V { a + (b - a) * max(0, min(1, t)) }

let major = 0.62
let minor = 0.235

/// Turned around the vertical axis, leaned back, then rolled: the pose of the menu bar glyph.
func toRing(_ p: V) -> V {
    let (roll, lean, turn) = (-0.42, 0.42, 0.62)
    var q = V(p.x * cos(roll) - p.y * sin(roll), p.x * sin(roll) + p.y * cos(roll), p.z)
    q = V(q.x, q.y * cos(lean) - q.z * sin(lean), q.y * sin(lean) + q.z * cos(lean))
    return V(q.x * cos(turn) + q.z * sin(turn), q.y, -q.x * sin(turn) + q.z * cos(turn))
}

func distance(_ p: V) -> Double {
    let q = toRing(p)
    let ring = (q.x * q.x + q.y * q.y).squareRoot() - major
    return (ring * ring + q.z * q.z).squareRoot() - minor
}

/// The distance along a straight-on ray to the ring, or nil if it misses.
func hit(_ x: Double, _ y: Double) -> V? {
    var z = 2.0
    for _ in 0..<96 {
        let d = distance(V(x, y, z))
        if d < 0.0004 { return V(x, y, z) }
        z -= d
        if z < -2 { break }
    }
    return nil
}

func normal(_ p: V) -> V {
    let e = 0.0005
    return unit(V(
        distance(p + V(e, 0, 0)) - distance(p - V(e, 0, 0)),
        distance(p + V(0, e, 0)) - distance(p - V(0, e, 0)),
        distance(p + V(0, 0, e)) - distance(p - V(0, 0, e))))
}

/// Polished metal: what the surface reflects, more than what falls on it.
func shade(_ p: V) -> V {
    let n = normal(p)
    let view = V(0, 0, 1)
    let r = n * (2 * dot(n, view)) - view

    // The "room" the ring mirrors: violet below, near white above.
    var room = mix(V(0.10, 0.04, 0.24), V(0.55, 0.30, 0.95), (r.y + 0.9) / 0.9)
    room = mix(room, V(0.90, 0.84, 1.0), (r.y - 0.05) / 0.75)
    // A pink light low on the right and a blue one on the left.
    room += V(1.0, 0.36, 0.72) * pow(max(0, dot(r, unit(V(0.9, -0.35, 0.25)))), 5) * 0.85
    room += V(0.30, 0.55, 1.0) * pow(max(0, dot(r, unit(V(-0.95, -0.1, 0.2)))), 6) * 0.75

    // Two soft boxes give the sharp catches of light.
    let key = pow(max(0, dot(r, unit(V(-0.45, 0.7, 0.55)))), 28)
    let rim = pow(max(0, dot(r, unit(V(0.65, 0.55, 0.3)))), 70)
    let edge = pow(1 - max(0, n.z), 3)

    // The inside of the hole is shadowed by the rest of the ring.
    var shadow = 0.0
    for step in 1...5 {
        let reach = Double(step) * 0.06
        shadow += max(0, reach - distance(p + n * reach)) / Double(1 << step)
    }
    let open = max(0.25, 1 - shadow * 9)

    let color = room * open + V(repeating: key * 0.95 + rim * 0.8) + V(0.55, 0.35, 0.95) * edge * 0.35
    return V(min(1, color.x), min(1, color.y), min(1, color.z))
}

/// The ring on a clear background, supersampled for smooth edges.
func halo(pixels: Int) -> CGImage {
    var bytes = [UInt8](repeating: 0, count: pixels * pixels * 4)
    let samples = 3
    // The ring spans about 1.7 units; leave a little air around it.
    let span = 2.0

    bytes.withUnsafeMutableBufferPointer { buffer in
        nonisolated(unsafe) let out = buffer
        DispatchQueue.concurrentPerform(iterations: pixels) { row in
            for column in 0..<pixels {
                var sum = V(0, 0, 0)
                var covered = 0.0
                for sy in 0..<samples {
                    for sx in 0..<samples {
                        let u = (Double(column) + (Double(sx) + 0.5) / Double(samples)) / Double(pixels)
                        let v = (Double(row) + (Double(sy) + 0.5) / Double(samples)) / Double(pixels)
                        if let p = hit((u - 0.5) * span, (0.5 - v) * span) {
                            sum += shade(p)
                            covered += 1
                        }
                    }
                }
                let total = Double(samples * samples)
                let i = (row * pixels + column) * 4
                // Premultiplied alpha.
                out[i] = UInt8(sum.x / total * 255)
                out[i + 1] = UInt8(sum.y / total * 255)
                out[i + 2] = UInt8(sum.z / total * 255)
                out[i + 3] = UInt8(covered / total * 255)
            }
        }
    }

    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    return CGImage(
        width: pixels, height: pixels, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: pixels * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
}

// MARK: - The tile

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray,
        locations: nil)!
}

let ring = halo(pixels: 1024)

func draw(in context: CGContext, size: CGFloat) {
    context.saveGState()
    context.scaleBy(x: size / 1024, y: size / 1024)

    // macOS icon grid: an 824 pt tile centred on a 1024 pt canvas.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: CGColor(gray: 0, alpha: 0.4))
    context.addPath(path)
    context.setFillColor(color(0.04, 0.02, 0.08))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(path)
    context.clip()

    // A dark violet glow rising from below the ring.
    context.drawRadialGradient(
        gradient([color(0.30, 0.12, 0.52), color(0.09, 0.04, 0.17), color(0.035, 0.022, 0.06)]),
        startCenter: CGPoint(x: 420, y: 240), startRadius: 0,
        endCenter: CGPoint(x: 512, y: 430), endRadius: 640,
        options: [.drawsAfterEndLocation])

    // A faint highlight along the top edge.
    context.drawLinearGradient(
        gradient([color(1, 1, 1, 0.10), color(1, 1, 1, 0)]),
        start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.midY + 120), options: [])

    context.setShadow(offset: CGSize(width: 0, height: -26), blur: 60, color: color(0, 0, 0, 0.65))
    context.draw(ring, in: CGRect(x: 512 - 372, y: 512 - 372, width: 744, height: 744))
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
