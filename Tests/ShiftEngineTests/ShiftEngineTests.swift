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

    @Test("First 30 progressive levels are valid, 1-gate-per-color, include complications and are 100% solvable")
    func progressiveLevelsSolvable() {
        var sawAxisLock = false
        var sawCountdownLock = false

        for n in 1 ... 30 {
            let level = ShiftGenerator.level(number: n)
            assertValidAndSolvable(level)
            if n >= 4 && level.initialBlocks.contains(where: { $0.axisLock != .none }) {
                sawAxisLock = true
            }
            if n >= 7 && level.initialBlocks.contains(where: { $0.lockCount > 0 }) {
                sawCountdownLock = true
            }
        }
        #expect(sawAxisLock)
        #expect(sawCountdownLock)
    }

    @Test("Daily and Free Play levels across all difficulties are deterministic and solvable")
    func dailyAndFreePlaySolvable() {
        for day in 1 ... 15 {
            let key = DayKey(year: 2026, month: 12, day: day)
            let a = ShiftGenerator.daily(day: key)
            let b = ShiftGenerator.daily(day: key)
            #expect(a == b)
            assertValidAndSolvable(a)
        }

        for diff in FreePlayDifficulty.allCases {
            for s in UInt64(1) ... 5 {
                let level = ShiftGenerator.freePlay(difficulty: diff, seed: s * 7919)
                assertValidAndSolvable(level)
            }
        }
    }

    private func assertValidAndSolvable(_ level: ShiftLevel) {
        #expect(level.initialBlocks.count >= 5, "Level \(level.id) has too few blocks")
        #expect(!level.gates.isEmpty, "Level \(level.id) has no gates")
        #expect(
            level.gates.count == Set(level.gates.map(\.color)).count,
            "Level \(level.id) has duplicate gates for the same color"
        )

        var occupied = level.walls
        for wall in level.walls {
            #expect(level.isInBounds(wall))
        }
        for block in level.initialBlocks {
            for cell in block.cells {
                #expect(level.isInBounds(cell))
                #expect(!occupied.contains(cell), "Overlap at \(cell) in \(level.id)")
                occupied.insert(cell)
            }
        }

        var game = ShiftGame(level: level)
        for block in game.blocks {
            #expect(game.exitEdge(for: block.id) == nil, "Block \(block.id) starts ready to exit in \(level.id)")
        }

        for move in level.solutionHint {
            let ok = game.commitMove(blockID: move.blockID, to: move.to, exitVia: move.exitedVia)
            #expect(ok, "Solution failed in \(level.id): \(move)")
        }
        #expect(game.isWon, "Level \(level.id) not won after solution")
    }
}
