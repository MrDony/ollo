import SwiftUI

/// What the background is doing. It holds still; a change of screen sends the light and
/// the wave to their new places, where they come to rest.
@MainActor
final class WaveState: ObservableObject {
    static let shared = WaveState()

    /// False while no Ollo window is showing, so nothing is drawn for nobody.
    @Published var isRunning = false
    /// True only for the few seconds after a change of screen.
    @Published private(set) var isMoving = false

    private var scene = WaveScene.home
    private(set) var level = Glide(WaveScene.home.level)
    private(set) var position = Glide(WaveScene.home.position, stiffness: 2.6)
    private(set) var large = Glide(WaveScene.home.glows.large)
    private(set) var small = Glide(WaveScene.home.glows.small)
    /// Goes up by one on every change; how far it still has to go is how rough it is.
    private(set) var ripple = Glide(0, stiffness: 2.6)
    private var settling: Task<Void, Never>?

    func show(_ next: WaveScene) {
        guard next != scene else { return }
        scene = next

        let now = Date.timeIntervalSinceReferenceDate
        level.move(to: next.level, at: now)
        position.move(to: next.position, at: now)
        large.move(to: WaveScene.shortestWay(from: large.destination, to: next.glows.large), at: now)
        small.move(to: WaveScene.shortestWay(from: small.destination, to: next.glows.small), at: now)
        ripple.move(to: ripple.destination + 1, at: now)

        isMoving = true
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { isMoving = false }
        }
    }
}

/// Near-black, two violet glows, a faint grid, a soft wave and two sparkles.
struct GradientWave: View {
    @ObservedObject var state = WaveState.shared
    /// True where the window is clear: what is behind it shows through, frosted.
    var seeThrough = false
    /// The corner of the frost, where the window has none of its own to clip it.
    var corner: CGFloat = 0

