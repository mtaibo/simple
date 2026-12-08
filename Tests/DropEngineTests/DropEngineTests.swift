import Testing
import SimpleCore
@testable import DropEngine

@Suite("DropEngine")
struct DropEngineTests {
    @Test("First 30 Drop levels have stacked structures, targets and completable XP growth curves")
    func progressiveLevelsCompletable() {
        var sawStackedProps = false
        var sawHazards = false

        for n in 1 ... 30 {
            let level = DropGenerator.level(number: n)
            assertValid(level)
            if level.props.contains(where: { $0.y > 1.0 }) { sawStackedProps = true }
            if n >= 4 && !level.hazardProps.isEmpty { sawHazards = true }
        }
        #expect(sawStackedProps)
        #expect(sawHazards)
    }

    @Test("Drop daily challenges are deterministic and Free Play difficulties are completable")
    func dailyAndFreePlay() {
        for day in 1 ... 15 {
            let key = DayKey(year: 2026, month: 12, day: day)
            let a = DropGenerator.daily(day: key)
            let b = DropGenerator.daily(day: key)
            #expect(a == b)
            assertValid(a)
        }

        for diff in FreePlayDifficulty.allCases {
            for s in UInt64(1) ... 5 {
                let level = DropGenerator.freePlay(difficulty: diff, seed: s * 104_729)
                assertValid(level)
            }
        }
    }

    private func assertValid(_ level: DropLevel) {
        #expect(level.props.count >= 120, "Level \(level.id) is too sparse (\(level.props.count) props)")
        #expect(level.totalTargetItems >= 10, "Level \(level.id) has too few targets")
        #expect(!level.targets.isEmpty, "Level \(level.id) has no target goals")
        #expect(level.isGrowthCompletable, "Level \(level.id) XP growth cannot reach largest target")
        #expect(level.timeLimitSeconds >= 60)

        for prop in level.props {
            #expect(abs(prop.x) <= level.arenaWidth * 0.5)
            #expect(abs(prop.z) <= level.arenaDepth * 0.5)
            #expect(prop.y >= 0)
            #expect(prop.physicalFitRadius > 0)
        }
    }

    @Test("Every prop shape's physicalFitRadius clears the hole opening at its unlock size")
    func physicalFitRadiusClearance() {
        let level = DropGenerator.level(number: 1)
        let maxHoleRadius = level.sizeRadii.last ?? 0
        for kind in DropPropKind.allCases {
            let prop = DropProp(
                id: 1, kind: kind, color: .blue, tier: 4,
                x: 0, y: 0.5, z: 0, radius: 0.78, height: 1.02, mass: 2.8, points: 8
            )
            // Must fit comfortably inside the max-size hole with margin for the 16-segment collar (1.03x)
            #expect(prop.physicalFitRadius <= maxHoleRadius * DropLevel.holeFitRatio)
        }
    }
}
