import Foundation

public struct DailyResult: Codable, Equatable, Sendable {
    public let day: DayKey
    public let moves: Int
    public let durationSeconds: Int
    public let parMoves: Int?

    public init(day: DayKey, moves: Int, durationSeconds: Int, parMoves: Int? = nil) {
        self.day = day
        self.moves = moves
        self.durationSeconds = durationSeconds
        self.parMoves = parMoves
    }
}

public struct GameRecord: Codable, Equatable, Sendable {
    public var currentLevel: Int
    public var completedLevels: Int
    public var freePlayCompleted: Int
    public var dailyResults: [String: DailyResult]
    public var totalMoves: Int
    public var totalPlaySeconds: Int

    public init(
        currentLevel: Int = 1,
        completedLevels: Int = 0,
        freePlayCompleted: Int = 0,
        dailyResults: [String: DailyResult] = [:],
        totalMoves: Int = 0,
        totalPlaySeconds: Int = 0
    ) {
        self.currentLevel = max(1, currentLevel)
        self.completedLevels = max(0, completedLevels)
        self.freePlayCompleted = max(0, freePlayCompleted)
        self.dailyResults = dailyResults
        self.totalMoves = max(0, totalMoves)
        self.totalPlaySeconds = max(0, totalPlaySeconds)
    }

    private enum CodingKeys: String, CodingKey {
        case currentLevel, completedLevels, freePlayCompleted, dailyResults, totalMoves, totalPlaySeconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.currentLevel = max(1, try c.decodeIfPresent(Int.self, forKey: .currentLevel) ?? 1)
        self.completedLevels = max(0, try c.decodeIfPresent(Int.self, forKey: .completedLevels) ?? 0)
        self.freePlayCompleted = max(0, try c.decodeIfPresent(Int.self, forKey: .freePlayCompleted) ?? 0)
        self.dailyResults = try c.decodeIfPresent([String: DailyResult].self, forKey: .dailyResults) ?? [:]
        self.totalMoves = max(0, try c.decodeIfPresent(Int.self, forKey: .totalMoves) ?? 0)
        self.totalPlaySeconds = max(0, try c.decodeIfPresent(Int.self, forKey: .totalPlaySeconds) ?? 0)
    }
}

public struct SimpleProgress: Codable, Equatable, Sendable {
    public var games: [String: GameRecord]

    public init(games: [String: GameRecord] = [:]) {
        self.games = games
    }

    public func record(for game: GameID) -> GameRecord {
        games[game.rawValue] ?? GameRecord()
    }

    public mutating func recordLevelClear(
        game: GameID,
        level: Int,
        moves: Int,
        durationSeconds: Int
    ) {
        var entry = record(for: game)
        if level >= entry.currentLevel {
            entry.currentLevel = level + 1
            entry.completedLevels = max(entry.completedLevels, level)
        }
        entry.totalMoves += max(0, moves)
        entry.totalPlaySeconds += max(0, durationSeconds)
        games[game.rawValue] = entry
    }

    public mutating func recordFreePlayClear(
        game: GameID,
        moves: Int,
        durationSeconds: Int
    ) {
        var entry = record(for: game)
        entry.freePlayCompleted += 1
        entry.totalMoves += max(0, moves)
        entry.totalPlaySeconds += max(0, durationSeconds)
        games[game.rawValue] = entry
    }

    /// Daily challenge is one-shot per day: once recorded, it stays locked and cannot be overwritten.
    public mutating func recordDailyClear(
        game: GameID,
        day: DayKey,
        moves: Int,
        durationSeconds: Int,
        parMoves: Int? = nil
    ) {
        var entry = record(for: game)
        let key = day.isoString
        guard entry.dailyResults[key] == nil else { return }
        entry.dailyResults[key] = DailyResult(
            day: day,
            moves: max(0, moves),
            durationSeconds: max(0, durationSeconds),
            parMoves: parMoves
        )
        entry.totalMoves += max(0, moves)
        entry.totalPlaySeconds += max(0, durationSeconds)
        games[game.rawValue] = entry
    }

    public func dailyResult(for game: GameID, on day: DayKey) -> DailyResult? {
        record(for: game).dailyResults[day.isoString]
    }

    public func hasCompletedDaily(for game: GameID, on day: DayKey) -> Bool {
        dailyResult(for: game, on: day) != nil
    }

    public func dailyStreak(for game: GameID, asOf today: DayKey) -> Int {
        let results = record(for: game).dailyResults
        var cursor = today
        if results[cursor.isoString] == nil {
            cursor = cursor.previousDay()
        }
        var streak = 0
        while results[cursor.isoString] != nil {
            streak += 1
            cursor = cursor.previousDay()
        }
        return streak
    }

    public var totalCompletedLevels: Int {
        games.values.reduce(0) { $0 + $1.completedLevels }
    }

    public var totalDailyCompletions: Int {
        games.values.reduce(0) { $0 + $1.dailyResults.count }
    }

    public var totalFreePlayCompletions: Int {
        games.values.reduce(0) { $0 + $1.freePlayCompleted }
    }
}

public enum ShareFormatter {
    public static func formatDuration(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%d:%02d", mins, secs)
    }

    public static func dailySummary(
        gameName: String,
        result: DailyResult,
        usesMoves: Bool = true
    ) -> String {
        var line = "Simple · \(gameName) · \(result.day.shortSpanishLabel)\n"
        if usesMoves {
            line += "\(result.moves) mov · \(formatDuration(result.durationSeconds))"
            if let par = result.parMoves, par > 0, result.moves <= par {
                line += " ★"
            }
        } else {
            line += formatDuration(result.durationSeconds)
        }
        return line
    }
}
