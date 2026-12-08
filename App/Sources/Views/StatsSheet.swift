import SimpleCore
import SwiftUI

struct StatsSheet: View {
    @Environment(ProgressStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Resumen") {
                    statRow("Niveles completados", value: "\(store.progress.totalCompletedLevels)")
                    statRow("Retos diarios", value: "\(store.progress.totalDailyCompletions)")
                    statRow("Partidas libres", value: "\(store.progress.totalFreePlayCompletions)")
                }

                ForEach(GameRegistry.all) { game in
                    let record = store.record(for: game.id)
                    let streak = store.dailyStreak(for: game.id)
                    Section(game.name) {
                        statRow("Nivel actual", value: "\(record.currentLevel)")
                        statRow("Racha diaria", value: streak == 1 ? "1 día" : "\(streak) días")
                        statRow("Modo libre", value: "\(record.freePlayCompleted)")
                        statRow("Tiempo jugado", value: formatTotalTime(record.totalPlaySeconds))
                    }
                }
            }
            .scrollIndicators(.hidden)
            .navigationTitle("Estadísticas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func statRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func formatTotalTime(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rem = minutes % 60
        return "\(hours) h \(rem) min"
    }
}
