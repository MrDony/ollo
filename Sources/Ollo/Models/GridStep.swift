/// Arrow keys in a grid of tiles filled row by row.
enum GridStep {
    /// The tile reached from `index`; the edges stop the movement.
    static func index(
        from index: Int, moving direction: Direction, columns: Int, count: Int
    ) -> Int {
        let target =
            switch direction {
            case .left: index - 1
            case .right: index + 1
            case .up: index - columns
            case .down: index + columns
            }

        if target >= 0 && target < count { return target }

        // Down from above a short last row lands on its last tile.
        if direction == .down && index / columns < (count - 1) / columns { return count - 1 }

        return index
    }

    enum Direction {
        case left, right, up, down
    }
}

extension GridStep.Direction {
    /// From the names the key monitor posts.
    init?(named name: String, controls: Controls) {
        switch name {
        case controls.directionLeft: self = .left
        case controls.directionRight: self = .right
        case controls.directionUp: self = .up
        case controls.directionDown: self = .down
        default: return nil
        }
    }
}
