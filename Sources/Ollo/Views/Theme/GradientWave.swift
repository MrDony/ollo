import SwiftUI

/// What the background is doing: it drifts all the time, travels when the screen changes
/// and ripples when the selection moves.
@MainActor
final class WaveState: ObservableObject {
    static let shared = WaveState()

    /// False while no Ollo window is showing, so nothing is drawn for nobody.
    @Published var isRunning = false

    private(set) var level = Glide(WaveScene.home.level)
    private(set) var position = Glide(WaveScene.home.position, stiffness: 2.4)
    private(set) var ripple = Glide(0, stiffness: 2.0)
    private var steps = 0.0

    static var now: Double { Date.timeIntervalSinceReferenceDate }

    func show(_ scene: WaveScene) {
        let now = Self.now
        level.move(to: scene.level, at: now)
        position.move(to: scene.position + steps, at: now)
    }

    /// A step of the selection pushes the wave along; `direction` is -1 or 1.
    func nudge(_ direction: Double) {
        let now = Self.now
        steps += direction * 0.45
        position.move(to: position.destination + direction * 0.45, at: now)
        ripple.move(to: ripple.destination + 0.7, at: now)
    }
}

/// Layers of soft colour that roll like water.
struct GradientWave: View {
    @ObservedObject private var state = WaveState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// For windows other than the launcher; nil follows the launcher.
    var animates: Bool?

    private struct Band {
        let colors: [Color]
        /// Height relative to the scene's level, and how tall the crests are.
        let lift, height: Double
        /// Waves across the window, drift speed, and how much it follows navigation.
        let frequency, speed, parallax: Double
    }

    private static let bands = [
        Band(colors: [Theme.blue, Theme.accent], lift: 0.20, height: 0.11,
             frequency: 1.1, speed: 0.23, parallax: 0.55),
        Band(colors: [Theme.accent, Theme.pink], lift: 0.05, height: 0.13,
             frequency: 1.4, speed: -0.31, parallax: 0.85),
        Band(colors: [Theme.pink, Theme.amber], lift: -0.13, height: 0.09,
             frequency: 1.9, speed: 0.42, parallax: 1.2),
        Band(colors: [Color(hex: 0x3A1470), Theme.accent], lift: -0.22, height: 0.08,
             frequency: 1.3, speed: -0.19, parallax: 1.5),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !(animates ?? state.isRunning) || reduceMotion))
        { context in
            let time = context.date.timeIntervalSinceReferenceDate

            Canvas { canvas, size in
                draw(in: &canvas, size: size, time: time)
            }
            // Soft edges; the blur would otherwise fade the window's border.
            .blur(radius: 28, opaque: true)
        }
        .background(Theme.deep)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, time: Double) {
        // With Reduce Motion the wave holds still and only changes height with the screen.
        let clock = reduceMotion ? 0 : time
        let now = reduceMotion ? .greatestFiniteMagnitude : time
        let level = state.level.value(at: now)
        let position = state.position.value(at: now)
        // The ripple is how far the glide still has to go: large after a step, then calm.
        let surge = min(1, abs(state.ripple.destination - state.ripple.value(at: now)))

        canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Theme.deep))

        for band in Self.bands {
            let base = 1 - (level + band.lift)
            let height = band.height * (1 + surge * 0.6)
            let shift = clock.truncatingRemainder(dividingBy: 10_000) * band.speed
                + position * band.parallax

            var path = Path()
            path.move(to: CGPoint(x: -40, y: size.height + 40))

            for step in 0...48 {
                let x = Double(step) / 48
                // Two sines of unrelated length, so the shape never visibly repeats.
                let y = base
                    + height * sin(x * band.frequency * 2 * .pi + shift)
                    + height * 0.45 * sin(x * band.frequency * 4.7 - shift * 1.6)
                path.addLine(
                    to: CGPoint(x: x * (size.width + 80) - 40, y: y * size.height))
            }

            path.addLine(to: CGPoint(x: size.width + 40, y: size.height + 40))
            path.closeSubpath()

            canvas.fill(
                path,
                with: .linearGradient(
                    Gradient(colors: band.colors.map { $0.opacity(0.8) }),
                    startPoint: CGPoint(x: 0, y: size.height * base),
                    endPoint: CGPoint(x: size.width, y: size.height)))
        }
    }
}
