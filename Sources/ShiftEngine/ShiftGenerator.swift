import Foundation
import SimpleCore

/// Builds Shift levels: a dense random packing on an irregular board, checked and scored by
/// `ShiftSolver`. Several candidates are generated per level and the one matching the level's
/// target difficulty is kept.
public enum ShiftGenerator {
    /// Everything that shapes a level. Campaign levels grow along a continuous curve; every fifth
    /// level is a difficulty spike.
    public struct Profile: Sendable {
        var columns: Int
        var rows: Int
        var colorCount: Int
        /// Share of the visible board (outside crates) covered by blocks.
        var density: Double
        var families: [(family: BlockShape.Family, weight: Int)]
        var notches: Int
        var walls: Int
        var colorCellGroups: Int
        var frozenGates: Int
        var crates: Int
        var maxAxisLocked: Int
        var maxCountdownLocks: Int
        var maxLockThreshold: Int
        var gateLengths: ClosedRange<Int>
        var candidates: Int
        /// 0…1: which solvable candidate to keep, from easiest to hardest.
        var pick: Double
        /// 0…1: chance a block that could leave early is barred from that gate (see `ShiftSolver.peel`).
        var banChance: Double
        /// 0…1: chance of forcing a point where nothing can leave until the board is rearranged.
        var stuckChance: Double
        var isHard: Bool
    }

    /// Campaign levels where each mechanic first appears.
    public enum Introduces {
        public static let axisLock = 4
        public static let outline = 6
        public static let countdownLock = 8
        public static let frozenGate = 11
        public static let colorCell = 16
        public static let crate = 21
    }

    public static func isHardLevel(_ number: Int) -> Bool {
        LevelPacing.isHardLevel(number)
    }

    public static func level(number: Int) -> ShiftLevel {
        let clamped = max(1, number)
        let seed = DailySeed.seed(for: .shift, level: clamped)
        return generate(id: "shift-level-\(clamped)", seed: seed, profile: profile(forLevel: clamped))
    }

    public static func daily(day: DayKey) -> ShiftLevel {
        let seed = DailySeed.seed(for: .shift, day: day)
        var profile = profile(forLevel: 24)
        profile.isHard = false
        return generate(id: "shift-daily-\(day.isoString)", seed: seed, profile: profile)
    }

    public static func freePlay(difficulty: FreePlayDifficulty, seed: UInt64) -> ShiftLevel {
        let profile: Profile
        switch difficulty {
        case .easy:
            profile = Self.profile(forLevel: 7)
        case .medium:
            profile = Self.profile(forLevel: 18)
        case .hard:
            profile = Self.profile(forLevel: 35)
        }
        var adjusted = profile
        adjusted.isHard = false
        return generate(id: "shift-free-\(difficulty.rawValue)-\(seed)", seed: seed, profile: adjusted)
    }

    // MARK: - Progression

