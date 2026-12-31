import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum EditorRenderer {
    /// Mark sizes scale with the image so they look the same on a 1x and a Retina capture.
    static func unit(for size: CGSize) -> CGFloat {
        max(1, max(size.width, size.height) / 900)
    }

    static func lineWidth(unit: CGFloat) -> CGFloat { 3 * unit }
    static func fontSize(unit: CGFloat) -> CGFloat { 18 * unit }

    /// The two barbs and the tip of an arrow, used by both the preview and the export.
    static func arrowHead(
        from start: CGPoint, to end: CGPoint, unit: CGFloat, size: CGFloat = 1
    ) -> [CGPoint] {
        let angle = atan2(end.y - start.y, end.x - start.x)
        // Grows with the line, but more gently.
        let length = 14 * unit * (1 + size) / 2
        let spread = CGFloat.pi / 7
        return [
            CGPoint(x: end.x - length * cos(angle - spread), y: end.y - length * sin(angle - spread)),
            end,
            CGPoint(x: end.x - length * cos(angle + spread), y: end.y - length * sin(angle + spread)),
        ]
    }

    static func normalized(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    static func rotated(_ image: CGImage, quarterTurns: Int) -> CGImage {
        let turns = ((quarterTurns % 4) + 4) % 4
        guard turns != 0 else { return image }
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        let size = EditorDocument.rotatedSize(CGSize(width: w, height: h), quarterTurns: turns)
        guard let context = makeContext(width: Int(size.width), height: Int(size.height)) else {
            return image
        }
        context.translateBy(x: size.width / 2, y: size.height / 2)
        context.rotate(by: -CGFloat.pi / 2 * CGFloat(turns))  // negative is clockwise
        context.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        return context.makeImage() ?? image
    }

    /// The finished picture: rotated, marked up, cropped. `base` is not changed.
    static func render(base: CGImage, document: EditorDocument) -> CGImage? {
        let rotatedBase = rotated(base, quarterTurns: document.quarterTurns)
        let width = rotatedBase.width
        let height = rotatedBase.height
        guard let context = makeContext(width: width, height: height) else { return nil }

        context.draw(rotatedBase, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Work in top-left coordinates, like the editor.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        let unit = unit(for: CGSize(width: width, height: height))

        // What hides the picture first, so arrows and words stay readable on top.
        for annotation in document.annotations where annotation.kind.hides {
            let area = normalized(annotation.start, annotation.end)
            if annotation.kind == .cover {
                context.setFillColor(coverColor)
                context.fill(area)
            } else if let mosaic = mosaic(of: rotatedBase, in: area, unit: unit) {
                context.saveGState()
                // The context is upside down; a picture has to be turned back to be drawn.
                context.translateBy(x: mosaic.area.minX, y: mosaic.area.maxY)
                context.scaleBy(x: 1, y: -1)
                context.interpolationQuality = .none
                context.draw(mosaic.image, in: CGRect(origin: .zero, size: mosaic.area.size))
                context.restoreGState()
            }
        }

        for annotation in document.annotations where !annotation.kind.hides {
            draw(
                annotation, in: context, unit: unit,
                number: document.stepNumber(of: annotation.id))
        }

        guard let full = context.makeImage() else { return nil }
        guard let crop = document.crop else { return full }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let clamped = crop.integral.intersection(bounds)
        guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1 else { return full }
        return full.cropping(to: clamped)
    }

    static let coverColor = CGColor(red: 0.08, green: 0.07, blue: 0.1, alpha: 1)

    /// The part of `image` under `area` shrunk to a few blocks. Stretched back without
    /// smoothing, it reads as a mosaic.
    static func mosaic(
        of image: CGImage, in area: CGRect, unit: CGFloat
    ) -> (image: CGImage, area: CGRect)? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let area = area.integral.intersection(bounds)
        guard !area.isNull, area.width >= 1, area.height >= 1,
            let piece = image.cropping(to: area)
        else { return nil }

        // Big blocks: at most two down a line of text.
        let block = max(12 * unit, min(area.width, area.height) / 2)
        let columns = max(1, Int(area.width / block)), rows = max(1, Int(area.height / block))
        guard let small = makeContext(width: columns, height: rows) else { return nil }
        small.interpolationQuality = .high
        small.draw(piece, in: CGRect(x: 0, y: 0, width: columns, height: rows))

        return small.makeImage().map { ($0, area) }
    }

    static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }

    // MARK: - Private

    private static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    /// What the number on a step is written in, so that it reads on its circle.
    static func numberColor(on color: EditorColor) -> NSColor {
        color == .white || color == .yellow || color == .green ? .black : .white
    }

    static let highlightOpacity: CGFloat = 0.38

    private static func draw(
        _ a: Annotation, in context: CGContext, unit: CGFloat, number: Int?
    ) {
        context.saveGState()
        defer { context.restoreGState() }

        context.setStrokeColor(a.color.cgColor)
        context.setFillColor(a.color.cgColor)
        context.setLineWidth(lineWidth(unit: unit) * a.size)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch a.kind {
        case .blur, .cover:
            break  // drawn before the other marks

        case .highlight:
            context.setFillColor(a.color.cgColor.copy(alpha: highlightOpacity) ?? a.color.cgColor)
            context.fill(normalized(a.start, a.end))

        case .step:
            let circle = a.bounds(unit: unit)
            context.fillEllipse(in: circle)
            let label = NSAttributedString(
                string: "\(number ?? 1)",
                attributes: [
                    .font: NSFont.systemFont(ofSize: fontSize(unit: unit) * a.size, weight: .bold),
                    .foregroundColor: numberColor(on: a.color),
                ])
            let space = label.size()
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            label.draw(
                at: CGPoint(x: circle.midX - space.width / 2, y: circle.midY - space.height / 2))
            NSGraphicsContext.restoreGraphicsState()

        case .rectangle:
            context.stroke(normalized(a.start, a.end))

        case .ellipse:
            context.strokeEllipse(in: normalized(a.start, a.end))

        case .line:
            context.move(to: a.start)
            context.addLine(to: a.end)
            context.strokePath()

        case .arrow:
            context.move(to: a.start)
            context.addLine(to: a.end)
            context.strokePath()
            let head = arrowHead(from: a.start, to: a.end, unit: unit, size: a.size)
            context.move(to: head[0])
            context.addLine(to: head[1])
            context.addLine(to: head[2])
            context.strokePath()

        case .text(let string):
            let graphics = NSGraphicsContext(cgContext: context, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
            shadow.shadowBlurRadius = 2 * unit
            shadow.shadowOffset = NSSize(width: 0, height: -unit)
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: fontSize(unit: unit) * a.size, weight: .bold),
                .foregroundColor: NSColor(cgColor: a.color.cgColor) ?? NSColor.red,
                .shadow: shadow,
            ]
            NSAttributedString(string: string, attributes: attributes).draw(at: a.start)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}
