import SimpleCore
import SwiftUI

struct GameHubView: View {
    let game: MiniGameDescriptor

    @Environment(ProgressStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    @State private var selectedDifficulty: FreePlayDifficulty = .medium
    @State private var activeSession: GameDestination?

    private var today: DayKey { .today() }

    var body: some View {
        let record = store.record(for: game.id)
        let streak = store.dailyStreak(for: game.id, asOf: today)
        let dailyResult = store.dailyResult(for: game.id, on: today)

        ScrollView {
            VStack(spacing: 18) {
                headerCard(record: record, streak: streak)
                levelsCard(record: record)
                dailyCard(result: dailyResult, streak: streak)
                freePlayCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(game.name)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $activeSession) { destination in
            GameRouterView(destination: destination)
        }
    }

    private func headerCard(record: GameRecord, streak: Int) -> some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                GameArtworkView(gameID: game.id)
                Text(game.name)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 16)
            }
            .frame(height: 136)

            HStack(spacing: 0) {
                statCell(value: "\(record.completedLevels)", label: "Niveles")
                Divider().frame(height: 28)
                statCell(value: "\(streak)", label: "Racha")
                Divider().frame(height: 28)
                statCell(value: "\(record.freePlayCompleted)", label: "Libres")
            }
            .padding(.vertical, 14)
            .background(Color(.secondarySystemGroupedBackground))
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.05), lineWidth: 0.5)
        )
    }

    private func statCell(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func levelsCard(record: GameRecord) -> some View {
        Button {
            activeSession = GameDestination(gameID: game.id, mode: .level(record.currentLevel))
        } label: {
            HStack(spacing: 14) {
                iconBadge("play.fill", color: accentColor)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Nivel \(record.currentLevel)")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    if game.isHardLevel(record.currentLevel) {
                        Label("Nivel difícil", systemImage: "flame.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                    } else {
                        Text("Dificultad progresiva")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(18)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
            )
        }
        .buttonStyle(HubPressButtonStyle())
    }

    private func dailyCard(result: DailyResult?, streak: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                iconBadge(
                    result == nil ? "calendar" : "checkmark",
                    color: result == nil ? .orange : .green
                )

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("Reto diario")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("· \(today.shortSpanishLabel)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    if let result {
                        Text(formattedDailyResult(result))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Un intento al día para mantener tu racha")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if streak > 0 {
                    Label("\(streak)", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                }
            }

            if let result {
                let shareText = ShareFormatter.dailySummary(
                    gameName: game.name,
                    result: result,
                    usesMoves: game.id == .shift
                )
                HStack(spacing: 10) {
                    Label("Completado hoy", systemImage: "lock.fill")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)

                    Spacer()

                    ShareLink(item: shareText) {
                        Label("Compartir", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .clipShape(Capsule())
                }
            } else {
                Button {
                    activeSession = GameDestination(gameID: game.id, mode: .daily(today))
                } label: {
                    Text("Jugar reto de hoy")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .clipShape(Capsule())
            }
        }
        .padding(18)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private var freePlayCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                iconBadge("shuffle", color: .teal)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Modo libre")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text("Mapas aleatorios a tu ritmo")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            Picker("Dificultad", selection: $selectedDifficulty) {
                ForEach(FreePlayDifficulty.allCases) { diff in
                    Text(diff.label).tag(diff)
                }
            }
            .pickerStyle(.segmented)

            Button {
                let seed = UInt64.random(in: 1 ... UInt64.max)
                activeSession = GameDestination(
                    gameID: game.id,
                    mode: .freePlay(difficulty: selectedDifficulty, seed: seed)
                )
            } label: {
                Text("Jugar mapa aleatorio")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.bordered)
            .tint(accentColor)
            .clipShape(Capsule())
        }
        .padding(18)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
    }

    private func iconBadge(_ systemName: String, color: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background(color, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private var accentColor: Color {
        switch game.accent {
        case .blue: .blue
        case .orange: .orange
        case .green: .green
        case .indigo: .indigo
        case .pink: .pink
        case .teal: .teal
        }
    }

    private func formattedDailyResult(_ result: DailyResult) -> String {
        if game.id == .shift {
            return "\(result.moves) mov · \(ShareFormatter.formatDuration(result.durationSeconds))"
        }
        return ShareFormatter.formatDuration(result.durationSeconds)
    }
}

private struct HubPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}