    public static func profile(forLevel n: Int) -> Profile {
        let hard = isHardLevel(n)
        let t = min(1.0, Double(n - 1) / 40.0)

        var columns = 5 + Int((t * 4).rounded())
        var rows = min(12, columns + 2 + (n >= 15 ? 1 : 0))
        if hard {
            rows = min(12, rows + 1)
            if n >= 25 { columns = min(9, columns + 1) }
        }

        let colorCount: Int = switch n {
        case ..<4: 3
        case ..<10: 4
        case ..<20: 5
        default: 6
        }

        var density = 0.72 + 0.17 * min(1.0, Double(n - 1) / 24.0)
        if hard { density += 0.04 }
        density = min(0.94, density)

        var families: [(family: BlockShape.Family, weight: Int)] = [
            (.mono, n < 8 ? 3 : 1), (.domino, 5), (.tromino, 4), (.trominoL, 4), (.square, 4),
        ]
        if n >= 3 {
            families += [(.tetrominoI, 2), (.tetrominoL, 4), (.tetrominoT, 3), (.tetrominoS, 2)]
        }
        if n >= 8 {
            let w = min(4, 1 + (n - 8) / 6)
            families += [
                (.pentominoL, w), (.pentominoP, w), (.pentominoPlus, w),
                (.pentominoT, max(1, w - 1)), (.pentominoU, max(1, w - 1)), (.pentominoV, max(1, w - 1)),
            ]
        }
        if n >= 12 {
            families += [(.rect2x3, min(4, 1 + (n - 12) / 6))]
        }

        func ramp(from start: Int, step: Int, max cap: Int) -> Int {
            guard n >= start else { return 0 }
            return min(cap, 1 + (n - start) / step)
        }

        var profile = Profile(
            columns: columns,
            rows: rows,
            colorCount: colorCount,
            density: density,
            families: families,
            notches: ramp(from: Introduces.outline, step: 6, max: 4),
            walls: n >= 10 ? 1 : 0,
            colorCellGroups: ramp(from: Introduces.colorCell, step: 12, max: 2),
            frozenGates: ramp(from: Introduces.frozenGate, step: 8, max: 3),
            crates: ramp(from: Introduces.crate, step: 12, max: 2),
            maxAxisLocked: ramp(from: Introduces.axisLock, step: 10, max: 3),
            maxCountdownLocks: ramp(from: Introduces.countdownLock, step: 10, max: 3),
            maxLockThreshold: n >= Introduces.countdownLock ? min(8, 3 + (n - Introduces.countdownLock) / 6) : 0,
            gateLengths: n < 8 ? 2 ... 3 : 2 ... 4,
            candidates: 6,
            pick: 0.75,
            banChance: 0.35 + 0.5 * min(1.0, Double(n - 1) / 30.0),
            stuckChance: 0.1 + 0.45 * min(1.0, Double(n - 1) / 30.0),
            isHard: hard
        )
        if hard {
            profile.candidates = 9
            profile.pick = 1.0
            profile.banChance = min(0.95, profile.banChance + 0.15)
            profile.stuckChance = min(0.8, profile.stuckChance + 0.2)
            if n >= Introduces.frozenGate { profile.frozenGates = min(4, profile.frozenGates + 1) }
            if n >= Introduces.crate { profile.crates = min(3, profile.crates + 1) }
        }
        return profile
    }

    // MARK: - Generation

    private struct Candidate {
        let level: ShiftLevel
        let difficulty: Double
    }

    private static func generate(id: String, seed: UInt64, profile: Profile) -> ShiftLevel {
        var working = profile
        for relax in 0 ..< 4 {
            var solvable: [Candidate] = []
            let attempts = working.candidates * 3
            for attempt in 0 ..< attempts {
                var rng = SeededGenerator(
                    seed: seed &+ UInt64(relax &* 1_000 &+ attempt) &* 0x9E37_79B9_7F4A_7C15
                )
                if let candidate = buildCandidate(id: id, profile: working, rng: &rng) {
                    solvable.append(candidate)
                    if solvable.count >= working.candidates { break }
                }
            }
            if !solvable.isEmpty {
                let sorted = solvable.sorted { $0.difficulty < $1.difficulty }
                let index = Int((Double(sorted.count - 1) * working.pick).rounded())
                return sorted[index].level
            }
            working.density -= 0.05
            working.crates = max(0, working.crates - 1)
        }
        return fallbackLevel(id: id)
    }

