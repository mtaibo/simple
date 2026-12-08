import Foundation

public struct ShiftGame: Equatable, Sendable {
    public struct Snapshot: Equatable, Sendable {
        public let blocks: [Block]
        public let moves: Int
        public let clearedCount: Int
    }

    public let level: ShiftLevel
    public private(set) var blocks: [Block]
    public private(set) var moves: Int
    public private(set) var clearedCount: Int
    private var history: [Snapshot]
    /// Cells that never change: walls and everything outside the outline.
    private let staticObstacles: Set<GridPoint>

    public init(level: ShiftLevel) {
        self.level = level
        self.blocks = level.initialBlocks
        self.moves = 0
        self.clearedCount = 0
        self.history = []
        self.staticObstacles = level.walls.union(level.voids)
    }

    public var isWon: Bool {
        blocks.isEmpty && level.crates.allSatisfy { $0.isOpen(clearedCount: clearedCount) }
    }

    public var canUndo: Bool {
        !history.isEmpty
    }

    public var totalBlocks: Int {
        level.totalBlockCount
    }

    /// Colors that still have a block somewhere, visible or hidden in a closed crate.
    public var remainingColors: Set<BlockColor> {
        var colors = Set(blocks.map(\.color))
        for crate in level.crates where !crate.isOpen(clearedCount: clearedCount) {
            for block in crate.blocks {
                colors.insert(block.color)
            }
        }
        return colors
    }

    public func block(id: Int) -> Block? {
        blocks.first { $0.id == id }
    }

    public func block(at cell: GridPoint) -> Block? {
        blocks.first { $0.cells.contains(cell) }
    }

    public func remainingLocks(for block: Block) -> Int {
        max(0, block.lockCount - clearedCount)
    }

    public func remainingLocks(for gate: Gate) -> Int {
        max(0, gate.unlockAfter - clearedCount)
    }

    public func remainingLocks(for crate: Crate) -> Int {
        max(0, crate.unlockAfter - clearedCount)
    }

    public func isLocked(blockID: Int) -> Bool {
        guard let b = block(id: blockID) else { return false }
        return remainingLocks(for: b) > 0
    }

    /// Everything a block can't enter: walls, voids, closed crates, other blocks and
    /// color cells of another color (all color cells when `color` is nil).
    public func obstacleCells(excludingBlockID: Int? = nil) -> Set<GridPoint> {
        let color = excludingBlockID.flatMap { block(id: $0)?.color }
        var occupied = staticObstacles
        for crate in level.crates where !crate.isOpen(clearedCount: clearedCount) {
            occupied.formUnion(crate.cells)
        }
        for (cell, cellColor) in level.colorCells where cellColor != color {
            occupied.insert(cell)
        }
        for b in blocks where b.id != excludingBlockID {
            for cell in b.cells {
                occupied.insert(cell)
            }
        }
        return occupied
    }

    public func canPlace(blockID: Int, at origin: GridPoint) -> Bool {
        guard let target = block(id: blockID) else { return false }
        let obstacles = obstacleCells(excludingBlockID: blockID)
        return Self.canPlace(
            shape: target.shape,
            at: origin,
            columns: level.columns,
            rows: level.rows,
            obstacles: obstacles
        )
    }

    internal static func canPlace(
        shape: BlockShape,
        at origin: GridPoint,
        columns: Int,
        rows: Int,
        obstacles: Set<GridPoint>
    ) -> Bool {
        for offset in shape.offsets {
            let cell = GridPoint(x: origin.x + offset.x, y: origin.y + offset.y)
            guard cell.x >= 0, cell.x < columns, cell.y >= 0, cell.y < rows else {
                return false
            }
            if obstacles.contains(cell) {
                return false
            }
        }
        return true
    }

    /// All grid origins reachable by sliding `blockID` orthogonally respecting `axisLock` and `lockCount`.
    public func reachableOrigins(for blockID: Int) -> Set<GridPoint> {
        guard let target = block(id: blockID) else { return [] }
        if remainingLocks(for: target) > 0 {
            return [target.origin]
        }
        let obstacles = obstacleCells(excludingBlockID: blockID)
        return Self.reachableOrigins(
            shape: target.shape,
            from: target.origin,
            axisLock: target.axisLock,
            columns: level.columns,
            rows: level.rows,
            obstacles: obstacles
        )
    }

    internal static func reachableOrigins(
        shape: BlockShape,
        from start: GridPoint,
        axisLock: BlockAxisLock = .none,
        columns: Int,
        rows: Int,
        obstacles: Set<GridPoint>
    ) -> Set<GridPoint> {
        guard canPlace(shape: shape, at: start, columns: columns, rows: rows, obstacles: obstacles) else {
            return []
        }
        var visited: Set<GridPoint> = [start]
        var queue: [GridPoint] = [start]
        var head = 0
        let directions = axisLock.allowedDirections
        while head < queue.count {
            let current = queue[head]
            head += 1
            for dir in directions {
                let next = current.stepped(dir)
                if !visited.contains(next),
                   canPlace(shape: shape, at: next, columns: columns, rows: rows, obstacles: obstacles)
                {
                    visited.insert(next)
                    queue.append(next)
                }
            }
        }
        return visited
    }

