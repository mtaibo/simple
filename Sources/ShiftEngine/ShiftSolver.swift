import Foundation
import SimpleCore

/// How a level was solved and how hard that was.
public struct ShiftSolveResult: Sendable, Equatable {
    /// A full solution, replayable with `ShiftGame.commitMove`.
    public let moves: [ShiftMove]
    /// Non-exit moves needed in total.
    public let shuffleMoves: Int
    /// Longest run of non-exit moves before an exit became possible.
    public let maxShuffleDepth: Int
    /// States the search expanded: how much of the puzzle had to be explored.
    public let expandedStates: Int
    /// Moments when nothing could exit and the board had to be rearranged.
    public let stuckPoints: Int
}

/// What `solveRepairing` had to change to make a level solvable.
public struct ShiftRepair: Sendable, Equatable {
    public let removedBlockIDs: Set<Int>
    /// New `unlockAfter` per crate id, for crates that had to open earlier.
    public let crateUnlocks: [Int: Int]
    /// New `unlockAfter` per gate id, for gates that had to open earlier.
    public let gateUnlocks: [Int: Int]
}

/// The result of `ShiftSolver.peel`.
public struct ShiftPeel: Sendable {
    public let moves: [ShiftMove]
    /// The gate each block left through, which gives its color.
    public let gateOf: [Int: Int]
    public let repair: ShiftRepair
}

/// Solves Shift levels. Exiting is never harmful (it only frees cells and unlocks things) and every
/// slide is reversible, so the solver exits whenever it can and otherwise searches breadth-first for
/// the shortest rearrangement that lets some block exit.
public enum ShiftSolver {
    public static func solve(_ level: ShiftLevel, segmentBudget: Int = 6_000, totalBudget: Int = 60_000) -> ShiftSolveResult? {
        var model = Model(level: level)
        return model.solve(segmentBudget: segmentBudget, totalBudget: totalBudget)
    }

    /// Solves the level, and wherever it gets stuck removes the block whose absence frees an exit (or
    /// opens a frozen gate or crate earlier). Removing a block only frees cells, so every earlier move
    /// stays valid: the repaired level is solvable with the returned moves.
    public static func solveRepairing(
        _ level: ShiftLevel,
        segmentBudget: Int = 2_500,
        maxRemovedShare: Double = 0.45
    ) -> (result: ShiftSolveResult, repair: ShiftRepair)? {
        var model = Model(level: level)
        return model.solveRepairing(segmentBudget: segmentBudget, maxRemovedShare: maxRemovedShare)
    }

    /// Plays an uncolored level to the end with every gate open to every block; each block takes the
    /// color of the gate it leaves through. A block that could already reach a gate earlier is barred
    /// from that gate with probability `banChance`, so later it can only leave once the way is cleared.
    /// With probability `stuckChance` every block that could leave is barred at once, forcing a rearrangement.
    /// After `maxRun` exits in a row with no rearrangement, every block that could leave is barred too,
    /// so the player never gets a long free run (above all at the start, next to the gates).
    /// Gets unstuck like `solveRepairing`. The colored level is solvable with the returned moves.
    public static func peel(
        _ level: ShiftLevel,
        banChance: Double,
        stuckChance: Double = 0,
        maxRun: Int = .max,
        rng: inout SeededGenerator,
        segmentBudget: Int = 700,
        maxRemovedShare: Double = 0.4
    ) -> ShiftPeel? {
        var model = Model(level: level, wildcard: true)
        return model.peel(
            banChance: banChance,
            stuckChance: stuckChance,
            maxRun: maxRun,
            rng: &rng,
            segmentBudget: segmentBudget,
            maxRemoved: Int(Double(model.blocks.count) * maxRemovedShare)
        )
    }

    /// Blocks that can leave the board right away, before any other block moves.
    public static func immediatelyExitableBlocks(_ level: ShiftLevel) -> [Int] {
        let model = Model(level: level)
        let state = model.initialState
        var result: [Int] = []
        for b in model.blocks.indices where model.isMovable(b, state: state, cleared: 0) {
            if model.findExit(block: b, state: state, cleared: 0) != nil {
                result.append(model.blocks[b].id)
            }
        }
        return result
    }
}

// MARK: - Bitboard

struct Bits: Hashable {
    var a: UInt64 = 0
    var b: UInt64 = 0
    var c: UInt64 = 0

    static let capacity = 192

