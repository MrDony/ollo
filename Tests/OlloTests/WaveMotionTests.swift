import Testing

@testable import Ollo

@Suite struct WaveMotionTests {
    @Test func theGlowsStayOnTheEdgeAllTheWay() {
        for from in WaveScene.allCases {
            for to in WaveScene.allCases {
                let start = from.glows.large
                let end = WaveScene.shortestWay(from: start, to: to.glows.large)
                #expect(abs(end - start) <= 2)

                for step in 0...20 {
                    let point = WaveScene.edgePoint(start + (end - start) * Double(step) / 20)
                    let toEdge = min(abs(point.x), abs(point.x - 1), abs(point.y), abs(point.y - 1))
                    #expect(toEdge < 1e-9)
                }
            }
        }
    }

    @Test func theLoopEndsWhereItBegins() {
        #expect(WaveScene.edgePoint(4) == WaveScene.edgePoint(0))
        #expect(WaveScene.edgePoint(-1) == WaveScene.edgePoint(3))
        #expect(WaveScene.shortestWay(from: 3.9, to: 0.1) > 3.9)
    }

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