    private static func buildCandidate(id: String, profile: Profile, rng: inout SeededGenerator) -> Candidate? {
        let columns = profile.columns
        let rows = profile.rows

        let voids = buildOutline(columns: columns, rows: rows, notches: profile.notches, rng: &rng)
        let walls = buildWalls(columns: columns, rows: rows, count: profile.walls, voids: voids, rng: &rng)
        var blocked = voids.union(walls)

        let colors = Array(BlockColor.allCases.prefix(profile.colorCount)).shuffled(using: &rng)
        guard let gates = buildGates(
            columns: columns, rows: rows, colors: colors, blocked: blocked,
            lengths: profile.gateLengths, rng: &rng
        ) else { return nil }

        let crateRects = buildCrates(
            columns: columns, rows: rows, count: profile.crates, blocked: blocked, gates: gates, rng: &rng
        )
        let colorCells = buildColorCells(
            columns: columns, rows: rows, groups: profile.colorCellGroups, colors: colors,
            blocked: blocked, crates: crateRects, rng: &rng
        )
        blocked.formUnion(walls)

        // Zone 0 is the visible board, zone i the inside of crate i.
        var zoneOf: [GridPoint: Int] = [:]
        for y in 0 ..< rows {
            for x in 0 ..< columns {
                let p = GridPoint(x: x, y: y)
                guard !blocked.contains(p) else { continue }
                let crateIndex = crateRects.firstIndex { $0.contains(p) }
                zoneOf[p] = crateIndex.map { $0 + 1 } ?? 0
            }
        }

        let colorWeights = Dictionary(uniqueKeysWithValues: colors.map { ($0, Int.random(in: 1 ... 5, using: &rng)) })
        var packed = pack(
            zoneOf: zoneOf, zoneDensity: { $0 == 0 ? profile.density : 0.97 },
            families: profile.families, gates: gates, colorCells: colorCells,
            colorWeights: colorWeights, rng: &rng
        )
        guard !packed.isEmpty else { return nil }

        let usedGates = gates

        let visibleCount = packed.filter { $0.zone == 0 }.count
        let totalCount = packed.count
        guard visibleCount >= 4 else { return nil }

        // Crate thresholds: open in sequence as the visible board empties.
        var crates: [Crate] = []
        var threshold = 0
        for (i, rect) in crateRects.enumerated() {
            let inside = packed.filter { $0.zone == i + 1 }.map(\.block)
            guard !inside.isEmpty else { continue }
            let low = max(threshold + 1, Int(Double(visibleCount) * 0.35))
            let high = max(low, Int(Double(visibleCount) * 0.75))
            threshold = Int.random(in: low ... high, using: &rng)
            crates.append(Crate(
                id: i + 1, origin: rect.origin, width: rect.width, height: rect.height,
                unlockAfter: threshold, blocks: inside
            ))
        }
        let crateZoneIDs = Set(crates.map(\.id))
        packed.removeAll { $0.zone != 0 && !crateZoneIDs.contains($0.zone) }

        // Frozen gates: a few gates open only after some blocks have left.
        var finalGates = usedGates
        if profile.frozenGates > 0 {
            let frozenIDs = Set(usedGates.shuffled(using: &rng).prefix(min(profile.frozenGates, usedGates.count - 1)).map(\.id))
            finalGates = usedGates.map { gate in
                guard frozenIDs.contains(gate.id) else { return gate }
                let low = max(1, Int(Double(totalCount) * 0.12))
                let high = max(low, Int(Double(totalCount) * 0.4))
                return Gate(
                    id: gate.id, edge: gate.edge, start: gate.start, length: gate.length,
                    color: gate.color, unlockAfter: Int.random(in: low ... high, using: &rng)
                )
            }
        }

        let visibleBlocks = packed.filter { $0.zone == 0 }.map(\.block)
        var level = ShiftLevel(
            id: id, columns: columns, rows: rows, walls: walls, voids: voids,
            colorCells: colorCells, gates: finalGates, crates: crates,
            initialBlocks: visibleBlocks, parMoves: 1, isHard: profile.isHard
        )

        // Colors come from peeling: each block takes the color of the gate it leaves through.
        guard let peel = ShiftSolver.peel(level, banChance: profile.banChance, stuckChance: profile.stuckChance, rng: &rng) else { return nil }
        level = applying(peel.repair, to: level)
        level = recolored(level, gateOf: peel.gateOf)
        guard level.initialBlocks.count >= 4, level.gates.count >= 2, replays(level, peel.moves) else {
            return nil
        }
        let solved = (moves: peel.moves, ())
        level = rebuilt(level, blocks: level.initialBlocks, crates: level.crates, solution: solved.moves)
        level = assignLocks(level, profile: profile, rng: &rng)
        guard let final = ShiftSolver.solve(level), replays(level, final.moves) else { return nil }
        level = rebuilt(level, blocks: level.initialBlocks, crates: level.crates, solution: final.moves)

        // Keep the board looking full: drop candidates the repair emptied too much.
        let visibleArea = zoneOf.values.filter { $0 == 0 }.count
        let coveredCells = level.initialBlocks.reduce(0) { $0 + $1.shape.size }
        let occupancy = Double(coveredCells) / Double(max(1, visibleArea + removedCrateArea(level, crateRects)))
        guard occupancy >= profile.density - 0.12 else { return nil }

        let difficulty = Double(final.shuffleMoves) * 3
            + Double(final.maxShuffleDepth) * 8
            + Double(final.stuckPoints) * 5
            + log2(Double(max(1, final.expandedStates))) * 4
            + Double(level.totalBlockCount)
            + occupancy * 20
        return Candidate(level: level, difficulty: difficulty)
    }