    mutating func insert(_ i: Int) {
        switch i >> 6 {
        case 0: a |= 1 << UInt64(i & 63)
        case 1: b |= 1 << UInt64(i & 63)
        default: c |= 1 << UInt64(i & 63)
        }
    }

    func intersects(_ o: Bits) -> Bool {
        (a & o.a) | (b & o.b) | (c & o.c) != 0
    }

    func contains(_ i: Int) -> Bool {
        switch i >> 6 {
        case 0: a & (1 << UInt64(i & 63)) != 0
        case 1: b & (1 << UInt64(i & 63)) != 0
        default: c & (1 << UInt64(i & 63)) != 0
        }
    }

    var popcount: Int {
        a.nonzeroBitCount + b.nonzeroBitCount + c.nonzeroBitCount
    }

    func union(_ o: Bits) -> Bits {
        Bits(a: a | o.a, b: b | o.b, c: c | o.c)
    }

    func subtracting(_ o: Bits) -> Bits {
        Bits(a: a & ~o.a, b: b & ~o.b, c: c & ~o.c)
    }
}

// MARK: - Model

private struct Model {
    struct ExitOption {
        let edge: BoardEdge
        let gateID: Int
        let corridor: Bits
    }

    struct SolverBlock {
        let id: Int
        let lockCount: Int
        /// Index of the crate hiding the block, or -1 when visible from the start.
        let crate: Int
        let origins: [GridPoint]
        let masks: [Bits]
        /// neighbors[originIndex * 4 + direction] = origin index, or -1.
        let neighbors: [Int16]
        let exits: [[ExitOption]]
        let start: Int16
    }

    let columns: Int
    let rows: Int
    let staticMask: Bits
    let crateMasks: [Bits]
    let crateIDs: [Int]
    var crateUnlock: [Int]
    var gateUnlock: [Int: Int]
    let blocks: [SolverBlock]
    let initialState: [Int16]

