import Foundation
import SimpleCore

public enum ShiftGenerator {
    private struct Profile {
        let columns: Int
        let rows: Int
        let colorCount: Int
        let targetBlocks: Int
        let minBlocks: Int
        let wallCount: Int
        let scrambleMoves: Int
        let maxAxisLocked: Int
        let maxCountdownLocks: Int
        let maxLockThreshold: Int
        let shapePool: [BlockShape]
    }

    public static func level(number: Int) -> ShiftLevel {
        let clamped = max(1, number)
        let seed = DailySeed.seed(for: .shift, level: clamped)
        return generate(id: "shift-level-\(clamped)", seed: seed, profile: profile(forLevel: clamped))
    }

    public static func daily(day: DayKey) -> ShiftLevel {
        let seed = DailySeed.seed(for: .shift, day: day)
        let profile = Profile(
            columns: 6,
            rows: 6,
            colorCount: 5,
            targetBlocks: 11,
            minBlocks: 9,
            wallCount: 2,
            scrambleMoves: 10,
            maxAxisLocked: 2,
            maxCountdownLocks: 2,
            maxLockThreshold: 4,
            shapePool: BlockShape.standardPool
        )
        return generate(id: "shift-daily-\(day.isoString)", seed: seed, profile: profile)
    }

    public static func freePlay(difficulty: FreePlayDifficulty, seed: UInt64) -> ShiftLevel {
        let profile: Profile
        switch difficulty {
        case .easy:
            profile = Profile(
                columns: 5, rows: 5, colorCount: 4,
                targetBlocks: 7, minBlocks: 5, wallCount: 1,
                scrambleMoves: 5, maxAxisLocked: 1, maxCountdownLocks: 0, maxLockThreshold: 0,
                shapePool: BlockShape.standardPool
            )
        case .medium:
            profile = Profile(
                columns: 6, rows: 6, colorCount: 5,
                targetBlocks: 10, minBlocks: 8, wallCount: 2,
                scrambleMoves: 10, maxAxisLocked: 2, maxCountdownLocks: 2, maxLockThreshold: 3,
                shapePool: BlockShape.standardPool
            )
        case .hard:
            profile = Profile(
                columns: 7, rows: 7, colorCount: 6,
                targetBlocks: 14, minBlocks: 11, wallCount: 3,
                scrambleMoves: 15, maxAxisLocked: 3, maxCountdownLocks: 3, maxLockThreshold: 5,
                shapePool: BlockShape.advancedPool
            )
        }
        return generate(id: "shift-free-\(difficulty.rawValue)-\(seed)", seed: seed, profile: profile)
    }

    private static func profile(forLevel level: Int) -> Profile {
        switch level {
        case 1 ... 2:
            return Profile(
                columns: 5, rows: 5, colorCount: 3,
                targetBlocks: 6, minBlocks: 5, wallCount: 1,
                scrambleMoves: 4, maxAxisLocked: 0, maxCountdownLocks: 0, maxLockThreshold: 0,
                shapePool: [.bar2H, .bar2V, .single, .l0, .l90, .square2]
            )
        case 3:
            return Profile(
                columns: 5, rows: 5, colorCount: 4,
                targetBlocks: 7, minBlocks: 6, wallCount: 1,
                scrambleMoves: 6, maxAxisLocked: 0, maxCountdownLocks: 0, maxLockThreshold: 0,
                shapePool: BlockShape.standardPool
            )
        case 4 ... 6:
            return Profile(
                columns: 6, rows: 6, colorCount: 4,
                targetBlocks: 9, minBlocks: 7, wallCount: 2,
                scrambleMoves: 8, maxAxisLocked: 2, maxCountdownLocks: 0, maxLockThreshold: 0,
                shapePool: BlockShape.standardPool
            )
        case 7 ... 10:
            return Profile(
                columns: 6, rows: 6, colorCount: 5,
                targetBlocks: 11, minBlocks: 8, wallCount: 2,
                scrambleMoves: 11, maxAxisLocked: 2, maxCountdownLocks: 2, maxLockThreshold: 3,
                shapePool: BlockShape.standardPool
            )
        case 11 ... 16:
            return Profile(
                columns: 7, rows: 7, colorCount: 5,
                targetBlocks: 13, minBlocks: 10, wallCount: 3,
                scrambleMoves: 14, maxAxisLocked: 3, maxCountdownLocks: 2, maxLockThreshold: 4,
                shapePool: BlockShape.advancedPool
            )
        default:
            return Profile(
                columns: 7, rows: 7, colorCount: 6,
                targetBlocks: 14, minBlocks: 11, wallCount: 3,
                scrambleMoves: 16, maxAxisLocked: 3, maxCountdownLocks: 3, maxLockThreshold: 6,
                shapePool: BlockShape.advancedPool
            )
        }
    }