    /// Area of crates that were dropped (emptied by the repair): it became visible board.
    private static func removedCrateArea(_ level: ShiftLevel, _ rects: [Rect]) -> Int {
        rects.filter { rect in !level.crates.contains { $0.origin == rect.origin } }
            .reduce(0) { $0 + $1.width * $1.height }
    }

    private static func rebuilt(_ level: ShiftLevel, blocks: [Block], crates: [Crate], gates: [Gate]? = nil, solution: [ShiftMove]) -> ShiftLevel {
        ShiftLevel(
            id: level.id, columns: level.columns, rows: level.rows, walls: level.walls, voids: level.voids,
            colorCells: level.colorCells, gates: gates ?? level.gates, crates: crates,
            initialBlocks: blocks, parMoves: max(1, solution.count), solutionHint: solution, isHard: level.isHard
        )
    }

    private static func applying(_ repair: ShiftRepair, to level: ShiftLevel) -> ShiftLevel {
        let blocks = level.initialBlocks.filter { !repair.removedBlockIDs.contains($0.id) }
        let crates: [Crate] = level.crates.compactMap { crate in
            let inside = crate.blocks.filter { !repair.removedBlockIDs.contains($0.id) }
            guard !inside.isEmpty else { return nil }
            return Crate(
                id: crate.id, origin: crate.origin, width: crate.width, height: crate.height,
                unlockAfter: repair.crateUnlocks[crate.id] ?? crate.unlockAfter, blocks: inside
            )
        }
        let gates: [Gate] = level.gates.map { gate in
            Gate(
                id: gate.id, edge: gate.edge, start: gate.start, length: gate.length, color: gate.color,
                unlockAfter: repair.gateUnlocks[gate.id] ?? gate.unlockAfter
            )
        }
        return rebuilt(level, blocks: blocks, crates: crates, gates: gates, solution: [])
    }

    private static func recolored(_ level: ShiftLevel, gateOf: [Int: Int]) -> ShiftLevel {
        let colorOfGate = Dictionary(uniqueKeysWithValues: level.gates.map { ($0.id, $0.color) })
        func paint(_ block: Block) -> Block {
            let color = gateOf[block.id].flatMap { colorOfGate[$0] } ?? block.color
            return Block(id: block.id, color: color, shape: block.shape, origin: block.origin)
        }
        let blocks = level.initialBlocks.map(paint)
        let crates = level.crates.map { crate in
            Crate(
                id: crate.id, origin: crate.origin, width: crate.width, height: crate.height,
                unlockAfter: crate.unlockAfter, blocks: crate.blocks.map(paint)
            )
        }
        let used = Set(gateOf.values)
        return rebuilt(level, blocks: blocks, crates: crates, gates: level.gates.filter { used.contains($0.id) }, solution: [])
    }

    private static func replays(_ level: ShiftLevel, _ moves: [ShiftMove]) -> Bool {
        var game = ShiftGame(level: level)
        for move in moves {
            guard game.commitMove(blockID: move.blockID, to: move.to, exitVia: move.exitedVia) else { return false }
        }
        return game.isWon
    }

    // MARK: - Board