    init(level: ShiftLevel, wildcard: Bool = false) {
        columns = level.columns
        rows = level.rows
        precondition(columns * rows <= Bits.capacity, "Board too large for the solver")
        // Origins are indexed in `Bits` too while searching, so they share the same limit.

        func index(_ p: GridPoint) -> Int { p.y * level.columns + p.x }

        var stat = Bits()
        for p in level.walls.union(level.voids) where level.isInBounds(p) {
            stat.insert(index(p))
        }
        staticMask = stat

        crateMasks = level.crates.map { crate in
            var mask = Bits()
            for p in crate.cells { mask.insert(index(p)) }
            return mask
        }
        crateIDs = level.crates.map(\.id)
        crateUnlock = level.crates.map(\.unlockAfter)
        gateUnlock = Dictionary(uniqueKeysWithValues: level.gates.map { ($0.id, $0.unlockAfter) })

        var forbidden: [BlockColor: Bits] = [:]
        for color in BlockColor.allCases {
            var mask = Bits()
            for (p, c) in level.colorCells where c != color { mask.insert(index(p)) }
            forbidden[color] = mask
        }

        var all: [(Block, Int)] = level.initialBlocks.map { ($0, -1) }
        for (ci, crate) in level.crates.enumerated() {
            all.append(contentsOf: crate.blocks.map { ($0, ci) })
        }

        let directions: [Direction] = [.up, .down, .left, .right]
        var built: [SolverBlock] = []
        for (block, crateIndex) in all {
            // In wildcard mode a block's color is still open, unless it sits on a color cell.
            let forcedColor = wildcard ? block.cells.compactMap({ level.colorCells[$0] }).first : block.color
            var blocked = stat
            if let forcedColor {
                blocked = blocked.union(forbidden[forcedColor] ?? Bits())
            } else {
                for p in level.colorCells.keys { blocked.insert(index(p)) }
            }
            var origins: [GridPoint] = []
            var masks: [Bits] = []
            var lookup: [GridPoint: Int] = [:]
            for y in 0 ... max(0, level.rows - block.shape.height) {
                for x in 0 ... max(0, level.columns - block.shape.width) {
                    let origin = GridPoint(x: x, y: y)
                    var mask = Bits()
                    var valid = true
                    for o in block.shape.offsets {
                        let p = GridPoint(x: x + o.x, y: y + o.y)
                        guard level.isInBounds(p) else { valid = false; break }
                        mask.insert(index(p))
                    }
                    guard valid, !mask.intersects(blocked) || origin == block.origin else { continue }
                    lookup[origin] = origins.count
                    origins.append(origin)
                    masks.append(mask)
                }
            }

            var neighbors = [Int16](repeating: -1, count: origins.count * 4)
            for (i, origin) in origins.enumerated() {
                for (d, dir) in directions.enumerated() where block.axisLock.allows(dir) {
                    if let n = lookup[origin.stepped(dir)] {
                        neighbors[i * 4 + d] = Int16(n)
                    }
                }
            }

            var exits: [[ExitOption]] = []
            for (i, origin) in origins.enumerated() {
                var options: [ExitOption] = []
                let cells = block.cells(at: origin)
                let own = masks[i]
                for edge in BoardEdge.allCases where block.axisLock.allows(edge.outwardDirection) {
                    let flush: Bool
                    let span: ClosedRange<Int>
                    switch edge {
                    case .top:
                        flush = cells.contains { $0.y == level.rows - 1 }
                        span = (cells.map(\.x).min() ?? 0) ... (cells.map(\.x).max() ?? 0)
                    case .bottom:
                        flush = cells.contains { $0.y == 0 }
                        span = (cells.map(\.x).min() ?? 0) ... (cells.map(\.x).max() ?? 0)
                    case .left:
                        flush = cells.contains { $0.x == 0 }
                        span = (cells.map(\.y).min() ?? 0) ... (cells.map(\.y).max() ?? 0)
                    case .right:
                        flush = cells.contains { $0.x == level.columns - 1 }
                        span = (cells.map(\.y).min() ?? 0) ... (cells.map(\.y).max() ?? 0)
                    }
                    guard flush else { continue }
                    var gateID = -1
                    var covered = true
                    for idx in span {
                        guard let gate = level.gate(on: edge, index: idx),
                              forcedColor == nil || gate.color == forcedColor,
                              gateID == -1 || gateID == gate.id
                        else {
                            covered = false
                            break
                        }
                        gateID = gate.id
                    }
                    guard covered else { continue }
                    var corridor = Bits()
                    for cell in cells {
                        var probe = cell.stepped(edge.outwardDirection)
                        while level.isInBounds(probe) {
                            corridor.insert(index(probe))
                            probe = probe.stepped(edge.outwardDirection)
                        }
                    }
                    corridor = corridor.subtracting(own)
                    guard !corridor.intersects(blocked) else { continue }
                    options.append(ExitOption(edge: edge, gateID: gateID, corridor: corridor))
                }
                exits.append(options)
            }

            built.append(
                SolverBlock(
                    id: block.id,
                    lockCount: block.lockCount,
                    crate: crateIndex,
                    origins: origins,
                    masks: masks,
                    neighbors: neighbors,
                    exits: exits,
                    start: Int16(lookup[block.origin] ?? 0)
                )
            )
        }
        blocks = built
        initialState = built.map(\.start)
    }

    func isActive(_ b: Int, state: [Int16], cleared: Int) -> Bool {
        guard state[b] >= 0 else { return false }
        let crate = blocks[b].crate
        return crate < 0 || cleared >= crateUnlock[crate]
    }

    func isMovable(_ b: Int, state: [Int16], cleared: Int) -> Bool {
        isActive(b, state: state, cleared: cleared) && cleared >= blocks[b].lockCount
    }

    func occupancy(state: [Int16], cleared: Int) -> Bits {
        var occ = staticMask
        for (i, mask) in crateMasks.enumerated() where cleared < crateUnlock[i] {
            occ = occ.union(mask)
        }
        for b in blocks.indices where isActive(b, state: state, cleared: cleared) {
            occ = occ.union(blocks[b].masks[Int(state[b])])
        }
        return occ
    }

    /// Origins block `b` can slide to, starting with its current one.
    func reach(_ b: Int, state: [Int16], obstacles: Bits) -> [Int16] {
        let block = blocks[b]
        let start = state[b]
        var visited = Bits()
        visited.insert(Int(start))
        var queue: [Int16] = [start]
        queue.reserveCapacity(16)
        var head = 0
        while head < queue.count {
            let cur = Int(queue[head])
            head += 1
            for d in 0 ..< 4 {
                let n = block.neighbors[cur * 4 + d]
                if n >= 0, !visited.contains(Int(n)), !block.masks[Int(n)].intersects(obstacles) {
                    visited.insert(Int(n))
                    queue.append(n)
                }
            }
        }
        return queue
    }

    func findExit(block b: Int, state: [Int16], cleared: Int) -> (origin: Int16, edge: BoardEdge)? {
        let occ = occupancy(state: state, cleared: cleared)
        let obstacles = occ.subtracting(blocks[b].masks[Int(state[b])])
        return findExit(block: b, state: state, cleared: cleared, obstacles: obstacles, reachable: nil)
    }