    public func shortestPath(for blockID: Int, to destination: GridPoint) -> [GridPoint]? {
        guard let target = block(id: blockID) else { return nil }
        let start = target.origin
        if start == destination { return [start] }
        guard remainingLocks(for: target) == 0 else { return nil }
        let obstacles = obstacleCells(excludingBlockID: blockID)
        guard Self.canPlace(
            shape: target.shape,
            at: destination,
            columns: level.columns,
            rows: level.rows,
            obstacles: obstacles
        ) else {
            return nil
        }

        var parent: [GridPoint: GridPoint] = [:]
        var visited: Set<GridPoint> = [start]
        var queue: [GridPoint] = [start]
        var head = 0
        let directions = target.axisLock.allowedDirections

        while head < queue.count {
            let current = queue[head]
            head += 1
            for dir in directions {
                let next = current.stepped(dir)
                if visited.contains(next) { continue }
                guard Self.canPlace(
                    shape: target.shape,
                    at: next,
                    columns: level.columns,
                    rows: level.rows,
                    obstacles: obstacles
                ) else { continue }
                visited.insert(next)
                parent[next] = current
                if next == destination {
                    var path: [GridPoint] = [destination]
                    var cursor = destination
                    while let prev = parent[cursor] {
                        path.append(prev)
                        cursor = prev
                    }
                    return path.reversed()
                }
                queue.append(next)
            }
        }
        return nil
    }

    public func canExit(blockID: Int, at origin: GridPoint? = nil, via edge: BoardEdge) -> Bool {
        guard let target = block(id: blockID) else { return false }
        guard remainingLocks(for: target) == 0 else { return false }
        guard target.axisLock.allows(edge.outwardDirection) else { return false }
        let point = origin ?? target.origin
        let obstacles = obstacleCells(excludingBlockID: blockID)
        return Self.canExit(
            shape: target.shape,
            color: target.color,
            axisLock: target.axisLock,
            at: point,
            via: edge,
            level: level,
            clearedCount: clearedCount,
            obstacles: obstacles
        )
    }

    /// A block exits when it touches `edge`, an open gate of its color covers its whole span there,
    /// and nothing stands between its cells and the edge.
    internal static func canExit(
        shape: BlockShape,
        color: BlockColor,
        axisLock: BlockAxisLock = .none,
        at origin: GridPoint,
        via edge: BoardEdge,
        level: ShiftLevel,
        clearedCount: Int,
        obstacles: Set<GridPoint>
    ) -> Bool {
        guard axisLock.allows(edge.outwardDirection) else { return false }
        guard canPlace(
            shape: shape,
            at: origin,
            columns: level.columns,
            rows: level.rows,
            obstacles: obstacles
        ) else {
            return false
        }

        let cells = shape.offsets.map { GridPoint(x: origin.x + $0.x, y: origin.y + $0.y) }
        let ownCells = Set(cells)

        let isFlush: Bool
        switch edge {
        case .top: isFlush = cells.contains { $0.y == level.rows - 1 }
        case .bottom: isFlush = cells.contains { $0.y == 0 }
        case .left: isFlush = cells.contains { $0.x == 0 }
        case .right: isFlush = cells.contains { $0.x == level.columns - 1 }
        }
        guard isFlush else { return false }

        let span: ClosedRange<Int>
        switch edge {
        case .top, .bottom:
            span = (cells.map(\.x).min() ?? 0) ... (cells.map(\.x).max() ?? 0)
        case .left, .right:
            span = (cells.map(\.y).min() ?? 0) ... (cells.map(\.y).max() ?? 0)
        }
        for index in span {
            guard let gate = level.gate(on: edge, index: index),
                  gate.color == color,
                  gate.isOpen(clearedCount: clearedCount)
            else { return false }
        }

        for cell in cells {
            var probe = cell.stepped(edge.outwardDirection)
            while level.isInBounds(probe) {
                if !ownCells.contains(probe) && obstacles.contains(probe) { return false }
                probe = probe.stepped(edge.outwardDirection)
            }
        }

        return true
    }

    public func exitEdge(
        for blockID: Int,
        at origin: GridPoint? = nil,
        preferred: BoardEdge? = nil
    ) -> BoardEdge? {
        if let preferred, canExit(blockID: blockID, at: origin, via: preferred) {
            return preferred
        }
        for edge in BoardEdge.allCases {
            if canExit(blockID: blockID, at: origin, via: edge) {
                return edge
            }
        }
        return nil
    }

    @discardableResult
    public mutating func commitMove(
        blockID: Int,
        to destination: GridPoint,
        exitVia: BoardEdge? = nil
    ) -> Bool {
        guard let idx = blocks.firstIndex(where: { $0.id == blockID }) else { return false }
        guard remainingLocks(for: blocks[idx]) == 0 else { return false }
        let currentOrigin = blocks[idx].origin

        let reachable = reachableOrigins(for: blockID)
        guard reachable.contains(destination) else { return false }

        if let edge = exitVia {
            guard canExit(blockID: blockID, at: destination, via: edge) else { return false }
            history.append(Snapshot(blocks: blocks, moves: moves, clearedCount: clearedCount))
            blocks.remove(at: idx)
            moves += 1
            clearedCount += 1
            for crate in level.crates where crate.unlockAfter == clearedCount {
                blocks.append(contentsOf: crate.blocks)
            }
            return true
        }

        guard destination != currentOrigin else { return false }
        history.append(Snapshot(blocks: blocks, moves: moves, clearedCount: clearedCount))
        blocks[idx].origin = destination
        moves += 1
        return true
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let last = history.popLast() else { return false }
        blocks = last.blocks
        moves = last.moves
        clearedCount = last.clearedCount
        return true
    }

    public mutating func reset() {
        blocks = level.initialBlocks
        moves = 0
        clearedCount = 0
        history.removeAll()
    }
}
