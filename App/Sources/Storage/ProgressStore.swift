import Foundation
import Observation
import SimpleCore

@MainActor
@Observable
final class ProgressStore {
    private(set) var progress: SimpleProgress
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        let resolvedURL = fileURL ?? Self.defaultFileURL()
        self.fileURL = resolvedURL
        self.progress = Self.load(from: resolvedURL)
    }

    func record(for game: GameID) -> GameRecord {
        progress.record(for: game)
    }

    func recordLevelClear(game: GameID, level: Int, moves: Int, durationSeconds: Int) {
        progress.recordLevelClear(
            game: game,
            level: level,
            moves: moves,
            durationSeconds: durationSeconds
        )
        save()
    }

    func recordFreePlayClear(game: GameID, moves: Int, durationSeconds: Int) {
        progress.recordFreePlayClear(
            game: game,
            moves: moves,
            durationSeconds: durationSeconds
        )
        save()
    }

    func recordDailyClear(
        game: GameID,
        day: DayKey,
        moves: Int,
        durationSeconds: Int,
        parMoves: Int? = nil
    ) {
        progress.recordDailyClear(
            game: game,
            day: day,
            moves: moves,
            durationSeconds: durationSeconds,
            parMoves: parMoves
        )
        save()
    }

    func dailyResult(for game: GameID, on day: DayKey) -> DailyResult? {
        progress.dailyResult(for: game, on: day)
    }

    func hasCompletedDaily(for game: GameID, on day: DayKey) -> Bool {
        progress.hasCompletedDaily(for: game, on: day)
    }

    func dailyStreak(for game: GameID, asOf today: DayKey = .today()) -> Int {
        progress.dailyStreak(for: game, asOf: today)
    }

    func resetAll() {
        progress = SimpleProgress()
        save()
    }

    private func save() {
        do {
            let folder = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(progress)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Keep running cleanly.
        }
    }

    private static func load(from url: URL) -> SimpleProgress {
        guard let data = try? Data(contentsOf: url) else {
            return SimpleProgress()
        }
        if var decoded = try? JSONDecoder().decode(SimpleProgress.self, from: data) {
            // Migrate v0.1.0 "block_out" key cleanly to "shift".
            if let legacy = decoded.games.removeValue(forKey: "block_out"),
               decoded.games[GameID.shift.rawValue] == nil
            {
                decoded.games[GameID.shift.rawValue] = legacy
            }
            return decoded
        }
        let backupURL = url.deletingLastPathComponent()
            .appendingPathComponent("progress-unreadable-\(Int(Date.now.timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: url, to: backupURL)
        return SimpleProgress()
    }

    private static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Simple", isDirectory: true)
            .appendingPathComponent("progress.json")
    }
}