    /// Every way block `b` can leave right now: (origin, exit option).
    func allExits(block b: Int, state: [Int16], cleared: Int, obstacles: Bits) -> [(origin: Int16, option: ExitOption)] {
        var result: [(Int16, ExitOption)] = []
        for o in reach(b, state: state, obstacles: obstacles) {
            for option in blocks[b].exits[Int(o)]
                where cleared >= (gateUnlock[option.gateID] ?? 0) && !option.corridor.intersects(obstacles)
            {
                result.append((o, option))
            }
        }
        return result
    }

    func findExit(
        block b: Int,
        state: [Int16],
        cleared: Int,
        obstacles: Bits,
        reachable: [Int16]?,
        banned: Set<Int>? = nil
    ) -> (origin: Int16, edge: BoardEdge)? {
        let origins = reachable ?? reach(b, state: state, obstacles: obstacles)
        for o in origins {
            for option in blocks[b].exits[Int(o)]
                where cleared >= (gateUnlock[option.gateID] ?? 0) && !option.corridor.intersects(obstacles)
                && !(banned?.contains(option.gateID) ?? false)
            {
                return (o, option.edge)
            }
        }
        return nil
    }

    mutating func solve(segmentBudget: Int, totalBudget: Int) -> ShiftSolveResult? {
        solveCore(segmentBudget: segmentBudget, totalBudget: totalBudget, repair: nil)?.result
    }

    mutating func solveRepairing(segmentBudget: Int, maxRemovedShare: Double) -> (result: ShiftSolveResult, repair: ShiftRepair)? {
        let maxRemoved = Int(Double(blocks.count) * maxRemovedShare)
        guard let out = solveCore(segmentBudget: segmentBudget, totalBudget: Int.max, repair: maxRemoved) else { return nil }
        return out
    }

    private mutating func solveCore(
        segmentBudget: Int,
        totalBudget: Int,
        repair maxRemoved: Int?
    ) -> (result: ShiftSolveResult, repair: ShiftRepair)? {
        let originalCrates = crateUnlock
        let originalGates = gateUnlock
        var removed: Set<Int> = []
        var state = initialState
        var cleared = 0
        var moves: [ShiftMove] = []
        var shuffles = 0
        var maxDepth = 0
        var expanded = 0
        var stuck = 0
        var total: Int { blocks.count - removed.count }

        while cleared < total {
            // Exit everything that can leave right now.
            var exited = true
            while exited {
                exited = false
                for b in blocks.indices where isMovable(b, state: state, cleared: cleared) {
                    if let exit = findExit(block: b, state: state, cleared: cleared) {
                        let block = blocks[b]
                        moves.append(ShiftMove(
                            blockID: block.id,
                            from: block.origins[Int(state[b])],
                            to: block.origins[Int(exit.origin)],
                            exitedVia: exit.edge
                        ))
                        state[b] = -1
                        cleared += 1
                        exited = true
                        break
                    }
                }
            }
            if cleared >= total { break }

            // Hidden blocks left but nothing visible: the next crate has to open now.
            if !blocks.indices.contains(where: { isActive($0, state: state, cleared: cleared) }) {
                guard maxRemoved != nil,
                      let next = crateUnlock.indices.filter({ crateUnlock[$0] > cleared }).min(by: { crateUnlock[$0] < crateUnlock[$1] })
                else { return nil }
                crateUnlock[next] = cleared
                continue
            }

            // Nothing can exit: find the shortest rearrangement that frees an exit.
            stuck += 1
            guard let path = searchNextExit(
                from: state,
                cleared: cleared,
                budget: min(segmentBudget, totalBudget - expanded),
                expanded: &expanded
            ) else {
                guard let maxRemoved, repairStuck(state: &state, cleared: cleared, removed: &removed, maxRemoved: maxRemoved) else {
                    return nil
                }
                stuck -= 1
                continue
            }
            for (b, to) in path {
                let block = blocks[b]
                moves.append(ShiftMove(
                    blockID: block.id,
                    from: block.origins[Int(state[b])],
                    to: block.origins[Int(to)],
                    exitedVia: nil
                ))
                state[b] = to
            }
            shuffles += path.count
            maxDepth = max(maxDepth, path.count)
        }

        // Drop the earlier moves of removed blocks.
        let removedIDs = Set(removed.map { blocks[$0].id })
        moves.removeAll { removedIDs.contains($0.blockID) }

        var crateChanges: [Int: Int] = [:]
        for i in crateUnlock.indices where crateUnlock[i] != originalCrates[i] {
            crateChanges[crateIDs[i]] = crateUnlock[i]
        }
        var gateChanges: [Int: Int] = [:]
        for (id, value) in gateUnlock where originalGates[id] != value {
            gateChanges[id] = value
        }

        let result = ShiftSolveResult(
            moves: moves,
            shuffleMoves: moves.filter { $0.exitedVia == nil }.count,
            maxShuffleDepth: maxDepth,
            expandedStates: expanded,
            stuckPoints: stuck
        )
        return (result, ShiftRepair(removedBlockIDs: removedIDs, crateUnlocks: crateChanges, gateUnlocks: gateChanges))
    }