    /// With Reduce Transparency macOS paints a blur solid, so there it is a faint, sharp
    /// see-through instead.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var frosted: Bool { seeThrough && !reduceTransparency }
    private var backing: Color {
        Theme.deep.opacity(!seeThrough ? 1 : frosted ? 0.55 : 0.92)
    }
    /// The light is turned down: the night is mostly dark.
    private static let light = 0.62
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 1 / 60,
                paused: !(state.isRunning && state.isMoving) || reduceMotion)
        ) { context in
            let time = context.date.timeIntervalSinceReferenceDate

            Canvas { canvas, size in
                // With Reduce Motion everything jumps to its resting place.
                draw(in: &canvas, size: size, at: reduceMotion ? .greatestFiniteMagnitude : time)
            }
        }
        .background {
            if frosted { Frost(corner: corner) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, at time: Double) {
        // How rough the water still is: 1 just after a change, 0 at rest.
        let surge = reduceMotion
            ? 0 : min(1, abs(state.ripple.destination - state.ripple.value(at: time)))
        let phase = state.position.value(at: time)

        canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .color(backing))

        let swell = 1 + surge * 0.12
        var lit = canvas
        lit.opacity = Self.light
        glow(
            in: lit, size: size,
            centre: WaveScene.edgePoint(state.large.value(at: time)),
            reach: CGSize(width: 0.62 * swell, height: 0.68 * swell),
            stops: [
                .init(color: Theme.accent.opacity(0.92), location: 0),
                .init(color: Color(hex: 0x7A2DC4).opacity(0.55), location: 0.34),
                .init(color: Color(hex: 0x461676).opacity(0.22), location: 0.66),
                .init(color: .clear, location: 1),
            ])
        glow(
            in: lit, size: size,
            centre: WaveScene.edgePoint(state.small.value(at: time)),
            reach: CGSize(width: 0.34 * swell, height: 0.40 * swell),
            stops: [
                .init(color: Color(hex: 0xCD96FF).opacity(0.85), location: 0),
                .init(color: Color(hex: 0x9642E2).opacity(0.42), location: 0.4),
                .init(color: .clear, location: 1),
            ])

        wave(in: lit, size: size, level: state.level.value(at: time), phase: phase, surge: surge)
        grid(in: canvas, size: size, phase: phase, surge: surge)

        sparkle(
            in: canvas, at: CGPoint(x: size.width - 24 + 5 * sin(phase), y: 22 + 4 * cos(phase)),
            radius: 9 * (1 + surge * 0.5), opacity: 0.55 + surge * 0.4)
        sparkle(
            in: canvas,
            at: CGPoint(x: size.width - 20 - 5 * cos(phase), y: size.height - 22 + 4 * sin(phase)),
            radius: 6 * (1 + surge * 0.5), opacity: 0.5 + surge * 0.4)
    }

    /// An oval of light. `centre` and `reach` are in window widths and heights.
    private func glow(
        in canvas: GraphicsContext, size: CGSize, centre: CGPoint, reach: CGSize,
        stops: [Gradient.Stop]
    ) {
        var layer = canvas
        layer.translateBy(x: centre.x * size.width, y: centre.y * size.height)
        layer.scaleBy(x: reach.width * size.width, y: reach.height * size.height)
        layer.fill(
            Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
            with: .radialGradient(
                Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: 1))
    }

    /// Two faint swells along the bottom: gentle at rest, taller while the screen changes.
    private func wave(
        in canvas: GraphicsContext, size: CGSize, level: Double, phase: Double, surge: Double
    ) {
        for (lift, frequency, direction) in [(0.0, 1.1, 1.0), (-0.06, 1.6, -1.3)] {
            let base = 1 - (level + lift)
            let height = 0.028 + 0.05 * surge
            let shift = phase * direction

            var crest = Path()
            for step in 0...48 {
                let x = Double(step) / 48
                let y = base
                    + height * sin(x * frequency * 2 * .pi + shift)
                    + height * 0.45 * sin(x * frequency * 4.7 - shift * 1.6)
                let point = CGPoint(x: x * (size.width + 80) - 40, y: y * size.height)
                step == 0 ? crest.move(to: point) : crest.addLine(to: point)
            }

            var water = crest
            water.addLine(to: CGPoint(x: size.width + 40, y: size.height + 40))
            water.addLine(to: CGPoint(x: -40, y: size.height + 40))
            water.closeSubpath()

            canvas.drawLayer { layer in
                layer.addFilter(.blur(radius: 14))
                layer.fill(
                    water,
                    with: .linearGradient(
                        Gradient(colors: [Theme.accent.opacity(0.2 + 0.1 * surge), .clear]),
                        startPoint: CGPoint(x: 0, y: size.height * base),
                        endPoint: CGPoint(x: 0, y: size.height)))
                layer.stroke(
                    crest, with: .color(Theme.focus.opacity(0.16 + 0.2 * surge)), lineWidth: 6)
            }
        }
    }

    /// Straight at rest; a ripple passes through it while the screen changes.
    private func grid(in canvas: GraphicsContext, size: CGSize, phase: Double, surge: Double) {
        let spacing = 64.0
        let sway = 7 * surge
        var lines = Path()

        for x in stride(from: 30.0, to: size.width, by: spacing) {
            for (index, y) in stride(from: 0.0, through: size.height + 16, by: 16).enumerated() {
                let point = CGPoint(x: x + sway * sin(y / 90 + phase * 3), y: y)
                index == 0 ? lines.move(to: point) : lines.addLine(to: point)
            }
        }
        for y in stride(from: 26.0, to: size.height, by: spacing) {
            for (index, x) in stride(from: 0.0, through: size.width + 16, by: 16).enumerated() {
                let point = CGPoint(x: x, y: y + sway * sin(x / 90 + phase * 3))
                index == 0 ? lines.move(to: point) : lines.addLine(to: point)
            }
        }

        canvas.stroke(lines, with: .color(Theme.accent.opacity(0.13)), lineWidth: 1)
    }

    /// A four-pointed star.
    private func sparkle(
        in canvas: GraphicsContext, at centre: CGPoint, radius: CGFloat, opacity: Double
    ) {
        var star = Path()
        star.move(to: CGPoint(x: centre.x, y: centre.y - radius))
        for (dx, dy) in [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)] {
            star.addQuadCurve(
                to: CGPoint(x: centre.x + dx * radius, y: centre.y + dy * radius), control: centre)
        }

        canvas.drawLayer { layer in
            layer.addFilter(.shadow(color: Theme.accent, radius: 5))
            layer.fill(star, with: .color(Color(hex: 0xEBD7FF).opacity(opacity)))
        }
    }
}

/// Blurs whatever is behind the window.
private struct Frost: NSViewRepresentable {
    let corner: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        // SwiftUI's clip does not reach a blur of what is behind the window; a mask does.
        if corner > 0 { view.maskImage = Self.mask(corner) }
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}

    /// A rounded square that stretches from the middle.
    private static func mask(_ radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
