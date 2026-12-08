import Foundation

public enum GameID: String, Codable, Sendable, Hashable, CaseIterable {
    case shift = "shift"
    case drop = "drop"
}

public enum GameAccent: String, Codable, Sendable, Hashable {
    case blue
    case orange
    case green
    case indigo
    case pink
    case teal
}

public enum FreePlayDifficulty: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case easy
    case medium
    case hard

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .easy: "Fácil"
        case .medium: "Media"
        case .hard: "Difícil"
        }
    }
}

public enum GameSessionMode: Equatable, Hashable, Sendable {
    case level(Int)
    case daily(DayKey)
    case freePlay(difficulty: FreePlayDifficulty, seed: UInt64)
}

public struct MiniGameDescriptor: Identifiable, Equatable, Hashable, Sendable {
    public let id: GameID
    public let name: String
    public let tagline: String
    public let symbol: String
    public let accent: GameAccent
    public let supportsDaily: Bool

    public init(
        id: GameID,
        name: String,
        tagline: String,
        symbol: String,
        accent: GameAccent,
        supportsDaily: Bool
    ) {
        self.id = id
        self.name = name
        self.tagline = tagline
        self.symbol = symbol
        self.accent = accent
        self.supportsDaily = supportsDaily
    }
}

public enum GameRegistry {
    public static let all: [MiniGameDescriptor] = [
        MiniGameDescriptor(
            id: .shift,
            name: "Shift",
            tagline: "Desliza cada pieza hacia su puerta.",
            symbol: "square.grid.2x2.fill",
            accent: .blue,
            supportsDaily: true
        ),
        MiniGameDescriptor(
            id: .drop,
            name: "Drop",
            tagline: "Mueve el agujero, crece y limpia el tablero.",
            symbol: "circle.inset.filled",
            accent: .indigo,
            supportsDaily: true
        ),
    ]

    public static func descriptor(for id: GameID) -> MiniGameDescriptor {
        guard let found = all.first(where: { $0.id == id }) else {
            preconditionFailure("Unregistered GameID: \(id)")
        }
        return found
    }
}