    private static func generate(id: String, seed: UInt64, profile: Profile) -> ShiftLevel {
        var best: (level: ShiftLevel, score: Int)?

        for attempt in 0 ..< 20 {
            var rng = SeededGenerator(seed: seed &+ UInt64(attempt) &* 0x9E37_79B9_7F4A_7C15)
            guard let candidate = buildCandidate(id: id, profile: profile, rng: &rng) else {
                continue
            }
            guard verifySolvable(candidate) else { continue }
            let score = scoreCandidate(candidate)
            if best == nil || score > best!.score {
                best = (candidate, score)
            }
            if attempt >= 9, let current = best,
               current.level.initialBlocks.count >= profile.targetBlocks,
               current.score >= profile.targetBlocks * 34
            {
                break
            }
        }

        if let best {
            return best.level
        }
        return fallbackLevel(id: id)
    }

    private static func buildCandidate(
        id: String,
        profile: Profile,
        rng: inout SeededGenerator
    ) -> ShiftLevel? {
        let colors = Array(BlockColor.allCases.prefix(profile.colorCount))
        let gates = buildGates(
            columns: profile.columns,
            rows: profile.rows,
            colors: colors,
            rng: &rng
        )
        let walls = buildWalls(
            columns: profile.columns,
            rows: profile.rows,
            count: profile.wallCount,
            rng: &rng
        )

        let shellLevel = ShiftLevel(
            id: id,
            columns: profile.columns,
            rows: profile.rows,
            walls: walls,
            gates: gates,
            initialBlocks: [],
            parMoves: 1
        )

        var blocks: [Block] = []
        var reverseMoves: [ShiftMove] = []
        var nextBlockID = 1
        var axisLockedCount = 0

        var failures = 0
        while blocks.count < profile.targetBlocks && failures < 60 {
            let countsByColor = Dictionary(grouping: blocks, by: \.color).mapValues(\.count)
            let minCount = colors.map { countsByColor[$0, default: 0] }.min() ?? 0
            let preferredColors = colors.filter { countsByColor[$0, default: 0] == minCount }
            let color = preferredColors.randomElement(using: &rng) ?? colors[0]

            guard let gate = gates.first(where: { $0.color == color }) else {
                failures += 1
                continue
            }

            let fittingShapes = profile.shapePool.filter { $0.span(along: gate.edge) <= gate.length }
            guard let shape = fittingShapes.randomElement(using: &rng) else {
                failures += 1
                continue
            }

            // Decide if this block is an axis-locked rail block aligned with its gate.
            let shouldAxisLock = axisLockedCount < profile.maxAxisLocked
                && blocks.count >= 2
                && Int.random(in: 0 ..< 100, using: &rng) < 35
            let axisLock: BlockAxisLock = shouldAxisLock
                ? (gate.edge.isHorizontal ? .vertical : .horizontal)
                : .none

            let obstacles = occupiedSet(walls: walls, blocks: blocks)
            let entryOrigins = validEntryOrigins(
                shape: shape,
                color: color,
                axisLock: axisLock,
                gate: gate,
                level: shellLevel,
                obstacles: obstacles
            )
            guard let entryOrigin = entryOrigins.randomElement(using: &rng) else {
                failures += 1
                continue
            }

            let reachable = ShiftGame.reachableOrigins(
                shape: shape,
                from: entryOrigin,
                axisLock: axisLock,
                columns: profile.columns,
                rows: profile.rows,
                obstacles: obstacles
            )

            let nonExitOrigins = reachable.filter { origin in
                !canExitAnyEdge(
                    shape: shape,
                    color: color,
                    axisLock: axisLock,
                    at: origin,
                    level: shellLevel,
                    obstacles: obstacles
                )
            }
            guard !nonExitOrigins.isEmpty else {
                failures += 1
                continue
            }

            let corridorCells = exitCorridorCells(for: blocks, gates: gates, level: shellLevel)

            let ranked = nonExitOrigins.sorted { a, b in
                let scoreA = placementScore(origin: a, entry: entryOrigin, shape: shape, corridors: corridorCells)
                let scoreB = placementScore(origin: b, entry: entryOrigin, shape: shape, corridors: corridorCells)
                if scoreA != scoreB { return scoreA > scoreB }
                return a < b
            }
            let topSlice = max(1, min(3, ranked.count))
            let chosenOrigin = ranked[Int.random(in: 0 ..< topSlice, using: &rng)]

            let block = Block(
                id: nextBlockID,
                color: color,
                shape: shape,
                origin: chosenOrigin,
                axisLock: axisLock,
                lockCount: 0
            )
            nextBlockID += 1
            if axisLock != .none {
                axisLockedCount += 1
            }
            blocks.append(block)
            reverseMoves.append(
                ShiftMove(
                    blockID: block.id,
                    from: chosenOrigin,
                    to: entryOrigin,
                    exitedVia: gate.edge
                )
            )
            failures = 0
        }

        guard blocks.count >= profile.minBlocks else { return nil }

        // Reverse-scramble: move already-placed blocks into positions that block other blocks' gates.
        var lastScrambledID: Int?
        var scrambleApplied = 0
        for _ in 0 ..< (profile.scrambleMoves * 4) {
            if scrambleApplied >= profile.scrambleMoves { break }
            let candidates = blocks.filter { $0.id != lastScrambledID }
            guard let chosen = candidates.randomElement(using: &rng),
                  let idx = blocks.firstIndex(where: { $0.id == chosen.id })
            else { continue }

            let obstacles = occupiedSet(walls: walls, blocks: blocks, excludingID: chosen.id)
            let reachable = ShiftGame.reachableOrigins(
                shape: chosen.shape,
                from: chosen.origin,
                axisLock: chosen.axisLock,
                columns: profile.columns,
                rows: profile.rows,
                obstacles: obstacles
            )

            let validDestinations = reachable.filter { dest in
                dest != chosen.origin
                    && !canExitAnyEdge(
                        shape: chosen.shape,
                        color: chosen.color,
                        axisLock: chosen.axisLock,
                        at: dest,
                        level: shellLevel,
                        obstacles: obstacles
                    )
            }
            guard !validDestinations.isEmpty else { continue }

            let otherBlocks = blocks.filter { $0.id != chosen.id }
            let corridors = exitCorridorCells(for: otherBlocks, gates: gates, level: shellLevel)

            let sorted = validDestinations.sorted { a, b in
                let sa = placementScore(origin: a, entry: chosen.origin, shape: chosen.shape, corridors: corridors)
                let sb = placementScore(origin: b, entry: chosen.origin, shape: chosen.shape, corridors: corridors)
                if sa != sb { return sa > sb }
                return a < b
            }
            let pickIndex = Int.random(in: 0 ..< min(3, sorted.count), using: &rng)
            let dest = sorted[pickIndex]

            var trialBlocks = blocks
            trialBlocks[idx].origin = dest

            if anyBlockCanImmediatelyExit(blocks: trialBlocks, level: shellLevel) {
                continue
            }

            let oldOrigin = chosen.origin
            blocks = trialBlocks
            reverseMoves.append(
                ShiftMove(blockID: chosen.id, from: dest, to: oldOrigin, exitedVia: nil)
            )
            lastScrambledID = chosen.id
            scrambleApplied += 1
        }

        let solution = Array(reverseMoves.reversed())

        // Assign countdown locks to blocks that don't need to move until >= 2 other blocks exit.
        if profile.maxCountdownLocks > 0 && profile.maxLockThreshold >= 2 {
            var exitsBeforeFirstMove: [Int: Int] = [:]
            var exitsSoFar = 0
            for move in solution {
                if exitsBeforeFirstMove[move.blockID] == nil {
                    exitsBeforeFirstMove[move.blockID] = exitsSoFar
                }
                if move.exitedVia != nil {
                    exitsSoFar += 1
                }
            }

            let eligibleIndices = blocks.indices
                .filter { idx in
                    let b = blocks[idx]
                    // Keep lock visuals clean: prefer blocks without an axis lock or combine sparingly.
                    let exitsBefore = exitsBeforeFirstMove[b.id] ?? 0
                    return exitsBefore >= 2 && b.axisLock == .none
                }
                .sorted { a, b in
                    (exitsBeforeFirstMove[blocks[a].id] ?? 0) > (exitsBeforeFirstMove[blocks[b].id] ?? 0)
                }

            var locksPlaced = 0
            for idx in eligibleIndices {
                if locksPlaced >= profile.maxCountdownLocks { break }
                let maxAllowed = min(profile.maxLockThreshold, exitsBeforeFirstMove[blocks[idx].id] ?? 0)
                guard maxAllowed >= 2 else { continue }
                let chosenLock = Int.random(in: 2 ... maxAllowed, using: &rng)
                blocks[idx].lockCount = chosenLock
                locksPlaced += 1
            }
        }

        let activeColors = Set(blocks.map(\.color))
        let usedGates = gates.filter { activeColors.contains($0.color) }

        return ShiftLevel(
            id: id,
            columns: profile.columns,
            rows: profile.rows,
            walls: walls,
            gates: usedGates,
            initialBlocks: blocks,
            parMoves: solution.count,
            solutionHint: solution
        )
    }

