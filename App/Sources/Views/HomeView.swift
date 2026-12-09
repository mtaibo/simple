import SimpleCore
import SwiftUI

struct HomeView: View {
    @Environment(\.colorScheme) private var colorScheme

    @State private var showingStats = false
    @State private var showingSettings = false
    /// `-openShiftLevel <n>` / `-openDropLevel <n>` open that level at launch, for screenshots and
    /// device measurements (only when the argument is passed).
    @State private var debugSession: GameDestination?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    ForEach(GameRegistry.all) { game in
                        NavigationLink(value: game.id) {
                            gameCard(game)
                        }
                        .buttonStyle(CardPressButtonStyle())
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Simple")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingStats = true
                    } label: {
                        Image(systemName: "chart.bar")
                    }
                    .accessibilityLabel("Estadísticas")

                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Ajustes")
                }
            }
            .navigationDestination(for: GameID.self) { gameID in
                GameHubView(game: GameRegistry.descriptor(for: gameID))
            }
            .fullScreenCover(item: $debugSession) { destination in
                GameRouterView(destination: destination)
            }
            .task {
                let shiftLevel = UserDefaults.standard.integer(forKey: "openShiftLevel")
                let dropLevel = UserDefaults.standard.integer(forKey: "openDropLevel")
                try? await Task.sleep(for: .milliseconds(400))
                if shiftLevel > 0, debugSession == nil {
                    debugSession = GameDestination(gameID: .shift, mode: .level(shiftLevel))
                } else if dropLevel > 0, debugSession == nil {
                    debugSession = GameDestination(gameID: .drop, mode: .level(dropLevel))
                }
            }
            .sheet(isPresented: $showingStats) {
                StatsSheet()
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheet()
            }
        }
    }

    private func gameCard(_ game: MiniGameDescriptor) -> some View {
        ZStack(alignment: .bottomLeading) {
            GameArtworkView(gameID: game.id)

            Text(game.name)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
                .padding(.horizontal, 24)
                .padding(.bottom, 22)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 188)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06),
                    lineWidth: 0.75
                )
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.30 : 0.06),
            radius: 16,
            y: 6
        )
    }
}

private struct CardPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
