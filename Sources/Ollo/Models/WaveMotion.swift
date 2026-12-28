import Foundation

/// A value that glides to wherever it was last sent, computed from time alone so an
/// animation can read it on any frame. Sending it somewhere new mid-flight continues
/// from where it is, with the same speed, so nothing jumps.
struct Glide {
    private var target: Double
    /// Distance and speed, relative to the target, at `start`.
    private var offset = 0.0
    private var velocity = 0.0
    private var start = 0.0
    /// Higher settles faster.
    let stiffness: Double

    init(_ value: Double, stiffness: Double = 3.2) {
        target = value
        self.stiffness = stiffness
    }

    var destination: Double { target }

    func value(at time: Double) -> Double {
        let t = max(0, time - start)
        // Critically damped: the fastest approach that does not overshoot from rest.
        return target + (offset + (velocity + stiffness * offset) * t) * exp(-stiffness * t)
    }

    private func speed(at time: Double) -> Double {
        let t = max(0, time - start)
        let b = velocity + stiffness * offset
        return (velocity - stiffness * b * t) * exp(-stiffness * t)
    }

    mutating func move(to value: Double, at time: Double) {
        // Both read the old curve, so take them before changing it.
        let (current, moving) = (self.value(at: time), speed(at: time))
        offset = current - value
        velocity = moving
        target = value
        start = time
    }
}

/// The screens of the launcher, as far as the background light is concerned.
enum WaveScene: CaseIterable {
    case home, windows, displays, library, settings, activity

    /// Where the large and the small glow rest, in window widths and heights from the
    /// top left. They sit on or just past the corners.
    var glows: (large: CGPoint, small: CGPoint) {
        switch self {
        case .home: (CGPoint(x: 0.02, y: 1.04), CGPoint(x: 1.0, y: -0.04))
        case .windows: (CGPoint(x: 0.92, y: -0.02), CGPoint(x: 0.06, y: 1.0))
        case .displays: (CGPoint(x: 0.30, y: 1.08), CGPoint(x: 0.82, y: -0.06))
        case .library: (CGPoint(x: 0.98, y: 1.04), CGPoint(x: 0.02, y: -0.04))
        case .settings: (CGPoint(x: 1.0, y: 0.08), CGPoint(x: 0.08, y: 1.0))
        case .activity: (CGPoint(x: 0.0, y: 0.16), CGPoint(x: 0.98, y: 0.96))
        }
    }

    /// How high the wave stands, as a share of the window from the bottom.
    var level: Double {
        switch self {
        case .home: 0.16
        case .windows: 0.12
        case .displays: 0.20
        case .library: 0.10
        case .settings: 0.22
        case .activity: 0.14
        }
    }

    /// How far along the wave each screen looks, so moving between screens travels.
    var position: Double {
        switch self {
        case .home: 0
        case .windows: 1.7
        case .displays: 3.1
        case .library: -2.3
        case .settings: 4.6
        case .activity: 6.0
        }
    }
}

extension WaveScene {
    /// The window each screen is shown in.
    var windowSize: CGSize {
        switch self {
        case .home: CGSize(width: 620, height: 500)
        case .windows, .library: CGSize(width: 1000, height: 640)
        case .displays: CGSize(width: 760, height: 480)
        case .settings, .activity: CGSize(width: 860, height: 560)
        }
    }
}