    /// Notches carved into the border: cells outside the board's outline.
    private static func buildOutline(columns: Int, rows: Int, notches: Int, rng: inout SeededGenerator) -> Set<GridPoint> {
        guard notches > 0 else { return [] }
        var voids: Set<GridPoint> = []
        var placed = 0
        var tries = 0
        while placed < notches && tries < 40 {
            tries += 1
            let edge = BoardEdge.allCases.randomElement(using: &rng)!
            let span = edge.isHorizontal ? columns : rows
            let length = Int.random(in: 1 ... min(3, span / 3), using: &rng)
            let depth = Int.random(in: 1 ... 2, using: &rng)
            let start = Int.random(in: 0 ... (span - length), using: &rng)
            var cells: [GridPoint] = []
            for a in start ..< start + length {
                for d in 0 ..< depth {
                    switch edge {
                    case .top: cells.append(GridPoint(x: a, y: rows - 1 - d))
                    case .bottom: cells.append(GridPoint(x: a, y: d))
                    case .left: cells.append(GridPoint(x: d, y: a))
                    case .right: cells.append(GridPoint(x: columns - 1 - d, y: a))
                    }
                }
            }
            let trial = voids.union(cells)
            guard trial.count <= columns * rows / 6, isConnected(columns: columns, rows: rows, blocked: trial) else { continue }
            voids = trial
            placed += 1
        }
        return voids
    }

    private static func buildWalls(
        columns: Int, rows: Int, count: Int, voids: Set<GridPoint>, rng: inout SeededGenerator
    ) -> Set<GridPoint> {
        guard count > 0 else { return [] }
        var interior: [GridPoint] = []
        for x in 1 ..< (columns - 1) {
            for y in 1 ..< (rows - 1) {
                let p = GridPoint(x: x, y: y)
                let nearVoid = voids.contains { abs($0.x - x) <= 1 && abs($0.y - y) <= 1 }
                if !nearVoid { interior.append(p) }
            }
        }
        interior.shuffle(using: &rng)
        return Set(interior.prefix(count))
    }

    private static func isConnected(columns: Int, rows: Int, blocked: Set<GridPoint>) -> Bool {
        var open: [GridPoint] = []
        for y in 0 ..< rows {
            for x in 0 ..< columns where !blocked.contains(GridPoint(x: x, y: y)) {
                open.append(GridPoint(x: x, y: y))
            }
        }
        guard let first = open.first else { return false }
        var seen: Set<GridPoint> = [first]
        var queue = [first]
        while let p = queue.popLast() {
            for d in Direction.allCases {
                let n = p.stepped(d)
                guard n.x >= 0, n.x < columns, n.y >= 0, n.y < rows, !blocked.contains(n), !seen.contains(n) else { continue }
                seen.insert(n)
                queue.append(n)
            }
        }
        return seen.count == open.count
    }

    /// One gate per color, spread over the four edges, only where the board reaches the edge.
    private static func buildGates(
        columns: Int, rows: Int, colors: [BlockColor], blocked: Set<GridPoint>,
        lengths: ClosedRange<Int>, rng: inout SeededGenerator
    ) -> [Gate]? {
        var used: [BoardEdge: Set<Int>] = [.top: [], .bottom: [], .left: [], .right: []]
        var gates: [Gate] = []
        var edges = BoardEdge.allCases.shuffled(using: &rng)
        while edges.count < colors.count {
            edges += BoardEdge.allCases.shuffled(using: &rng)
        }

        func boundaryCell(_ edge: BoardEdge, _ i: Int) -> GridPoint {
            switch edge {
            case .top: GridPoint(x: i, y: rows - 1)
            case .bottom: GridPoint(x: i, y: 0)
            case .left: GridPoint(x: 0, y: i)
            case .right: GridPoint(x: columns - 1, y: i)
            }
        }

        for (idx, color) in colors.enumerated() {
            var placed = false
            for edge in [edges[idx]] + BoardEdge.allCases.shuffled(using: &rng) {
                let span = edge.isHorizontal ? columns : rows
                let wanted = Int.random(in: lengths, using: &rng)
                for length in stride(from: min(wanted, span - 1), through: 2, by: -1) {
                    var padded: [Int] = []
                    var exact: [Int] = []
                    for start in 0 ... (span - length) {
                        let range = start ..< start + length
                        guard range.allSatisfy({ !blocked.contains(boundaryCell(edge, $0)) }) else { continue }
                        let pad = max(0, start - 1) ..< min(span, start + length + 1)
                        if pad.allSatisfy({ !used[edge]!.contains($0) }) {
                            padded.append(start)
                        } else if range.allSatisfy({ !used[edge]!.contains($0) }) {
                            exact.append(start)
                        }
                    }
                    let pool = padded.isEmpty ? exact : padded
                    if let start = pool.randomElement(using: &rng) {
                        for i in start ..< start + length { used[edge]!.insert(i) }
                        gates.append(Gate(id: gates.count + 1, edge: edge, start: start, length: length, color: color))
                        placed = true
                        break
                    }
                }
                if placed { break }
            }
            if !placed { return nil }
        }
        return gates
    }