    private static func placementScore(
        origin: GridPoint,
        entry: GridPoint,
        shape: BlockShape,
        corridors: Set<GridPoint>
    ) -> Int {
        let dist = origin.manhattanDistance(to: entry)
        var corridorHits = 0
        for offset in shape.offsets {
            let p = GridPoint(x: origin.x + offset.x, y: origin.y + offset.y)
            if corridors.contains(p) {
                corridorHits += 1
            }
        }
        return dist * 3 + corridorHits * 6
    }

    private static func exitCorridorCells(
        for blocks: [Block],
        gates: [Gate],
        level: ShiftLevel
    ) -> Set<GridPoint> {
        var cells: Set<GridPoint> = []
        for block in blocks {
            guard let gate = gates.first(where: { $0.color == block.color }) else { continue }
            for cell in block.cells {
                switch gate.edge {
                case .top:
                    if cell.y + 1 < level.rows {
                        for ny in (cell.y + 1) ..< level.rows {
                            cells.insert(GridPoint(x: cell.x, y: ny))
                        }
                    }
                case .bottom:
                    if cell.y > 0 {
                        for ny in 0 ..< cell.y {
                            cells.insert(GridPoint(x: cell.x, y: ny))
                        }
                    }
                case .right:
                    if cell.x + 1 < level.columns {
                        for nx in (cell.x + 1) ..< level.columns {
                            cells.insert(GridPoint(x: nx, y: cell.y))
                        }
                    }
                case .left:
                    if cell.x > 0 {
                        for nx in 0 ..< cell.x {
                            cells.insert(GridPoint(x: nx, y: cell.y))
                        }
                    }
                }
            }
        }
        return cells
    }

