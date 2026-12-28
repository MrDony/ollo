import CoreGraphics
import Testing

@testable import Ollo

@Suite("DisplayGeometry")
struct DisplayGeometryTests {
    private let main = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    private let right = CGRect(x: 1710, y: 0, width: 1920, height: 1080)

    private func index(of panel: CGRect, in displays: [CGRect]) -> Int? {
        DisplayGeometry.indexOfDisplay(mostOverlapping: panel, in: displays)
    }

    @Test("Panel fully on the main display")
    func fullyOnMain() {
        let panel = CGRect(x: 475, y: 246, width: 760, height: 620)
        #expect(index(of: panel, in: [main, right]) == 0)
    }

    @Test("Panel fully on the external display")
    func fullyOnExternal() {
        let panel = CGRect(x: 2300, y: 200, width: 760, height: 620)
        #expect(index(of: panel, in: [main, right]) == 1)
    }

    @Test("Panel straddling two displays picks the one with more overlap")
    func straddling() {
        // 560pt on main, 200pt on external.
        let mostlyMain = CGRect(x: 1150, y: 200, width: 760, height: 620)
        #expect(index(of: mostlyMain, in: [main, right]) == 0)

        // 200pt on main, 560pt on external.
        let mostlyExternal = CGRect(x: 1510, y: 200, width: 760, height: 620)
        #expect(index(of: mostlyExternal, in: [main, right]) == 1)
    }

    @Test("Display with a negative origin")
    func negativeOrigin() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let panel = CGRect(x: -1300, y: 200, width: 760, height: 620)
        #expect(index(of: panel, in: [main, left]) == 1)
    }

    @Test("No overlap returns nil")
    func noOverlap() {
        let panel = CGRect(x: 9000, y: 9000, width: 760, height: 620)
        #expect(index(of: panel, in: [main, right]) == nil)
    }

    @Test("Edge-touching only is not an overlap")
    func edgeTouching() {
        let panel = CGRect(x: 1710, y: 5000, width: 100, height: 100)
        #expect(index(of: panel, in: [main]) == nil)
    }

    @Test("Equal overlap goes to the earlier display")
    func tie() {
        let panel = CGRect(x: 1330, y: 200, width: 760, height: 620)
        #expect(index(of: panel, in: [main, right]) == 0)
    }

    @Test("No displays returns nil")
    func empty() {
        #expect(index(of: main, in: []) == nil)
    }

    @Test("A window is centered exactly, also on a display left of the main one")
    func centering() {
        let size = CGSize(width: 760, height: 620)

        #expect(
            DisplayGeometry.centeredOrigin(
                for: size, in: CGRect(x: 0, y: 0, width: 1710, height: 1112))
                == CGPoint(x: 475, y: 246))
        #expect(
            DisplayGeometry.centeredOrigin(
                for: size, in: CGRect(x: -1920, y: 100, width: 1920, height: 1080))
                == CGPoint(x: -1340, y: 330))
    }

    @Test func tellsFullScreenWindowsFromSmallerOnes() {
        let displays = [CGSize(width: 1710, height: 1112), CGSize(width: 1920, height: 1080)]
        func fills(_ width: Double, _ height: Double) -> Bool {
            DisplayGeometry.fillsDisplay(CGSize(width: width, height: height), displays: displays)
        }

        #expect(fills(1710, 1112))
        #expect(fills(1710, 1073))  // below the notch
        #expect(fills(1920, 1080))
        #expect(!fills(1710, 1035))
        #expect(!fills(1291, 1112))
    }
}