    /// Unblocks a stuck board: removes the smallest block whose absence lets something exit soon,
    /// else opens the next frozen gate, else removes the biggest block.
    private mutating func repairStuck(state: inout [Int16], cleared: Int, removed: inout Set<Int>, maxRemoved: Int) -> Bool {
        let active = blocks.indices.filter { isActive($0, state: state, cleared: cleared) }
        if removed.count < maxRemoved {
            let bySize = active.sorted { blocks[$0].masks[0].popcount < blocks[$1].masks[0].popcount }
            for b in bySize {
                var trial = state
                trial[b] = -2
                var scratch = 0
                if canExitSoon(state: trial, cleared: cleared, budget: 150, expanded: &scratch) {
                    state = trial
                    removed.insert(b)
                    return true
                }
            }
        }
        let lockedGates = gateUnlock.filter { $0.value > cleared }.sorted { $0.value < $1.value }
        if let gate = lockedGates.first {
            gateUnlock[gate.key] = cleared
            return true
        }
        guard removed.count < maxRemoved,
              let biggest = active.max(by: { blocks[$0].masks[0].popcount < blocks[$1].masks[0].popcount })
        else { return false }
        state[biggest] = -2
        removed.insert(biggest)
        return true
    }

    private func canExitSoon(state: [Int16], cleared: Int, budget: Int, expanded: inout Int) -> Bool {
        for b in blocks.indices where isMovable(b, state: state, cleared: cleared) {
            if findExit(block: b, state: state, cleared: cleared) != nil { return true }
        }
        return searchNextExit(from: state, cleared: cleared, budget: budget, expanded: &expanded) != nil
    }

