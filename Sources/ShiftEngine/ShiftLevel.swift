import Foundation

public struct Gate: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let edge: BoardEdge
    public let start: Int
    public let length: Int
    public let color: BlockColor
    /// Cleared blocks required before this gate opens (0 = open from the start).
    public let unlockAfter: Int

    public init(id: Int, edge: BoardEdge, start: Int, length: Int, color: BlockColor, unlockAfter: Int = 0) {
        self.id = id
        self.edge = edge
        self.start = start
        self.length = max(1, length)
        self.color = color
        self.unlockAfter = max(0, unlockAfter)
    }

    public func isOpen(clearedCount: Int) -> Bool {
        clearedCount >= unlockAfter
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

    /// Cell count of the shape.
    public var size: Int { offsets.count }

    /// The shape turned a quarter turn counter-clockwise.
    public func rotated() -> BlockShape {
        BlockShape(offsets: offsets.map { GridPoint(x: -$0.y, y: $0.x) })
    }

    /// The shape mirrored left to right.
    public func mirrored() -> BlockShape {
        BlockShape(offsets: offsets.map { GridPoint(x: -$0.x, y: $0.y) })
    }

    /// Every distinct rotation and reflection of the shape.
    public var orientations: [BlockShape] {
        var result: [BlockShape] = []
        var current = self
        for _ in 0 ..< 4 {
            for candidate in [current, current.mirrored()] where !result.contains(candidate) {
                result.append(candidate)
            }
            current = current.rotated()
        }
        return result
    }

    private static func parse(_ rows: [String]) -> BlockShape {
        var cells: [GridPoint] = []
        for (rowIndex, row) in rows.reversed().enumerated() {
            for (x, ch) in row.enumerated() where ch == "#" {
                cells.append(GridPoint(x: x, y: rowIndex))
            }
        }
        return BlockShape(offsets: cells)
    }

    /// Shape families by size, each with all of its orientations, for the dense generator.
    public enum Family: String, CaseIterable, Sendable {
        case mono, domino, tromino, trominoL, square, tetrominoI, tetrominoL, tetrominoT, tetrominoS
        case rect2x3, pentominoL, pentominoP, pentominoT, pentominoU, pentominoPlus, pentominoV

        public var base: BlockShape {
            switch self {
            case .mono: BlockShape.parse(["#"])
            case .domino: BlockShape.parse(["##"])
            case .tromino: BlockShape.parse(["###"])
            case .trominoL: BlockShape.parse(["#.", "##"])
            case .square: BlockShape.parse(["##", "##"])
            case .tetrominoI: BlockShape.parse(["####"])
            case .tetrominoL: BlockShape.parse(["#.", "#.", "##"])
            case .tetrominoT: BlockShape.parse(["###", ".#."])
            case .tetrominoS: BlockShape.parse([".##", "##."])
            case .rect2x3: BlockShape.parse(["###", "###"])
            case .pentominoL: BlockShape.parse(["#.", "#.", "#.", "##"])
            case .pentominoP: BlockShape.parse(["##", "##", "#."])
            case .pentominoT: BlockShape.parse(["###", ".#.", ".#."])
            case .pentominoU: BlockShape.parse(["#.#", "###"])
            case .pentominoPlus: BlockShape.parse([".#.", "###", ".#."])
            case .pentominoV: BlockShape.parse(["#..", "#..", "###"])
            }
        }

        public var shapes: [BlockShape] { base.orientations }
    }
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

/// A covered area: it hides the blocks inside until enough blocks have been cleared.
public struct Crate: Codable, Equatable, Hashable, Sendable, Identifiable {
    public let id: Int
    public let origin: GridPoint
    public let width: Int
    public let height: Int
    /// Cleared blocks required before the crate opens.
    public let unlockAfter: Int
    /// Blocks revealed when the crate opens; every cell lies inside the crate.
    public let blocks: [Block]

    public init(id: Int, origin: GridPoint, width: Int, height: Int, unlockAfter: Int, blocks: [Block]) {
        self.id = id
        self.origin = origin
        self.width = width
        self.height = height
        self.unlockAfter = max(1, unlockAfter)
        self.blocks = blocks
    }

    public var cells: [GridPoint] {
        var result: [GridPoint] = []
        for y in origin.y ..< origin.y + height {
            for x in origin.x ..< origin.x + width {
                result.append(GridPoint(x: x, y: y))
            }
        }
        return result
    }

    public func contains(_ point: GridPoint) -> Bool {
        point.x >= origin.x && point.x < origin.x + width && point.y >= origin.y && point.y < origin.y + height
    }

    public func isOpen(clearedCount: Int) -> Bool {
        clearedCount >= unlockAfter
    }
}

public struct ShiftLevel: Codable, Equatable, Sendable {
    public let id: String
    public let columns: Int
    public let rows: Int
    public let walls: Set<GridPoint>
    /// Cells outside the board's irregular outline.
    public let voids: Set<GridPoint>
    /// Cells only blocks of the given color can enter.
    public let colorCells: [GridPoint: BlockColor]
    public let gates: [Gate]
    public let crates: [Crate]
    public let initialBlocks: [Block]
    public let parMoves: Int
    public let solutionHint: [ShiftMove]
    /// A difficulty spike level (every fifth campaign level).
    public let isHard: Bool
    /// Time a good player needs, estimated from the solution: the bar for three stars.
    public let targetSeconds: Int

    public init(
        id: String,
        columns: Int,
        rows: Int,
        walls: Set<GridPoint> = [],
        voids: Set<GridPoint> = [],
        colorCells: [GridPoint: BlockColor] = [:],
        gates: [Gate],
        crates: [Crate] = [],
        initialBlocks: [Block],
        parMoves: Int,
        solutionHint: [ShiftMove] = [],
        isHard: Bool = false,
        targetSeconds: Int = 0
    ) {
        self.id = id
        self.columns = columns
        self.rows = rows
        self.walls = walls
        self.voids = voids
        self.colorCells = colorCells
        self.gates = gates
        self.crates = crates
        self.initialBlocks = initialBlocks
        self.parMoves = max(1, parMoves)
        self.solutionHint = solutionHint
        self.isHard = isHard
        self.targetSeconds = targetSeconds > 0 ? targetSeconds : 5 + 3 * self.parMoves
    }

    /// Stars for finishing in `seconds`: three within the target, two within 1.6× of it, else one.
    public func stars(forSeconds seconds: Int) -> Int {
        if seconds <= targetSeconds { return 3 }
        if Double(seconds) <= Double(targetSeconds) * 1.6 { return 2 }
        return 1
    }

    /// Time (in seconds) at most for each star count, from three stars down to two.
    public var starThresholds: (three: Int, two: Int) {
        (targetSeconds, Int((Double(targetSeconds) * 1.6).rounded(.down)))
    }

    /// Every block in the level, visible or hidden in a crate.
    public var totalBlockCount: Int {
        initialBlocks.count + crates.reduce(0) { $0 + $1.blocks.count }
    }

    public func isInBounds(_ point: GridPoint) -> Bool {
        point.x >= 0 && point.x < columns && point.y >= 0 && point.y < rows
    }

    /// Inside the outline (not void).
    public func isOnBoard(_ point: GridPoint) -> Bool {
        isInBounds(point) && !voids.contains(point)
    }

    public func gateColor(on edge: BoardEdge, index: Int) -> BlockColor? {
        gates.first { $0.edge == edge && $0.contains(index: index) }?.color
    }

    public func gate(on edge: BoardEdge, index: Int) -> Gate? {
        gates.first { $0.edge == edge && $0.contains(index: index) }
    }
}
