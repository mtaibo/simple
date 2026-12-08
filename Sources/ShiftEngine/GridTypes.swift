import Foundation

/// Integer grid coordinate with origin `(0, 0)` at the bottom-left of the board.
public struct GridPoint: Hashable, Codable, Sendable, Comparable {
    public let x: Int
    public let y: Int

    public init(x: Int, y: Int) {
        self.x = x
        self.y = y
    }

    public func stepped(_ direction: Direction, by distance: Int = 1) -> GridPoint {
        GridPoint(x: x + direction.dx * distance, y: y + direction.dy * distance)
    }

    public func manhattanDistance(to other: GridPoint) -> Int {
        abs(x - other.x) + abs(y - other.y)
    }

    public static func < (lhs: GridPoint, rhs: GridPoint) -> Bool {
        if lhs.y != rhs.y { return lhs.y < rhs.y }
        return lhs.x < rhs.x
    }
}

public enum Direction: String, CaseIterable, Codable, Sendable, Hashable {
    case up
    case down
    case left
    case right

    public var dx: Int {
        switch self {
        case .left: -1
        case .right: 1
        case .up, .down: 0
        }
    }

    public var dy: Int {
        switch self {
        case .up: 1
        case .down: -1
        case .left, .right: 0
        }
    }

    public var opposite: Direction {
        switch self {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
    }

    public var edge: BoardEdge {
        switch self {
        case .up: .top
        case .down: .bottom
        case .left: .left
        case .right: .right
        }
    }
}

public enum BoardEdge: String, CaseIterable, Codable, Sendable, Hashable {
    case top
    case bottom
    case left
    case right

    public var outwardDirection: Direction {
        switch self {
        case .top: .up
        case .bottom: .down
        case .left: .left
        case .right: .right
        }
    }

    public var inwardDirection: Direction {
        outwardDirection.opposite
    }

    public var isHorizontal: Bool {
        self == .top || self == .bottom
    }
}

public enum BlockAxisLock: String, Codable, Sendable, Hashable {
    case none
    case horizontal
    case vertical

    public func allows(_ direction: Direction) -> Bool {
        switch self {
        case .none: true
        case .horizontal: direction == .left || direction == .right
        case .vertical: direction == .up || direction == .down
        }
    }

    public var allowedDirections: [Direction] {
        switch self {
        case .none: Direction.allCases
        case .horizontal: [.left, .right]
        case .vertical: [.up, .down]
        }
    }
}

public enum BlockColor: Int, CaseIterable, Codable, Sendable, Hashable {
    case coral = 0
    case blue = 1
    case mint = 2
    case amber = 3
    case indigo = 4
    case rose = 5
}
