import Foundation

public struct Gate: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let edge: BoardEdge
    public let start: Int
    public let length: Int
    public let color: BlockColor

    public init(id: Int, edge: BoardEdge, start: Int, length: Int, color: BlockColor) {
        self.id = id
        self.edge = edge
        self.start = start
        self.length = max(1, length)
        self.color = color
    }

    public var indices: Range<Int> {
        start ..< (start + length)
    }

    public func contains(index: Int) -> Bool {
        indices.contains(index)
    }
}

public struct BlockShape: Codable, Equatable, Hashable, Sendable {
    public let offsets: [GridPoint]
    public let width: Int
    public let height: Int

    public init(offsets rawOffsets: [GridPoint]) {
        precondition(!rawOffsets.isEmpty, "BlockShape must have at least one cell")
        let unique = Array(Set(rawOffsets))
        let minX = unique.map(\.x).min() ?? 0
        let minY = unique.map(\.y).min() ?? 0
        let normalized = unique
            .map { GridPoint(x: $0.x - minX, y: $0.y - minY) }
            .sorted()
        self.offsets = normalized
        self.width = (normalized.map(\.x).max() ?? 0) + 1
        self.height = (normalized.map(\.y).max() ?? 0) + 1
    }

    public func span(along edge: BoardEdge) -> Int {
        edge.isHorizontal ? width : height
    }

    public static let single = BlockShape(offsets: [GridPoint(x: 0, y: 0)])
    public static let bar2H = BlockShape(offsets: [GridPoint(x: 0, y: 0), GridPoint(x: 1, y: 0)])
    public static let bar2V = BlockShape(offsets: [GridPoint(x: 0, y: 0), GridPoint(x: 0, y: 1)])
    public static let bar3H = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 1, y: 0), GridPoint(x: 2, y: 0),
    ])
    public static let bar3V = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 0, y: 1), GridPoint(x: 0, y: 2),
    ])
    public static let square2 = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 1, y: 0),
        GridPoint(x: 0, y: 1), GridPoint(x: 1, y: 1),
    ])
    public static let l0 = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 1, y: 0), GridPoint(x: 0, y: 1),
    ])
    public static let l90 = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 1, y: 0), GridPoint(x: 1, y: 1),
    ])
    public static let l180 = BlockShape(offsets: [
        GridPoint(x: 0, y: 1), GridPoint(x: 1, y: 1), GridPoint(x: 1, y: 0),
    ])
    public static let l270 = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 0, y: 1), GridPoint(x: 1, y: 1),
    ])
    public static let tUp = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 1, y: 0), GridPoint(x: 2, y: 0), GridPoint(x: 1, y: 1),
    ])
    public static let tDown = BlockShape(offsets: [
        GridPoint(x: 0, y: 1), GridPoint(x: 1, y: 1), GridPoint(x: 2, y: 1), GridPoint(x: 1, y: 0),
    ])
    public static let tLeft = BlockShape(offsets: [
        GridPoint(x: 1, y: 0), GridPoint(x: 1, y: 1), GridPoint(x: 1, y: 2), GridPoint(x: 0, y: 1),
    ])
    public static let tRight = BlockShape(offsets: [
        GridPoint(x: 0, y: 0), GridPoint(x: 0, y: 1), GridPoint(x: 0, y: 2), GridPoint(x: 1, y: 1),
    ])

    public static let basicPool: [BlockShape] = [
        .single, .bar2H, .bar2V, .square2,
    ]

    public static let standardPool: [BlockShape] = [
        .single, .bar2H, .bar2V, .bar3H, .bar3V, .square2,
        .l0, .l90, .l180, .l270,
    ]

    public static let advancedPool: [BlockShape] = [
        .single, .bar2H, .bar2V, .bar3H, .bar3V, .square2,
        .l0, .l90, .l180, .l270,
        .tUp, .tDown, .tLeft, .tRight,
    ]
}

public struct Block: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let color: BlockColor
    public let shape: BlockShape
    public var origin: GridPoint
    public var axisLock: BlockAxisLock
    /// Total cleared blocks required before this block unlocks (0 = unlocked from the start).
    public var lockCount: Int

    public init(
        id: Int,
        color: BlockColor,
        shape: BlockShape,
        origin: GridPoint,
        axisLock: BlockAxisLock = .none,
        lockCount: Int = 0
    ) {
        self.id = id
        self.color = color
        self.shape = shape
        self.origin = origin
        self.axisLock = axisLock
        self.lockCount = max(0, lockCount)
    }

    public var cells: [GridPoint] {
        cells(at: origin)
    }

    public func cells(at point: GridPoint) -> [GridPoint] {
        shape.offsets.map { GridPoint(x: point.x + $0.x, y: point.y + $0.y) }
    }
}

public struct ShiftMove: Codable, Equatable, Hashable, Sendable {
    public let blockID: Int
    public let from: GridPoint
    public let to: GridPoint
    public let exitedVia: BoardEdge?

    public init(blockID: Int, from: GridPoint, to: GridPoint, exitedVia: BoardEdge? = nil) {
        self.blockID = blockID
        self.from = from
        self.to = to
        self.exitedVia = exitedVia
    }
}

public struct ShiftLevel: Codable, Equatable, Sendable {
    public let id: String
    public let columns: Int
    public let rows: Int
    public let walls: Set<GridPoint>
    public let gates: [Gate]
    public let initialBlocks: [Block]
    public let parMoves: Int
    public let solutionHint: [ShiftMove]

    public init(
        id: String,
        columns: Int,
        rows: Int,
        walls: Set<GridPoint> = [],
        gates: [Gate],
        initialBlocks: [Block],
        parMoves: Int,
        solutionHint: [ShiftMove] = []
    ) {
        self.id = id
        self.columns = columns
        self.rows = rows
        self.walls = walls
        self.gates = gates
        self.initialBlocks = initialBlocks
        self.parMoves = max(1, parMoves)
        self.solutionHint = solutionHint
    }

    public func isInBounds(_ point: GridPoint) -> Bool {
        point.x >= 0 && point.x < columns && point.y >= 0 && point.y < rows
    }

    public func gateColor(on edge: BoardEdge, index: Int) -> BlockColor? {
        gates.first { $0.edge == edge && $0.contains(index: index) }?.color
    }
}