    /// Strictly ONE tight gate per color.
    private static func buildGates(
        columns: Int,
        rows: Int,
        colors: [BlockColor],
        rng: inout SeededGenerator
    ) -> [Gate] {
        var gates: [Gate] = []
        var nextID = 1
        let edges = BoardEdge.allCases.shuffled(using: &rng)
        var usedEdgeCells: [BoardEdge: Set<Int>] = [
            .top: [], .bottom: [], .left: [], .right: [],
        ]

        for (idx, color) in colors.enumerated() {
            let preferredEdge = edges[idx % edges.count]
            let span = preferredEdge.isHorizontal ? columns : rows
            let preferredLength: Int = (span >= 6 && idx == 0) ? 3 : 2

            if let gate = placeGate(
                id: nextID,
                edge: preferredEdge,
                span: span,
                preferredLength: preferredLength,
                color: color,
                used: &usedEdgeCells[preferredEdge]!,
                rng: &rng
            ) {
                gates.append(gate)
                nextID += 1
            } else {
                for altEdge in edges where altEdge != preferredEdge {
                    let altSpan = altEdge.isHorizontal ? columns : rows
                    if let gate = placeGate(
                        id: nextID,
                        edge: altEdge,
                        span: altSpan,
                        preferredLength: 2,
                        color: color,
                        used: &usedEdgeCells[altEdge]!,
                        rng: &rng
                    ) {
                        gates.append(gate)
                        nextID += 1
                        break
                    }
                }
            }
        }

        return gates
    }

