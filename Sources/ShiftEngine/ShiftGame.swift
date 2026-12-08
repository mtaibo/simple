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

    public init(level: ShiftLevel) {
        self.level = level
        self.blocks = level.initialBlocks
        self.moves = 0
        self.clearedCount = 0
        self.history = []
    }

    public var isWon: Bool {
        blocks.isEmpty
    }

    public var canUndo: Bool {
        !history.isEmpty
    }

    public var totalBlocks: Int {
        level.initialBlocks.count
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

    public func isLocked(blockID: Int) -> Bool {
        guard let b = block(id: blockID) else { return false }
        return remainingLocks(for: b) > 0
    }

    public func obstacleCells(excludingBlockID: Int? = nil) -> Set<GridPoint> {
        var occupied = level.walls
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
            obstacles: obstacles
        )
    }

    internal static func canExit(
        shape: BlockShape,
        color: BlockColor,
        axisLock: BlockAxisLock = .none,
        at origin: GridPoint,
        via edge: BoardEdge,
        level: ShiftLevel,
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

        switch edge {
        case .top, .bottom:
            let minX = cells.map(\.x).min() ?? 0
            let maxX = cells.map(\.x).max() ?? 0
            for x in minX ... maxX {
                guard level.gateColor(on: edge, index: x) == color else { return false }
            }
        case .left, .right:
            let minY = cells.map(\.y).min() ?? 0
            let maxY = cells.map(\.y).max() ?? 0
            for y in minY ... maxY {
                guard level.gateColor(on: edge, index: y) == color else { return false }
            }
        }

        for cell in cells {
            switch edge {
            case .top:
                if cell.y + 1 < level.rows {
                    for ny in (cell.y + 1) ..< level.rows {
                        let p = GridPoint(x: cell.x, y: ny)
                        if !ownCells.contains(p) && obstacles.contains(p) { return false }
                    }
                }
            case .bottom:
                if cell.y > 0 {
                    for ny in 0 ..< cell.y {
                        let p = GridPoint(x: cell.x, y: ny)
                        if !ownCells.contains(p) && obstacles.contains(p) { return false }
                    }
                }
            case .right:
                if cell.x + 1 < level.columns {
                    for nx in (cell.x + 1) ..< level.columns {
                        let p = GridPoint(x: nx, y: cell.y)
                        if !ownCells.contains(p) && obstacles.contains(p) { return false }
                    }
                }
            case .left:
                if cell.x > 0 {
                    for nx in 0 ..< cell.x {
                        let p = GridPoint(x: nx, y: cell.y)
                        if !ownCells.contains(p) && obstacles.contains(p) { return false }
                    }
                }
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