    private struct Rect {
        let origin: GridPoint
        let width: Int
        let height: Int
        func contains(_ p: GridPoint) -> Bool {
            p.x >= origin.x && p.x < origin.x + width && p.y >= origin.y && p.y < origin.y + height
        }
        func intersects(_ o: Rect, margin: Int) -> Bool {
            origin.x - margin < o.origin.x + o.width && o.origin.x - margin < origin.x + width
                && origin.y - margin < o.origin.y + o.height && o.origin.y - margin < origin.y + height
        }
    }

    /// Crates sit away from the gates' edges so the board around them stays playable.
    private static func buildCrates(
        columns: Int, rows: Int, count: Int, blocked: Set<GridPoint>, gates: [Gate], rng: inout SeededGenerator
    ) -> [Rect] {
        guard count > 0 else { return [] }
        var rects: [Rect] = []
        var tries = 0
        while rects.count < count && tries < 60 {
            tries += 1
            let w = Int.random(in: 3 ... min(5, columns - 2), using: &rng)
            let h = Int.random(in: 2 ... min(4, rows / 3), using: &rng)
            let x = Int.random(in: 0 ... (columns - w), using: &rng)
            let y = Int.random(in: 0 ... (rows - h), using: &rng)
            let rect = Rect(origin: GridPoint(x: x, y: y), width: w, height: h)
            var ok = true
            for cy in y ..< y + h {
                for cx in x ..< x + w where blocked.contains(GridPoint(x: cx, y: cy)) {
                    ok = false
                }
            }
            guard ok, !rects.contains(where: { $0.intersects(rect, margin: 0) }) else { continue }
            // Keep the visible area big enough to play the first part of the level.
            let covered = rects.reduce(w * h) { $0 + $1.width * $1.height }
            guard covered <= (columns * rows) * 45 / 100 else { continue }
            rects.append(rect)
        }
        return rects
    }

    private static func buildColorCells(
        columns: Int, rows: Int, groups: Int, colors: [BlockColor], blocked: Set<GridPoint>,
        crates: [Rect], rng: inout SeededGenerator
    ) -> [GridPoint: BlockColor] {
        guard groups > 0 else { return [:] }
        var cells: [GridPoint: BlockColor] = [:]
        var tries = 0
        var placed = 0
        while placed < groups && tries < 40 {
            tries += 1
            let horizontal = Bool.random(using: &rng)
            let x = Int.random(in: 1 ... (columns - (horizontal ? 3 : 2)), using: &rng)
            let y = Int.random(in: 1 ... (rows - (horizontal ? 2 : 3)), using: &rng)
            let pair = [GridPoint(x: x, y: y), horizontal ? GridPoint(x: x + 1, y: y) : GridPoint(x: x, y: y + 1)]
            guard pair.allSatisfy({ p in
                !blocked.contains(p) && cells[p] == nil && !crates.contains(where: { $0.contains(p) })
            }) else { continue }
            let color = colors.randomElement(using: &rng)!
            for p in pair { cells[p] = color }
            placed += 1
        }
        return cells
    }

    // MARK: - Packing

    private struct Packed {
        let block: Block
        let zone: Int
    }

