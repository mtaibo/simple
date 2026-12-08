import Foundation

public struct DayKey: Codable, Hashable, Sendable, Comparable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public static func today(calendar: Calendar = .current, now: Date = .now) -> DayKey {
        let components = calendar.dateComponents([.year, .month, .day], from: now)
        return DayKey(
            year: components.year ?? 2026,
            month: components.month ?? 1,
            day: components.day ?? 1
        )
    }

    public var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public func previousDay(calendar: Calendar? = nil) -> DayKey {
        let cal = calendar ?? .gregorian
        guard
            let date = cal.date(from: DateComponents(year: year, month: month, day: day)),
            let prev = cal.date(byAdding: .day, value: -1, to: date)
        else {
            return DayKey(year: year, month: month, day: max(1, day - 1))
        }
        let comps = cal.dateComponents([.year, .month, .day], from: prev)
        return DayKey(
            year: comps.year ?? year,
            month: comps.month ?? month,
            day: comps.day ?? day
        )
    }

    public var shortSpanishLabel: String {
        let months = [
            "ene", "feb", "mar", "abr", "may", "jun",
            "jul", "ago", "sep", "oct", "nov", "dic",
        ]
        let monthName = (1...12).contains(month) ? months[month - 1] : "\(month)"
        return "\(day) \(monthName)"
    }

    public static func < (lhs: DayKey, rhs: DayKey) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

private extension Calendar {
    static let gregorian: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return cal
    }()
}

/// Deterministic SplitMix64 pseudo-random number generator.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

public enum DailySeed {
    /// Stable FNV-1a 64-bit hash (independent of process hash randomization).
    public static func hash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01B3
        }
        return hash
    }

    public static func seed(for game: GameID, day: DayKey) -> UInt64 {
        hash("simple:daily:\(game.rawValue):\(day.isoString)")
    }

    public static func seed(for game: GameID, level: Int) -> UInt64 {
        hash("simple:level:\(game.rawValue):\(max(1, level))")
    }
}
