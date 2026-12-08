import Testing
import SimpleCore
@testable import ShiftEngine

@Suite("ShiftEngine")
struct ShiftEngineTests {
    @Test("Axis-locked rail blocks only move along their permitted axis")
    func axisLockedRailBlock() {
        let level = ShiftLevel(
            id: "rail-test",
            columns: 5,
            rows: 5,
            gates: [Gate(id: 1, edge: .right, start: 2, length: 1, color: .blue)],
            initialBlocks: [
                Block(
                    id: 1,
                    color: .blue,
                    shape: .single,
                    origin: GridPoint(x: 1, y: 2),
                    axisLock: .horizontal
                ),
            ],
            parMoves: 1
        )
        var game = ShiftGame(level: level)
        let reachable = game.reachableOrigins(for: 1)
        #expect(reachable.allSatisfy { $0.y == 2 })
        #expect(reachable.count == 5)

        let badMove = game.commitMove(blockID: 1, to: GridPoint(x: 1, y: 3))
        #expect(!badMove)

        let exitMove = game.commitMove(blockID: 1, to: GridPoint(x: 4, y: 2), exitVia: .right)
        #expect(exitMove)
        #expect(game.isWon)
    }

    @Test("Countdown locked block stays frozen until required clears are reached")
    func countdownLockUnlocks() {
        let level = ShiftLevel(
            id: "lock-test",
            columns: 4,
            rows: 4,
            gates: [
                Gate(id: 1, edge: .top, start: 0, length: 1, color: .coral),
                Gate(id: 2, edge: .right, start: 1, length: 1, color: .mint),
            ],
            initialBlocks: [
                Block(id: 1, color: .coral, shape: .single, origin: GridPoint(x: 0, y: 1)),
                Block(id: 2, color: .mint, shape: .single, origin: GridPoint(x: 2, y: 1), lockCount: 1),
            ],
            parMoves: 2
        )
        var game = ShiftGame(level: level)
        #expect(game.isLocked(blockID: 2))
        let blockedMove = game.commitMove(blockID: 2, to: GridPoint(x: 3, y: 1), exitVia: .right)
        #expect(!blockedMove)

        let firstExit = game.commitMove(blockID: 1, to: GridPoint(x: 0, y: 3), exitVia: .top)
        #expect(firstExit)
        #expect(!game.isLocked(blockID: 2))

        let secondExit = game.commitMove(blockID: 2, to: GridPoint(x: 3, y: 1), exitVia: .right)
        #expect(secondExit)
        #expect(game.isWon)
    }

    @Test("A frozen gate only lets blocks out once enough blocks have left")
    func frozenGateOpensAfterClears() {
        let level = ShiftLevel(
            id: "frozen-gate",
            columns: 4,
            rows: 3,
            gates: [
                Gate(id: 1, edge: .left, start: 1, length: 1, color: .coral),
                Gate(id: 2, edge: .right, start: 1, length: 1, color: .mint, unlockAfter: 1),
            ],
            initialBlocks: [
                Block(id: 1, color: .mint, shape: .single, origin: GridPoint(x: 3, y: 1)),
                Block(id: 2, color: .coral, shape: .single, origin: GridPoint(x: 0, y: 1)),
            ],
            parMoves: 2
        )
        var game = ShiftGame(level: level)
        let step1 = game.commitMove(blockID: 1, to: GridPoint(x: 3, y: 1), exitVia: .right)
        #expect(!step1)
        let step2 = game.commitMove(blockID: 2, to: GridPoint(x: 0, y: 1), exitVia: .left)
        #expect(step2)
        let step3 = game.commitMove(blockID: 1, to: GridPoint(x: 3, y: 1), exitVia: .right)
        #expect(step3)
        #expect(game.isWon)
    }

    @Test("A crate blocks its cells and reveals its blocks when its count is reached")
    func crateRevealsBlocks() {
        let hidden = Block(id: 2, color: .blue, shape: .single, origin: GridPoint(x: 2, y: 1))
        let level = ShiftLevel(
            id: "crate",
            columns: 4,
            rows: 3,
            gates: [
                Gate(id: 1, edge: .left, start: 0, length: 3, color: .coral),
                Gate(id: 2, edge: .right, start: 0, length: 3, color: .blue),
            ],
            crates: [Crate(id: 1, origin: GridPoint(x: 2, y: 0), width: 2, height: 3, unlockAfter: 1, blocks: [hidden])],
            initialBlocks: [Block(id: 1, color: .coral, shape: .single, origin: GridPoint(x: 1, y: 1))],
            parMoves: 2
        )
        var game = ShiftGame(level: level)
        #expect(game.totalBlocks == 2)
        #expect(!game.reachableOrigins(for: 1).contains(GridPoint(x: 2, y: 1)))
        let step4 = game.commitMove(blockID: 1, to: GridPoint(x: 0, y: 1), exitVia: .left)
        #expect(step4)
        #expect(!game.isWon)
        #expect(game.block(id: 2) != nil)
        let step5 = game.commitMove(blockID: 2, to: GridPoint(x: 3, y: 1), exitVia: .right)
        #expect(step5)
        #expect(game.isWon)
        let step6 = game.undo()
        #expect(step6)
        #expect(game.block(id: 2) != nil)
        let step7 = game.undo()
        #expect(step7)
        #expect(game.block(id: 2) == nil)
    }