    private static func placeGate(
        id: Int,
        edge: BoardEdge,
        span: Int,
        preferredLength: Int,
        color: BlockColor,
        used: inout Set<Int>,
        rng: inout SeededGenerator
    ) -> Gate? {
        for length in stride(from: min(preferredLength, span), through: 1, by: -1) {
            var paddedStarts: [Int] = []
            var exactStarts: [Int] = []
            for start in 0 ... (span - length) {
                let range = start ..< (start + length)
                let padded = max(0, start - 1) ..< min(span, start + length + 1)
                if padded.allSatisfy({ !used.contains($0) }) {
                    paddedStarts.append(start)
                } else if range.allSatisfy({ !used.contains($0) }) {
                    exactStarts.append(start)
                }
            }
            let pool = paddedStarts.isEmpty ? exactStarts : paddedStarts
            if let chosen = pool.randomElement(using: &rng) {
                for i in chosen ..< (chosen + length) {
                    used.insert(i)
                }
                return Gate(id: id, edge: edge, start: chosen, length: length, color: color)
            }
        }
        return nil
    }

    private static func buildWalls(
        columns: Int,
        rows: Int,
        count: Int,
        rng: inout SeededGenerator
    ) -> Set<GridPoint> {
        guard count > 0, columns >= 5, rows >= 5 else { return [] }
        var interior: [GridPoint] = []
        for x in 1 ..< (columns - 1) {
            for y in 1 ..< (rows - 1) {
                interior.append(GridPoint(x: x, y: y))
            }
        }
        interior.shuffle(using: &rng)
        var walls: Set<GridPoint> = []
        for p in interior {
            if walls.count >= count { break }
            let tooClose = walls.contains { abs($0.x - p.x) <= 1 && abs($0.y - p.y) <= 1 }
            if !tooClose {
                walls.insert(p)
            }
        }
        return walls
    }

    private static func validEntryOrigins(
        shape: BlockShape,
        color: BlockColor,
        axisLock: BlockAxisLock,
        gate: Gate,
        level: ShiftLevel,
        obstacles: Set<GridPoint>
    ) -> [GridPoint] {
        var origins: [GridPoint] = []
        switch gate.edge {
        case .top:
            let y = level.rows - shape.height
            let maxStart = gate.start + gate.length - shape.width
            guard maxStart >= gate.start else { return [] }
            for x in gate.start ... maxStart {
                let origin = GridPoint(x: x, y: y)
                if ShiftGame.canExit(
                    shape: shape, color: color, axisLock: axisLock, at: origin, via: .top,
                    level: level, obstacles: obstacles
                ) {
                    origins.append(origin)
                }
            }
        case .bottom:
            let y = 0
            let maxStart = gate.start + gate.length - shape.width
            guard maxStart >= gate.start else { return [] }
            for x in gate.start ... maxStart {
                let origin = GridPoint(x: x, y: y)
                if ShiftGame.canExit(
                    shape: shape, color: color, axisLock: axisLock, at: origin, via: .bottom,
                    level: level, obstacles: obstacles
                ) {
                    origins.append(origin)
                }
            }
        case .left:
            let x = 0
            let maxStart = gate.start + gate.length - shape.height
            guard maxStart >= gate.start else { return [] }
            for y in gate.start ... maxStart {
                let origin = GridPoint(x: x, y: y)
                if ShiftGame.canExit(
                    shape: shape, color: color, axisLock: axisLock, at: origin, via: .left,
                    level: level, obstacles: obstacles
                ) {
                    origins.append(origin)
                }
            }
        case .right:
            let x = level.columns - shape.width
            let maxStart = gate.start + gate.length - shape.height
            guard maxStart >= gate.start else { return [] }
            for y in gate.start ... maxStart {
                let origin = GridPoint(x: x, y: y)
                if ShiftGame.canExit(
                    shape: shape, color: color, axisLock: axisLock, at: origin, via: .right,
                    level: level, obstacles: obstacles
                ) {
                    origins.append(origin)
                }
            }
        }
        return origins
    }