    /// Fills each zone densely: a few cells are reserved as holes, then the most constrained empty
    /// cell is covered first with a random fitting shape of a color whose gate can take it.
    private static func pack(
        zoneOf: [GridPoint: Int],
        zoneDensity: (Int) -> Double,
        families: [(family: BlockShape.Family, weight: Int)],
        gates: [Gate],
        colorCells: [GridPoint: BlockColor],
        colorWeights: [BlockColor: Int],
        rng: inout SeededGenerator
    ) -> [Packed] {
        var empty = Set(zoneOf.keys)
        let byZone = Dictionary(grouping: zoneOf.keys, by: { zoneOf[$0]! })
        for zone in byZone.keys.sorted() {
            let cells = byZone[zone]!.sorted().shuffled(using: &rng)
            let holes = Int((Double(cells.count) * (1 - zoneDensity(zone))).rounded())
            for p in cells.prefix(holes) { empty.remove(p) }
        }
        var free = empty

        let gateByColor = Dictionary(uniqueKeysWithValues: gates.map { ($0.color, $0) })
        let shapeChoices: [(shape: BlockShape, weight: Int)] = families.flatMap { entry in
            entry.family.shapes.map { ($0, entry.weight) }
        }

        func fits(_ shape: BlockShape, _ gate: Gate) -> Bool {
            shape.span(along: gate.edge) <= gate.length
        }

        var result: [Packed] = []
        var nextID = 1
        var skipped: Set<GridPoint> = []

        while true {
            let candidates = free.subtracting(skipped)
            guard !candidates.isEmpty else { break }
            // Most constrained cell first.
            var best: [GridPoint] = []
            var bestScore = Int.max
            for p in candidates {
                let score = Direction.allCases.filter { free.contains(p.stepped($0)) }.count
                if score < bestScore {
                    bestScore = score
                    best = [p]
                } else if score == bestScore {
                    best.append(p)
                }
            }
            let cell = best.sorted().randomElement(using: &rng)!
            let zone = zoneOf[cell]!

            var placements: [(origin: GridPoint, shape: BlockShape, colors: [BlockColor], weight: Int)] = []
            for (shape, weight) in shapeChoices {
                for anchor in shape.offsets {
                    let origin = GridPoint(x: cell.x - anchor.x, y: cell.y - anchor.y)
                    let cells = shape.offsets.map { GridPoint(x: origin.x + $0.x, y: origin.y + $0.y) }
                    guard cells.allSatisfy({ free.contains($0) && zoneOf[$0] == zone }) else { continue }
                    let forced = Set(cells.compactMap { colorCells[$0] })
                    guard forced.count <= 1 else { continue }
                    let colors = gateByColor.keys.filter { color in
                        fits(shape, gateByColor[color]!) && (forced.isEmpty || forced.contains(color))
                    }
                    guard !colors.isEmpty else { continue }
                    placements.append((origin, shape, colors.sorted { $0.rawValue < $1.rawValue }, weight * shape.size))
                }
            }

            guard !placements.isEmpty else {
                skipped.insert(cell)
                continue
            }

            let totalWeight = placements.reduce(0) { $0 + $1.weight }
            var roll = Int.random(in: 0 ..< totalWeight, using: &rng)
            var chosen = placements[0]
            for placement in placements {
                roll -= placement.weight
                if roll < 0 {
                    chosen = placement
                    break
                }
            }

            let colorTotal = chosen.colors.reduce(0) { $0 + (colorWeights[$1] ?? 1) }
            var colorRoll = Int.random(in: 0 ..< colorTotal, using: &rng)
            var color = chosen.colors[0]
            for c in chosen.colors {
                colorRoll -= colorWeights[c] ?? 1
                if colorRoll < 0 {
                    color = c
                    break
                }
            }

            let block = Block(id: nextID, color: color, shape: chosen.shape, origin: chosen.origin)
            nextID += 1
            for p in block.cells { free.remove(p) }
            result.append(Packed(block: block, zone: zone))
        }
        return result
    }