    @Test("Color cells only let blocks of their color through, and voids are never enterable")
    func colorCellsAndVoids() {
        let level = ShiftLevel(
            id: "cells",
            columns: 4,
            rows: 2,
            voids: [GridPoint(x: 0, y: 1)],
            colorCells: [GridPoint(x: 2, y: 0): .blue],
            gates: [
                Gate(id: 1, edge: .right, start: 0, length: 2, color: .blue),
                Gate(id: 2, edge: .left, start: 0, length: 1, color: .coral),
            ],
            initialBlocks: [
                Block(id: 1, color: .blue, shape: .single, origin: GridPoint(x: 1, y: 0)),
                Block(id: 2, color: .coral, shape: .single, origin: GridPoint(x: 3, y: 0)),
            ],
            parMoves: 2
        )
        let game = ShiftGame(level: level)
        #expect(game.reachableOrigins(for: 1).contains(GridPoint(x: 2, y: 0)))
        #expect(!game.reachableOrigins(for: 2).contains(GridPoint(x: 2, y: 0)))
        #expect(!game.reachableOrigins(for: 2).contains(GridPoint(x: 0, y: 1)))
    }

    @Test("Shapes list every distinct orientation")
    func shapeOrientations() {
        #expect(BlockShape.Family.pentominoPlus.shapes.count == 1)
        #expect(BlockShape.Family.square.shapes.count == 1)
        #expect(BlockShape.Family.tetrominoL.shapes.count == 8)
        #expect(BlockShape.Family.rect2x3.shapes.count == 2)
    }

    @Test("Campaign levels are valid, dense, solvable, and bring in each mechanic on time")
    func progressiveLevelsSolvable() {
        let numbers = [1, 2, 3, 4, 5, 6, 8, 10, 11, 14, 16, 20, 21, 25]
        var levels: [Int: ShiftLevel] = [:]
        for n in numbers {
            let level = ShiftGenerator.level(number: n)
            levels[n] = level
            assertValidAndSolvable(level)
            #expect(level.isHard == ShiftGenerator.isHardLevel(n))
        }
        let first = levels[1]!, l4 = levels[4]!, l6 = levels[6]!, l10 = levels[10]!
        let l11 = levels[11]!, l16 = levels[16]!, l21 = levels[21]!, l25 = levels[25]!
        let hasAxisLock = l4.initialBlocks.contains { $0.axisLock != .none }
        let hasCountdown = l10.initialBlocks.contains { $0.lockCount > 0 }
        let hasFrozenGate = l11.gates.contains { $0.unlockAfter > 0 }
        let hasPentomino = l25.initialBlocks.contains { $0.shape.size >= 5 }
        #expect(first.columns * first.rows < l25.columns * l25.rows)
        #expect(hasAxisLock)
        #expect(!l6.voids.isEmpty)
        #expect(hasCountdown)
        #expect(hasFrozenGate)
        #expect(!l16.colorCells.isEmpty)
        #expect(!l21.crates.isEmpty)
        #expect(hasPentomino)
    }

    @Test("Daily and Free Play levels across all difficulties are deterministic and solvable")
    func dailyAndFreePlaySolvable() {
        for day in 1 ... 3 {
            let key = DayKey(year: 2026, month: 12, day: day)
            let a = ShiftGenerator.daily(day: key)
            let b = ShiftGenerator.daily(day: key)
            #expect(a == b)
            assertValidAndSolvable(a)
        }

        for diff in FreePlayDifficulty.allCases {
            for s in UInt64(1) ... 2 {
                let level = ShiftGenerator.freePlay(difficulty: diff, seed: s * 7919)
                assertValidAndSolvable(level)
            }
        }
    }

    private func assertValidAndSolvable(_ level: ShiftLevel) {
        #expect(level.initialBlocks.count >= 4, "Level \(level.id) has too few blocks")
        #expect(level.gates.count >= 2, "Level \(level.id) has too few gates")
        #expect(
            level.gates.count == Set(level.gates.map(\.color)).count,
            "Level \(level.id) has duplicate gates for the same color"
        )

        var occupied = level.walls.union(level.voids)
        for crate in level.crates {
            occupied.formUnion(crate.cells)
        }
        for block in level.initialBlocks {
            for cell in block.cells {
                #expect(level.isOnBoard(cell))
                #expect(!occupied.contains(cell), "Overlap at \(cell) in \(level.id)")
                occupied.insert(cell)
            }
        }
        for crate in level.crates {
            for block in crate.blocks {
                #expect(block.cells.allSatisfy(crate.contains), "Block \(block.id) sticks out of its crate in \(level.id)")
            }
        }
        let ids = level.initialBlocks.map(\.id) + level.crates.flatMap { $0.blocks.map(\.id) }
        #expect(ids.count == Set(ids).count, "Duplicate block ids in \(level.id)")

        var game = ShiftGame(level: level)
        for move in level.solutionHint {
            let ok = game.commitMove(blockID: move.blockID, to: move.to, exitVia: move.exitedVia)
            #expect(ok, "Solution failed in \(level.id): \(move)")
            if !ok { return }
        }
        #expect(game.isWon, "Level \(level.id) not won after solution")
        #expect(ShiftSolver.solve(level) != nil, "Solver can't solve \(level.id)")
    }
}
