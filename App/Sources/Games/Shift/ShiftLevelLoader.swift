import ShiftEngine
import SimpleCore

/// Generates Shift levels off the main thread and keeps a few ready, so the next campaign level
/// is usually built while the current one is being played.
actor ShiftLevelLoader {
    static let shared = ShiftLevelLoader()

    private var cache: [GameSessionMode: ShiftLevel] = [:]
    private var order: [GameSessionMode] = []
    private var inFlight: [GameSessionMode: Task<ShiftLevel, Never>] = [:]

    func level(for mode: GameSessionMode) async -> ShiftLevel {
        if let cached = cache[mode] {
            return cached
        }
        if let running = inFlight[mode] {
            return await running.value
        }
        let task = Task.detached(priority: .userInitiated) {
            Self.generate(mode)
        }
        inFlight[mode] = task
        let level = await task.value
        inFlight[mode] = nil
        store(level, for: mode)
        return level
    }

    func prefetch(_ mode: GameSessionMode) {
        guard cache[mode] == nil, inFlight[mode] == nil else { return }
        let task = Task.detached(priority: .utility) {
            Self.generate(mode)
        }
        inFlight[mode] = task
        Task {
            let level = await task.value
            self.finishPrefetch(level, for: mode)
        }
    }

    private func finishPrefetch(_ level: ShiftLevel, for mode: GameSessionMode) {
        inFlight[mode] = nil
        store(level, for: mode)
    }

    private func store(_ level: ShiftLevel, for mode: GameSessionMode) {
        cache[mode] = level
        order.removeAll { $0 == mode }
        order.append(mode)
        while order.count > 4 {
            cache[order.removeFirst()] = nil
        }
    }

    private static func generate(_ mode: GameSessionMode) -> ShiftLevel {
        switch mode {
        case .level(let number):
            return ShiftGenerator.level(number: number)
        case .daily(let day):
            return ShiftGenerator.daily(day: day)
        case .freePlay(let difficulty, let seed):
            return ShiftGenerator.freePlay(difficulty: difficulty, seed: seed)
        }
    }
}