    private static func occupiedSet(
        walls: Set<GridPoint>,
        blocks: [Block],
        excludingID: Int? = nil
    ) -> Set<GridPoint> {
        var result = walls
        for b in blocks where b.id != excludingID {
            for cell in b.cells {
                result.insert(cell)
            }
        }
        return result
    }

    private static func canExitAnyEdge(
        shape: BlockShape,
        color: BlockColor,
        axisLock: BlockAxisLock,
        at origin: GridPoint,
        level: ShiftLevel,
        obstacles: Set<GridPoint>
    ) -> Bool {
        for edge in BoardEdge.allCases {
            if ShiftGame.canExit(
                shape: shape,
                color: color,
                axisLock: axisLock,
                at: origin,
                via: edge,
                level: level,
                obstacles: obstacles
            ) {
                return true
            }
        }
        return false
    }

    private static func anyBlockCanImmediatelyExit(
        blocks: [Block],
        level: ShiftLevel
    ) -> Bool {
        for block in blocks {
            let obstacles = occupiedSet(walls: level.walls, blocks: blocks, excludingID: block.id)
            if canExitAnyEdge(
                shape: block.shape,
                color: block.color,
                axisLock: block.axisLock,
                at: block.origin,
                level: level,
                obstacles: obstacles
            ) {
                return true
            }
        }
        return false
    }

    private static func scoreCandidate(_ level: ShiftLevel) -> Int {
        let game = ShiftGame(level: level)
        var initiallyBlocked = 0
        var occupiedCells = level.walls.count
        var lockedComplications = 0
        for block in game.blocks {
            occupiedCells += block.shape.offsets.count
            if block.axisLock != .none { lockedComplications += 1 }
            if block.lockCount > 0 { lockedComplications += 1 }
            let reachable = game.reachableOrigins(for: block.id)
            let canReachAnyExit = reachable.contains { origin in
                game.exitEdge(for: block.id, at: origin) != nil
            }
            if !canReachAnyExit {
                initiallyBlocked += 1
            }
        }
        return level.initialBlocks.count * 12
            + initiallyBlocked * 46
            + occupiedCells * 7
            + lockedComplications * 20
            + max(0, level.parMoves - level.initialBlocks.count) * 12
    }

    private static func verifySolvable(_ level: ShiftLevel) -> Bool {
        var game = ShiftGame(level: level)
        for move in level.solutionHint {
            guard game.commitMove(blockID: move.blockID, to: move.to, exitVia: move.exitedVia) else {
                return false
            }
        }
        return game.isWon
    }

    private static func fallbackLevel(id: String) -> ShiftLevel {
        let gates = [
            Gate(id: 1, edge: .top, start: 1, length: 2, color: .blue),
            Gate(id: 2, edge: .right, start: 1, length: 2, color: .coral),
            Gate(id: 3, edge: .bottom, start: 2, length: 2, color: .mint),
        ]
        let blocks = [
            Block(id: 1, color: .blue, shape: .bar2H, origin: GridPoint(x: 1, y: 1)),
            Block(id: 2, color: .coral, shape: .bar2V, origin: GridPoint(x: 1, y: 2)),
            Block(id: 3, color: .mint, shape: .single, origin: GridPoint(x: 3, y: 2)),
        ]
        let solution = [
            ShiftMove(blockID: 3, from: GridPoint(x: 3, y: 2), to: GridPoint(x: 3, y: 0), exitedVia: .bottom),
            ShiftMove(blockID: 2, from: GridPoint(x: 1, y: 2), to: GridPoint(x: 4, y: 1), exitedVia: .right),
            ShiftMove(blockID: 1, from: GridPoint(x: 1, y: 1), to: GridPoint(x: 1, y: 4), exitedVia: .top),
        ]
        return ShiftLevel(
            id: id,
            columns: 5,
            rows: 5,
            gates: gates,
            initialBlocks: blocks,
            parMoves: solution.count,
            solutionHint: solution
        )
    }
}
