import Foundation
import SimpleCore

/// Builds Shift levels: a dense random packing on an irregular board, checked and scored by
/// `ShiftSolver`. Several candidates are generated per level and the one matching the level's
/// target difficulty is kept.
public enum ShiftGenerator {
    /// The handicaps a level can feature. Each level picks only a few and uses them fully, so it is
    /// hard because the board must be rearranged, not because every rule shows up at once.
    public enum Mechanic: CaseIterable, Sendable {
        case axisLock, countdownLock, frozenGate, colorCell, crate

        static let spaceTaking: Set<Mechanic> = [.axisLock, .colorCell, .crate]
    }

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
        /// 0 is the first campaign level, 0.7 the medium tier, 1 the hard tier.
        var intensity: Double
        /// Mechanics this level may feature, and how many of them it picks.
        var mechanicPool: [Mechanic]
        var mechanicBudget: ClosedRange<Int>
        /// Always featured (the level that introduces it).
        var forcedMechanic: Mechanic?
        /// Recently introduced mechanics, more likely to be picked.
        var recentMechanics: Set<Mechanic> = []
        var colorCellGroups = 0
        var frozenGates = 0
        var crates = 0
        var maxAxisLocked = 0
        var maxCountdownLocks = 0
        var maxLockThreshold = 0
        var gateLengths: ClosedRange<Int>
        var candidates: Int
        /// 0…1: which solvable candidate to keep, from easiest to hardest.
        var pick: Double
        /// 0…1: chance a block that could leave early is barred from that gate (see `ShiftSolver.peel`).
        var banChance: Double
        /// 0…1: chance of forcing a point where nothing can leave until the board is rearranged.
        var stuckChance: Double
        /// Most blocks that may leave in a row before the board has to be rearranged.
        var maxRun: Int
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

