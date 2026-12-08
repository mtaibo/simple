import SimpleCore
import SwiftUI

struct GameDestination: Hashable, Identifiable {
    let gameID: GameID
    let mode: GameSessionMode

    var id: String {
        switch mode {
        case .level(let n): "\(gameID.rawValue):level:\(n)"
        case .daily(let day): "\(gameID.rawValue):daily:\(day.isoString)"
        case .freePlay(let diff, let seed): "\(gameID.rawValue):free:\(diff.rawValue):\(seed)"
        }
    }
}

struct GameRouterView: View {
    let destination: GameDestination

    var body: some View {
        switch destination.gameID {
        case .shift:
            ShiftView(mode: destination.mode)
        case .drop:
            DropView(mode: destination.mode)
        }
    }
}
