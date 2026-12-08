import Testing
@testable import SimpleCore

@Suite("SimpleCore")
struct SimpleCoreTests {
    @Test("Daily seeds are deterministic and distinct across games, days and levels")
    func dailySeedsDeterministic() {
        let dayA = DayKey(year: 2026, month: 12, day: 8)
        let dayB = DayKey(year: 2026, month: 12, day: 9)

        #expect(DailySeed.seed(for: .shift, day: dayA) == DailySeed.seed(for: .shift, day: dayA))
        #expect(DailySeed.seed(for: .shift, day: dayA) != DailySeed.seed(for: .shift, day: dayB))
        #expect(DailySeed.seed(for: .shift, day: dayA) != DailySeed.seed(for: .drop, day: dayA))
        #expect(DailySeed.seed(for: .shift, level: 1) != DailySeed.seed(for: .shift, level: 2))
    }

    @Test("DayKey previousDay crosses month and year boundaries")
    func dayKeyBoundaries() {
        let jan1 = DayKey(year: 2026, month: 1, day: 1)
        #expect(jan1.previousDay() == DayKey(year: 2025, month: 12, day: 31))

        let mar1 = DayKey(year: 2026, month: 3, day: 1)
        #expect(mar1.previousDay() == DayKey(year: 2026, month: 2, day: 28))
    }

    @Test("Progress tracks levels, one-shot daily results, free play and streaks")
    func progressTracking() {
        var progress = SimpleProgress()
        let day1 = DayKey(year: 2026, month: 12, day: 6)
        let day2 = DayKey(year: 2026, month: 12, day: 7)
        let day3 = DayKey(year: 2026, month: 12, day: 8)

        progress.recordLevelClear(game: .shift, level: 1, moves: 6, durationSeconds: 22)
        #expect(progress.record(for: .shift).currentLevel == 2)
        #expect(progress.record(for: .shift).completedLevels == 1)

        progress.recordFreePlayClear(game: .drop, moves: 0, durationSeconds: 40)
        #expect(progress.record(for: .drop).freePlayCompleted == 1)
        #expect(progress.record(for: .drop).currentLevel == 1)

        progress.recordDailyClear(game: .shift, day: day1, moves: 14, durationSeconds: 50, parMoves: 12)
        progress.recordDailyClear(game: .shift, day: day2, moves: 12, durationSeconds: 40, parMoves: 12)
        #expect(progress.dailyStreak(for: .shift, asOf: day3) == 2)

        progress.recordDailyClear(game: .shift, day: day3, moves: 15, durationSeconds: 45, parMoves: 11)
        #expect(progress.dailyStreak(for: .shift, asOf: day3) == 3)
        #expect(progress.hasCompletedDaily(for: .shift, on: day3))

        // Daily challenge is one-shot per day: a second attempt does not overwrite the recorded result.
        progress.recordDailyClear(game: .shift, day: day3, moves: 9, durationSeconds: 20, parMoves: 11)
        #expect(progress.dailyResult(for: .shift, on: day3)?.moves == 15)
    }

    @Test("ShareFormatter formats both move-based and time-only daily summaries")
    func shareSummary() {
        let shiftResult = DailyResult(
            day: DayKey(year: 2026, month: 12, day: 8),
            moves: 10,
            durationSeconds: 74,
            parMoves: 11
        )
        #expect(
            ShareFormatter.dailySummary(gameName: "Shift", result: shiftResult, usesMoves: true)
                == "Simple · Shift · 8 dic\n10 mov · 1:14 ★"
        )

        let dropResult = DailyResult(
            day: DayKey(year: 2026, month: 12, day: 8),
            moves: 0,
            durationSeconds: 52
        )
        #expect(
            ShareFormatter.dailySummary(gameName: "Drop", result: dropResult, usesMoves: false)
                == "Simple · Drop · 8 dic\n0:52"
        )
    }
}
