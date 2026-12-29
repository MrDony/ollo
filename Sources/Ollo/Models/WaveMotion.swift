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

    /// Where the large and the small glow rest on the edge of the window, as places on
    /// its loop: 0 top left, 1 top right, 2 bottom right, 3 bottom left.
    var glows: (large: Double, small: Double) {
        switch self {
        case .home: (3, 1)
        case .windows: (1, 3)
        case .displays: (2.7, 0.82)
        case .library: (2, 0)
        case .settings: (1.1, 2.92)
        case .activity: (3.84, 1.96)
        }
    }

    /// The point at a place on the loop, in window widths and heights from the top left.
    static func edgePoint(_ place: Double) -> CGPoint {
        var t = place.truncatingRemainder(dividingBy: 4)
        if t < 0 { t += 4 }

        return switch t {
        case ..<1: CGPoint(x: t, y: 0)
        case ..<2: CGPoint(x: 1, y: t - 1)
        case ..<3: CGPoint(x: 3 - t, y: 1)
        default: CGPoint(x: 0, y: 4 - t)
        }
    }

    /// `target` renumbered so that gliding there from `current` takes the shorter way
    /// round; a tie goes clockwise, so both glows turn the same way.
    static func shortestWay(from current: Double, to target: Double) -> Double {
        var step = (target - current).remainder(dividingBy: 4)
        if step <= -2 + 1e-9 { step += 4 }
        return current + step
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
