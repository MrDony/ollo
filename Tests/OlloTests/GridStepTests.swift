import Testing

@testable import Ollo

@Suite struct GridStepTests {
    private func step(_ index: Int, _ direction: GridStep.Direction, count: Int = 8) -> Int {
        GridStep.index(from: index, moving: direction, columns: 3, count: count)
    }

    @Test func movesAlongRowsAndColumns() {
        #expect(step(0, .right) == 1)
        #expect(step(3, .left) == 2)
        #expect(step(1, .down) == 4)
        #expect(step(4, .up) == 1)
    }

    @Test func stopsAtTheEdges() {
        #expect(step(0, .left) == 0)
        #expect(step(7, .right) == 7)
        #expect(step(1, .up) == 1)
        #expect(step(7, .down) == 7)
    }

    @Test func downReachesAShortLastRow() {
        #expect(step(5, .down) == 7)
        #expect(step(6, .down) == 6)
    }

    @Test func aSingleTileStaysPut() {
        for direction in [GridStep.Direction.left, .right, .up, .down] {
            #expect(step(0, direction, count: 1) == 0)
        }
    }
}