    mutating func peel(
        banChance: Double,
        stuckChance: Double,
        maxRun: Int,
        rng: inout SeededGenerator,
        segmentBudget: Int,
        maxRemoved: Int
    ) -> ShiftPeel? {
        let originalCrates = crateUnlock
        let originalGates = gateUnlock
        var state = initialState
        var cleared = 0
        var removed: Set<Int> = []
        var banned = [Set<Int>](repeating: [], count: blocks.count)
        var gateOf: [Int: Int] = [:]
        var moves: [ShiftMove] = []
        var expanded = 0
        var run = 0
        var total: Int { blocks.count - removed.count }

        func record(exit b: Int, origin: Int16, option: ExitOption) {
            run += 1
            moves.append(ShiftMove(
                blockID: blocks[b].id,
                from: blocks[b].origins[Int(state[b])],
                to: blocks[b].origins[Int(origin)],
                exitedVia: option.edge
            ))
            gateOf[blocks[b].id] = option.gateID
            state[b] = -1
            cleared += 1
        }

        func applyPath(_ path: [(block: Int, to: Int16)]) {
            if !path.isEmpty { run = 0 }
            for (b, to) in path {
                moves.append(ShiftMove(
                    blockID: blocks[b].id,
                    from: blocks[b].origins[Int(state[b])],
                    to: blocks[b].origins[Int(to)],
                    exitedVia: nil
                ))
                state[b] = to
            }
        }

        while cleared < total {
            if !blocks.indices.contains(where: { isActive($0, state: state, cleared: cleared) }) {
                guard let next = crateUnlock.indices.filter({ crateUnlock[$0] > cleared })
                    .min(by: { crateUnlock[$0] < crateUnlock[$1] })
                else { return nil }
                crateUnlock[next] = cleared
                continue
            }

            let occ = occupancy(state: state, cleared: cleared)
            var options: [(block: Int, origin: Int16, option: ExitOption)] = []
            for b in blocks.indices where isMovable(b, state: state, cleared: cleared) {
                let obstacles = occ.subtracting(blocks[b].masks[Int(state[b])])
                for exit in allExits(block: b, state: state, cleared: cleared, obstacles: obstacles) {
                    options.append((b, exit.origin, exit.option))
                }
            }

            var allowed = options.filter { !banned[$0.block].contains($0.option.gateID) }
            // Sometimes bar everything that could leave now (always after a long free run): the player
            // will have to rearrange first.
            let forceStuck = run >= maxRun || (cleared > 0 && Double.random(in: 0 ..< 1, using: &rng) < stuckChance)
            if !allowed.isEmpty, forceStuck {
                for option in options {
                    banned[option.block].insert(option.option.gateID)
                }
                allowed = []
            }
            if let pick = allowed.randomElement(using: &rng) {
                // Everyone else who could leave now is barred (by chance) from the gates they could use.
                for other in options where other.block != pick.block {
                    if Double.random(in: 0 ..< 1, using: &rng) < banChance {
                        banned[other.block].insert(other.option.gateID)
                    }
                }
                record(exit: pick.block, origin: pick.origin, option: pick.option)
                continue
            }

            if !options.isEmpty {
                // Only barred exits: rearrange until an allowed one appears, else allow a barred one.
                if let path = searchNextExit(
                    from: state, cleared: cleared, budget: segmentBudget, expanded: &expanded, banned: banned
                ), !path.isEmpty {
                    applyPath(path)
                } else {
                    let pick = options.randomElement(using: &rng)!
                    record(exit: pick.block, origin: pick.origin, option: pick.option)
                }
                continue
            }

            if let path = searchNextExit(from: state, cleared: cleared, budget: segmentBudget, expanded: &expanded) {
                applyPath(path)
                continue
            }
            guard repairStuck(state: &state, cleared: cleared, removed: &removed, maxRemoved: maxRemoved) else {
                return nil
            }
        }

        let removedIDs = Set(removed.map { blocks[$0].id })
        moves.removeAll { removedIDs.contains($0.blockID) }
        var crateChanges: [Int: Int] = [:]
        for i in crateUnlock.indices where crateUnlock[i] != originalCrates[i] {
            crateChanges[crateIDs[i]] = crateUnlock[i]
        }
        var gateChanges: [Int: Int] = [:]
        for (id, value) in gateUnlock where originalGates[id] != value {
            gateChanges[id] = value
        }
        return ShiftPeel(
            moves: moves,
            gateOf: gateOf,
            repair: ShiftRepair(removedBlockIDs: removedIDs, crateUnlocks: crateChanges, gateUnlocks: gateChanges)
        )
    }

    private func searchNextExit(
        from root: [Int16],
        cleared: Int,
        budget: Int,
        expanded: inout Int,
        banned: [Set<Int>]? = nil
    ) -> [(block: Int, to: Int16)]? {
        guard budget > 0 else { return nil }
        var states: [[Int16]] = [root]
        var parents: [Int] = [-1]
        var lastMove: [(block: Int, to: Int16)] = [(-1, -1)]
        var seen: Set<[Int16]> = [root]
        var head = 0
        var localExpanded = 0

        func path(to index: Int) -> [(block: Int, to: Int16)] {
            var result: [(block: Int, to: Int16)] = []
            var cursor = index
            while cursor > 0 {
                result.append(lastMove[cursor])
                cursor = parents[cursor]
            }
            return result.reversed()
        }

        while head < states.count {
            if localExpanded >= budget || states.count >= budget * 12 { return nil }
            let state = states[head]
            let index = head
            head += 1
            localExpanded += 1
            expanded += 1

            let occ = occupancy(state: state, cleared: cleared)
            var successors: [(Int, Int16)] = []
            for b in blocks.indices where isMovable(b, state: state, cleared: cleared) {
                let obstacles = occ.subtracting(blocks[b].masks[Int(state[b])])
                let reachable = reach(b, state: state, obstacles: obstacles)
                if index > 0, findExit(
                    block: b, state: state, cleared: cleared, obstacles: obstacles,
                    reachable: reachable, banned: banned?[b]
                ) != nil {
                    return path(to: index)
                }
                for o in reachable.dropFirst() {
                    successors.append((b, o))
                }
            }
            for (b, o) in successors {
                var next = state
                next[b] = o
                if seen.insert(next).inserted {
                    states.append(next)
                    parents.append(index)
                    lastMove.append((b, o))
                }
            }
        }
        return nil
    }
}