        static let order: [(Mechanic, Int)] = [
            (.axisLock, axisLock), (.countdownLock, countdownLock), (.frozenGate, frozenGate),
            (.colorCell, colorCell), (.crate, crate),
        ]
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
        let profile = profile(intensity: intensity(for: .medium), pool: Mechanic.allCases, spike: false)
        return generate(id: "shift-daily-\(day.isoString)", seed: seed, profile: profile)
    }

    public static func freePlay(difficulty: FreePlayDifficulty, seed: UInt64) -> ShiftLevel {
        let pool: [Mechanic] = difficulty == .easy ? [.axisLock, .countdownLock, .frozenGate, .colorCell] : Mechanic.allCases
        let profile = profile(intensity: intensity(for: difficulty), pool: pool, spike: false)
        return generate(id: "shift-free-\(difficulty.rawValue)-\(seed)", seed: seed, profile: profile)
    }

    /// Free play and daily tiers on the campaign's intensity scale.
    public static func intensity(for difficulty: FreePlayDifficulty) -> Double {
        switch difficulty {
        case .easy: 0.25
        case .medium: 0.45
        case .hard: 1.0
        }
    }

    // MARK: - Progression

    /// Levels 1–10 teach (up to the easy tier), 10–30 climb to the medium tier, 30–60 to the hard tier.
    public static func campaignIntensity(_ n: Int) -> Double {
        let n = Double(max(1, n))
        if n <= 10 { return (n - 1) / 9 * 0.25 }
        if n <= 30 { return 0.25 + (n - 10) / 20 * 0.45 }
        return min(1.0, 0.7 + (n - 30) / 30 * 0.3)
    }

    public static func profile(forLevel n: Int) -> Profile {
        let pool = Introduces.order.filter { n >= $0.1 }.map(\.0)
        var profile = profile(intensity: campaignIntensity(n), pool: pool, spike: isHardLevel(n))
        profile.forcedMechanic = Introduces.order.first { $0.1 == n }?.0
        profile.recentMechanics = Set(Introduces.order.filter { n >= $0.1 && n < $0.1 + 4 }.map(\.0))
        profile.notches = n >= Introduces.outline ? max(1, profile.notches) : 0
        return profile
    }

    static func profile(intensity base: Double, pool: [Mechanic], spike: Bool) -> Profile {
        // The spike grows with the level: small early on, where the curve is still gentle.
        let x = spike ? min(1.0, base + 0.05 + 0.07 * base) : base
        let sizeT = min(1.0, x / 0.45)

        var columns = 5 + Int((sizeT * 4).rounded())
        var rows = min(12, columns + 2 + (x >= 0.3 ? 1 : 0))
        if spike {
            rows = min(12, rows + 1)
            if x >= 0.5 { columns = min(9, columns + 1) }
        }

        let colorCount: Int = switch x {
        case ..<0.06: 3
        case ..<0.2: 4
        case ..<0.45: 5
        default: 6
        }

        // Past ~0.89 the peel has to remove blocks to stay solvable, which makes levels easier.
        var density = 0.72 + 0.17 * min(1.0, x / 0.5)
        if spike { density += 0.01 }
        density = min(0.9, density)

        var families: [(family: BlockShape.Family, weight: Int)] = [
            (.mono, x < 0.15 ? 3 : 1), (.domino, 5), (.tromino, 4), (.trominoL, 4), (.square, 4),
        ]
        if x >= 0.05 {
            families += [(.tetrominoI, 2), (.tetrominoL, 4), (.tetrominoT, 3), (.tetrominoS, 2)]
        }
        if x >= 0.15 {
            let w = min(4, 1 + Int((x - 0.15) / 0.15))
            families += [
                (.pentominoL, w), (.pentominoP, w), (.pentominoPlus, w),
                (.pentominoT, max(1, w - 1)), (.pentominoU, max(1, w - 1)), (.pentominoV, max(1, w - 1)),
            ]
        }
        if x >= 0.25 {
            families += [(.rect2x3, min(4, 1 + Int((x - 0.25) / 0.15)))]
        }

        let budget: ClosedRange<Int> = switch x {
        case ..<0.3: 1 ... 1
        case ..<0.9: 1 ... 2
        default: 2 ... 3
        }
        let spikeBudget = spike ? min(3, budget.lowerBound + 1) ... min(3, budget.upperBound + 1) : budget

        var profile = Profile(
            columns: columns,
            rows: rows,
            colorCount: colorCount,
            density: density,
            families: families,
            notches: x < 0.12 ? 0 : min(4, 1 + Int((x - 0.12) / 0.2)),
            walls: x >= 0.2 ? 1 : 0,
            intensity: x,
            mechanicPool: pool,
            mechanicBudget: spikeBudget,
            gateLengths: x < 0.15 ? 2 ... 3 : 2 ... 4,
            candidates: 6 + Int((x * 4).rounded()),
            pick: 0.45 + 0.55 * x * x,
            banChance: min(0.9, 0.35 + 0.55 * x),
            stuckChance: min(0.6, 0.1 + 0.5 * x),
            maxRun: x < 0.3 ? 4 : 3,
            isHard: spike
        )
        if spike || x >= 0.95 {
            profile.candidates += 4
            profile.pick = spike ? 1.0 : 0.9
        }
        return profile
    }

    /// Picks the featured mechanics and sets how strongly each one is used.
    static func featuring(_ profile: Profile, rng: inout SeededGenerator) -> Profile {
        var working = profile
        let pool = profile.mechanicPool
        guard !pool.isEmpty else { return working }
        let count = min(pool.count, Int.random(in: profile.mechanicBudget, using: &rng))
        var chosen: [Mechanic] = profile.forcedMechanic.map { [$0] } ?? []
        var remaining = pool.filter { !chosen.contains($0) }
        if chosen.contains(where: { Mechanic.spaceTaking.contains($0) }) {
            remaining.removeAll { Mechanic.spaceTaking.contains($0) }
        }
        while chosen.count < count, !remaining.isEmpty {
            let weights = remaining.map { profile.recentMechanics.contains($0) ? 3 : 1 }
            var roll = Int.random(in: 0 ..< weights.reduce(0, +), using: &rng)
            var index = 0
            for (i, w) in weights.enumerated() {
                roll -= w
                if roll < 0 { index = i; break }
            }
            let picked = remaining.remove(at: index)
            chosen.append(picked)
            // Rails, color cells and crates all take room on a crowded board; together they leave
            // too little to rearrange, so a level features at most one of them.
            if Mechanic.spaceTaking.contains(picked) {
                remaining.removeAll { Mechanic.spaceTaking.contains($0) }
            }
        }

        let x = profile.intensity
        for mechanic in chosen {
            switch mechanic {
            case .axisLock:
                working.maxAxisLocked = 2 + Int((3 * x).rounded())
            case .countdownLock:
                working.maxCountdownLocks = 2 + Int((2 * x).rounded())
                working.maxLockThreshold = 3 + Int((4 * x).rounded())
            case .frozenGate:
                working.frozenGates = 1 + Int((2 * x).rounded())
            case .colorCell:
                working.colorCellGroups = 1 + Int((2 * x).rounded())
            case .crate:
                working.crates = (x >= 0.85 || profile.isHard) ? 2 : 1
            }
        }
        return working
    }

    // MARK: - Generation

    private struct Candidate {
        let level: ShiftLevel
        let solve: ShiftSolveResult
        let difficulty: Double
        /// Blocks that can leave right at the start, before anything is rearranged.
        let opening: Int
    }

    /// Written from several threads, each to its own slot.
    private final class Slots: @unchecked Sendable {
        var items: [Candidate?]
        init(count: Int) { items = Array(repeating: nil, count: count) }
    }

    /// Least rearranging a level must ask for at its intensity: below it a candidate only counts if
    /// nothing better turns up.
    private static func meetsFloor(_ candidate: Candidate, profile: Profile) -> Bool {
        let x = profile.intensity
        let minShuffles = Int((2 + 12 * x).rounded())
        let minDepth = x >= 0.9 ? 4 : (x >= 0.3 ? 2 : 1)
        return candidate.solve.shuffleMoves >= minShuffles
            && candidate.solve.maxShuffleDepth >= minDepth
            && candidate.opening <= profile.maxRun
    }

    static func generate(id: String, seed: UInt64, profile: Profile) -> ShiftLevel {
        var mechanicRNG = SeededGenerator(seed: seed ^ 0xA076_1D64_78BD_642F)
        var working = featuring(profile, rng: &mechanicRNG)
        let batchSize = max(2, min(8, ProcessInfo.processInfo.activeProcessorCount))
        for relax in 0 ..< 4 {
            // Candidates are independent and seeded by their attempt number, so building them in
            // parallel batches and reading them in order keeps the level deterministic.
            var solvable: [Candidate] = []
            let attempts = working.candidates * 4
            let wanted = max(3, working.candidates / 2)
            var next = 0
            while next < attempts {
                let count = min(batchSize, attempts - next)
                let first = next
                let slots = Slots(count: count)
                let batchProfile = working
                DispatchQueue.concurrentPerform(iterations: count) { i in
                    var rng = SeededGenerator(
                        seed: seed &+ UInt64(relax &* 1_000 &+ first &+ i) &* 0x9E37_79B9_7F4A_7C15
                    )
                    slots.items[i] = buildCandidate(id: id, profile: batchProfile, rng: &rng)
                }
                solvable += slots.items.compactMap { $0 }
                next += count
                if solvable.filter({ meetsFloor($0, profile: working) }).count >= wanted { break }
            }
            if !solvable.isEmpty {
                let qualified = solvable.filter { meetsFloor($0, profile: working) }
                let calm = solvable.filter { $0.opening <= working.maxRun }
                let pool = (!qualified.isEmpty ? qualified : (!calm.isEmpty ? calm : solvable))
                    .sorted { $0.difficulty < $1.difficulty }
                let chosen = pool[Int((Double(pool.count - 1) * working.pick).rounded())]
                var rng = SeededGenerator(seed: seed ^ 0x5851_F42D_4C95_7F2D)
                return finish(chosen, profile: working, rng: &rng)
            }
            working.density -= 0.05
            working.crates = max(0, working.crates - 1)
        }
        return fallbackLevel(id: id)
    }

    /// Calms the opening, adds the countdown locks and sets the solution and target time.
    private static func finish(_ candidate: Candidate, profile: Profile, rng: inout SeededGenerator) -> ShiftLevel {
        var (level, solve) = calmOpening(candidate.level, base: candidate.solve, maxRun: profile.maxRun, rng: &rng)
        (level, solve) = assignLocks(level, base: solve, profile: profile, rng: &rng)
        if !replays(level, solve.moves) {
            level = candidate.level
            solve = candidate.solve
        }
        return rebuilt(level, blocks: level.initialBlocks, crates: level.crates, solution: solve.moves,
                       targetSeconds: targetSeconds(level, solve))
    }

    /// What a good player needs: a short look, a drag per exit, and thinking time per rearrangement.
    static func targetSeconds(_ level: ShiftLevel, _ solve: ShiftSolveResult) -> Int {
        let raw = 6 + 1.5 * Double(level.totalBlockCount) + 2.0 * Double(solve.shuffleMoves) + 3.0 * Double(solve.stuckPoints)
        return max(10, Int((raw / 5).rounded()) * 5)
    }

    /// A change after the candidate was chosen (a lock, a recolor) may not make the level easier.
    static func isEasier(_ result: ShiftSolveResult, than base: ShiftSolveResult) -> Bool {
        Double(result.shuffleMoves) < Double(base.shuffleMoves) * 0.85 || result.maxShuffleDepth < base.maxShuffleDepth - 1
    }

    static func openingRun(_ moves: [ShiftMove]) -> Int {
        moves.prefix { $0.exitedVia != nil }.count
    }

    static func longestRun(_ moves: [ShiftMove]) -> Int {
        var best = 0
        var current = 0
        for move in moves {
            current = move.exitedVia == nil ? 0 : current + 1
            best = max(best, current)
        }
        return best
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
        var finalGates = gates
        if profile.frozenGates > 0 {
            let frozenIDs = Set(gates.shuffled(using: &rng).prefix(min(profile.frozenGates, gates.count - 1)).map(\.id))
            finalGates = gates.map { gate in
                guard frozenIDs.contains(gate.id) else { return gate }
                let low = max(2, Int(Double(totalCount) * 0.15))
                let high = max(low, Int(Double(totalCount) * 0.45))
                return Gate(
                    id: gate.id, edge: gate.edge, start: gate.start, length: gate.length,
                    color: gate.color, unlockAfter: Int.random(in: low ... high, using: &rng)
                )
            }
        }

        var visibleBlocks = packed.filter { $0.zone == 0 }.map(\.block)
        if profile.maxAxisLocked > 0 {
            visibleBlocks = placingRails(visibleBlocks, gates: finalGates, count: profile.maxAxisLocked, rng: &rng)
        }
        var level = ShiftLevel(
            id: id, columns: columns, rows: rows, walls: walls, voids: voids,
            colorCells: colorCells, gates: finalGates, crates: crates,
            initialBlocks: visibleBlocks, parMoves: 1, isHard: profile.isHard
        )

        // Colors come from peeling: each block takes the color of the gate it leaves through.
        guard let peel = ShiftSolver.peel(
            level, banChance: profile.banChance, stuckChance: profile.stuckChance,
            maxRun: profile.maxRun, rng: &rng
        ) else { return nil }
        level = applying(peel.repair, to: level)
        level = recolored(level, gateOf: peel.gateOf)
        guard level.initialBlocks.count >= 4, level.gates.count >= 2, replays(level, peel.moves) else {
            return nil
        }
        guard let solve = ShiftSolver.solve(level), replays(level, solve.moves) else { return nil }
        level = rebuilt(level, blocks: level.initialBlocks, crates: level.crates, solution: solve.moves)

        // Keep the board looking full: drop candidates the repair emptied too much.
        let visibleArea = zoneOf.values.filter { $0 == 0 }.count
        let coveredCells = level.initialBlocks.reduce(0) { $0 + $1.shape.size }
        let occupancy = Double(coveredCells) / Double(max(1, visibleArea + removedCrateArea(level, crateRects)))
        guard occupancy >= profile.density - 0.12 else { return nil }

        let opening = openingRun(solve.moves)
        let longest = longestRun(solve.moves)
        let difficulty = Double(solve.shuffleMoves) * 3
            + Double(solve.maxShuffleDepth) * 14
            + Double(solve.stuckPoints) * 4
            + log2(Double(max(1, solve.expandedStates))) * 8
            + Double(level.totalBlockCount)
            + occupancy * 20
            - Double(max(0, opening - profile.maxRun)) * 12
            - Double(max(0, longest - profile.maxRun - 2)) * 5
        return Candidate(level: level, solve: solve, difficulty: difficulty, opening: opening)
    }

    /// Area of crates that were dropped (emptied by the repair): it became visible board.
    private static func removedCrateArea(_ level: ShiftLevel, _ rects: [Rect]) -> Int {
        rects.filter { rect in !level.crates.contains { $0.origin == rect.origin } }
            .reduce(0) { $0 + $1.width * $1.height }
    }

    private static func rebuilt(
        _ level: ShiftLevel, blocks: [Block], crates: [Crate], gates: [Gate]? = nil,
        solution: [ShiftMove], targetSeconds: Int = 0
    ) -> ShiftLevel {
        ShiftLevel(
            id: level.id, columns: level.columns, rows: level.rows, walls: level.walls, voids: level.voids,
            colorCells: level.colorCells, gates: gates ?? level.gates, crates: crates,
            initialBlocks: blocks, parMoves: max(1, solution.count), solutionHint: solution, isHard: level.isHard,
            targetSeconds: targetSeconds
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
            return Block(
                id: block.id, color: color, shape: block.shape, origin: block.origin,
                axisLock: block.axisLock, lockCount: block.lockCount
            )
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

    // MARK: - Locks

    /// Rails (axis locks) go on blocks lined up with a gate on that axis before the level is peeled, so
    /// the solution is built around them: they can't be pushed aside and their lane has to be cleared.
    private static func placingRails(_ blocks: [Block], gates: [Gate], count: Int, rng: inout SeededGenerator) -> [Block] {
        var result = blocks
        var candidates: [(index: Int, lock: BlockAxisLock)] = []
        for (i, block) in blocks.enumerated() {
            let cells = block.cells
            let xs = Set(cells.map(\.x))
            let ys = Set(cells.map(\.y))
            let vertical = gates.contains { $0.edge.isHorizontal && xs.allSatisfy($0.contains(index:)) }
            let horizontal = gates.contains { !$0.edge.isHorizontal && ys.allSatisfy($0.contains(index:)) }
            // Long side along the rail reads better: a 1×3 bar on a vertical rail, not across it.
            if vertical && (!horizontal || block.shape.height >= block.shape.width) {
                candidates.append((i, .vertical))
            } else if horizontal {
                candidates.append((i, .horizontal))
            }
        }
        for candidate in candidates.shuffled(using: &rng).prefix(count) {
            result[candidate.index].axisLock = candidate.lock
        }
        return result
    }

    /// Recolors blocks of the opening run (the ones that can leave right away) to another gate while
    /// the run is longer than `maxRun`, keeping only changes that leave the level solvable.
    private static func calmOpening(
        _ level: ShiftLevel, base: ShiftSolveResult, maxRun: Int, rng: inout SeededGenerator
    ) -> (ShiftLevel, ShiftSolveResult) {
        var current = level
        var solve = base
        var trials = 0
        while openingRun(solve.moves) > maxRun, trials < 20 {
            let opening = openingRun(solve.moves)
            var improved = false
            for id in solve.moves.prefix(opening).map(\.blockID).reversed() {
                guard let index = current.initialBlocks.firstIndex(where: { $0.id == id }) else { continue }
                let block = current.initialBlocks[index]
                guard block.axisLock == .none,
                      current.initialBlocks.contains(where: { $0.id != id && $0.color == block.color }) else { continue }
                let forced = Set(block.cells.compactMap { current.colorCells[$0] })
                guard forced.isEmpty else { continue }
                let alternatives = current.gates
                    .filter { $0.color != block.color && block.shape.span(along: $0.edge) <= $0.length }
                    .map(\.color)
                    .shuffled(using: &rng)
                for color in alternatives.prefix(3) {
                    trials += 1
                    var blocks = current.initialBlocks
                    blocks[index] = Block(id: block.id, color: color, shape: block.shape, origin: block.origin)
                    let trial = rebuilt(current, blocks: blocks, crates: current.crates, solution: [])
                    if let result = ShiftSolver.solve(trial, segmentBudget: 3_000, totalBudget: 25_000),
                       openingRun(result.moves) < opening, !isEasier(result, than: solve),
                       replays(trial, result.moves) {
                        current = trial
                        solve = result
                        improved = true
                        break
                    }
                }
                if improved || trials >= 20 { break }
            }
            if !improved { break }
        }
        return (current, solve)
    }

    /// Countdown locks go on blocks the solution moves early (first the ones that leave right at the
    /// start, next to their gate), so the opening has to be played differently; each one is kept only
    /// if the level stays solvable.
    private static func assignLocks(
        _ level: ShiftLevel, base: ShiftSolveResult, profile: Profile, rng: inout SeededGenerator
    ) -> (ShiftLevel, ShiftSolveResult) {
        var current = level
        var solve = base

        func trySolve(_ blocks: [Block]) -> (ShiftLevel, ShiftSolveResult)? {
            let trial = rebuilt(current, blocks: blocks, crates: current.crates, solution: [])
            guard let result = ShiftSolver.solve(trial, segmentBudget: 3_000, totalBudget: 25_000),
                  !isEasier(result, than: solve), replays(trial, result.moves) else { return nil }
            return (trial, result)
        }

        if profile.maxCountdownLocks > 0, profile.maxLockThreshold >= 2 {
            var exitsBefore: [Int: Int] = [:]
            var exits = 0
            for move in solve.moves {
                if exitsBefore[move.blockID] == nil { exitsBefore[move.blockID] = exits }
                if move.exitedVia != nil { exits += 1 }
            }
            let total = current.totalBlockCount
            let candidates = current.initialBlocks.map(\.id)
                .filter { (exitsBefore[$0] ?? .max) < profile.maxLockThreshold }
                .shuffled(using: &rng)
                .sorted { (exitsBefore[$0] ?? 0) < (exitsBefore[$1] ?? 0) }
            var placed = 0
            var tries = 0
            for id in candidates where placed < profile.maxCountdownLocks && tries < profile.maxCountdownLocks * 3 {
                guard let index = current.initialBlocks.firstIndex(where: { $0.id == id }) else { continue }
                let low = max(2, (exitsBefore[id] ?? 0) + 1)
                let high = min(profile.maxLockThreshold, total - 1)
                guard low <= high else { continue }
                tries += 1
                var blocks = current.initialBlocks
                blocks[index].lockCount = Int.random(in: low ... high, using: &rng)
                if let (trial, result) = trySolve(blocks) {
                    current = trial
                    solve = result
                    placed += 1
                }
            }
        }

        return (rebuilt(current, blocks: current.initialBlocks, crates: current.crates, solution: solve.moves), solve)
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
