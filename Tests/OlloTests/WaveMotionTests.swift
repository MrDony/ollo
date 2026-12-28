import Testing

@testable import Ollo

@Suite struct WaveMotionTests {
    @Test func startsWhereItIsAndSettlesOnTheTarget() {
        var glide = Glide(1)
        glide.move(to: 3, at: 10)

        #expect(abs(glide.value(at: 10) - 1) < 1e-9)
        #expect(abs(glide.value(at: 20) - 3) < 1e-6)
    }

    @Test func approachesWithoutOvershootingFromRest() {
        var glide = Glide(0)
        glide.move(to: 1, at: 0)
        var previous = 0.0

        for step in 1...300 {
            let value = glide.value(at: Double(step) / 60)
            #expect(value >= previous && value <= 1)
            previous = value
        }
    }

    @Test func redirectingMidFlightDoesNotJump() {
        var glide = Glide(0)
        glide.move(to: 1, at: 0)
        let before = glide.value(at: 0.3)
        glide.move(to: -2, at: 0.3)

        #expect(abs(glide.value(at: 0.3) - before) < 1e-9)
        // It was moving up, so it keeps doing so for an instant.
        #expect(glide.value(at: 0.31) > before)
        #expect(abs(glide.value(at: 9) + 2) < 1e-6)
    }

    @Test func everyScreenHasItsOwnPlaceOnTheWave() {
        let places = WaveScene.allCases.map(\.position)

        #expect(Set(places).count == places.count)
        #expect(WaveScene.allCases.allSatisfy { (0...0.3).contains($0.level) })
    }

    @Test func theGlowsMoveOnEveryChangeOfScreen() {
        let large = WaveScene.allCases.map { "\($0.glows.large)" }

        #expect(Set(large).count == large.count)
    }
}