    /// Recolors (or removes) visible blocks that could leave before anything else moves.
    private static func removeImmediateExits(_ level: ShiftLevel, rng: inout SeededGenerator) -> ShiftLevel {
        var current = level
        for _ in 0 ..< 12 {
            let exitable = ShiftSolver.immediatelyExitableBlocks(current)
            guard let target = exitable.first,
                  let index = current.initialBlocks.firstIndex(where: { $0.id == target })
            else { return current }
            var blocks = current.initialBlocks
            let block = blocks[index]
            let forced = Set(block.cells.compactMap { current.colorCells[$0] })
            let alternatives = current.gates
                .filter { $0.color != block.color && block.shape.span(along: $0.edge) <= $0.length }
                .map(\.color)
                .filter { forced.isEmpty || forced.contains($0) }
                .shuffled(using: &rng)
            var fixed = false
            for color in alternatives {
                blocks[index] = Block(id: block.id, color: color, shape: block.shape, origin: block.origin)
                let trial = rebuilt(current, blocks: blocks, crates: current.crates, solution: [])
                if !ShiftSolver.immediatelyExitableBlocks(trial).contains(block.id) {
                    current = trial
                    fixed = true
                    break
                }
            }
            if !fixed {
                blocks.remove(at: index)
                current = rebuilt(current, blocks: blocks, crates: current.crates, solution: [])
            }
        }
        return current
    }

    // MARK: - Locks from the solution

    /// Axis locks go to blocks whose whole solution runs along one axis; countdown locks to
    /// blocks that don't need to move until several others have left.
    private static func assignLocks(_ level: ShiftLevel, profile: Profile, rng: inout SeededGenerator) -> ShiftLevel {
        var blocks = level.initialBlocks
        let solution = level.solutionHint

        if profile.maxAxisLocked > 0 {
            var candidates: [(index: Int, lock: BlockAxisLock, moves: Int)] = []
            for (i, block) in blocks.enumerated() {
                let moves = solution.filter { $0.blockID == block.id }
                guard let exit = moves.last?.exitedVia else { continue }
                let horizontal = moves.allSatisfy { $0.from.y == $0.to.y }
                let vertical = moves.allSatisfy { $0.from.x == $0.to.x }
                if horizontal && !exit.isHorizontal {
                    candidates.append((i, .horizontal, moves.count))
                } else if vertical && exit.isHorizontal {
                    candidates.append((i, .vertical, moves.count))
                }
            }
            candidates.sort { $0.moves > $1.moves }
            var placed = 0
            for candidate in candidates where placed < profile.maxAxisLocked {
                var trial = blocks
                trial[candidate.index].axisLock = candidate.lock
                let trialLevel = rebuilt(level, blocks: trial, crates: level.crates, solution: solution)
                if replays(trialLevel, solution) {
                    blocks = trial
                    placed += 1
                }
            }
        }

        if profile.maxCountdownLocks > 0 && profile.maxLockThreshold >= 2 {
            var exitsBeforeFirstMove: [Int: Int] = [:]
            var exits = 0
            for move in solution {
                if exitsBeforeFirstMove[move.blockID] == nil {
                    exitsBeforeFirstMove[move.blockID] = exits
                }
                if move.exitedVia != nil { exits += 1 }
            }
            let eligible = blocks.indices
                .filter { (exitsBeforeFirstMove[blocks[$0].id] ?? 0) >= 2 && blocks[$0].axisLock == .none }
                .sorted { (exitsBeforeFirstMove[blocks[$0].id] ?? 0) > (exitsBeforeFirstMove[blocks[$1].id] ?? 0) }
            var placed = 0
            for index in eligible where placed < profile.maxCountdownLocks {
                let maxAllowed = min(profile.maxLockThreshold, exitsBeforeFirstMove[blocks[index].id] ?? 0)
                guard maxAllowed >= 2 else { continue }
                blocks[index].lockCount = Int.random(in: 2 ... maxAllowed, using: &rng)
                placed += 1
            }
        }

        return rebuilt(level, blocks: blocks, crates: level.crates, solution: solution)
    }

    // MARK: - Fallback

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
