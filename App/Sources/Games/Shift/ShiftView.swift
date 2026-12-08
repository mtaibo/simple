import ShiftEngine
import SimpleCore
import SpriteKit
import SwiftUI

struct ShiftView: View {
    let initialMode: GameSessionMode

    @Environment(ProgressStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var mode: GameSessionMode
    @State private var level: ShiftLevel
    @State private var scene: ShiftScene
    @State private var hud: ShiftHUDState
    @State private var elapsedSeconds: Int = 0
    @State private var hasRecordedWin: Bool = false

    init(mode: GameSessionMode) {
        self.initialMode = mode
        let loadedLevel = Self.makeLevel(for: mode)
        self._mode = State(initialValue: mode)
        self._level = State(initialValue: loadedLevel)
        self._scene = State(initialValue: ShiftScene(level: loadedLevel, isDark: false))
        self._hud = State(
            initialValue: ShiftHUDState(
                moves: 0,
                clearedBlocks: 0,
                totalBlocks: loadedLevel.initialBlocks.count,
                canUndo: false,
                isWon: false
            )
        )
    }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 8)

                statusBar
                    .padding(.horizontal, 24)
                    .padding(.top, 2)

                ShiftSceneHost(scene: scene, isDark: colorScheme == .dark)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.bottom, 16)
            }

            if hud.isWon {
                winOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: hud.isWon)
        .onAppear {
            scene.setAppearance(isDark: colorScheme == .dark)
            scene.onHUDChange = { newState in
                hud = newState
                if newState.isWon && !hasRecordedWin {
                    hasRecordedWin = true
                    recordWin(moves: newState.moves)
                }
            }
        }
        .onChange(of: colorScheme) { _, newScheme in
            scene.setAppearance(isDark: newScheme == .dark)
        }
        .task(id: level.id) {
            elapsedSeconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if !hud.isWon {
                    elapsedSeconds += 1
                }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            circleIconButton(systemName: "chevron.left", label: "Volver") {
                dismiss()
            }

            Spacer()

            Text(navigationTitle)
                .font(.headline)
                .foregroundStyle(.primary)

            Spacer()

            HStack(spacing: 8) {
                circleIconButton(
                    systemName: "arrow.uturn.backward",
                    label: "Deshacer",
                    disabled: !hud.canUndo || hud.isWon
                ) {
                    scene.undo()
                }

                circleIconButton(
                    systemName: "arrow.counterclockwise",
                    label: "Reiniciar",
                    disabled: hud.moves == 0 && !hud.isWon
                ) {
                    restartCurrentLevel()
                }
            }
        }
    }

    private func circleIconButton(
        systemName: String,
        label: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(disabled ? Color.secondary.opacity(0.38) : Color.primary)
                .frame(width: 40, height: 40)
                .background(
                    Color(.secondarySystemGroupedBackground),
                    in: Circle()
                )
        }
        .disabled(disabled)
        .accessibilityLabel(label)
    }

    private var navigationTitle: String {
        switch mode {
        case .level(let number):
            return "Nivel \(number)"
        case .daily(let day):
            return "Diario · \(day.shortSpanishLabel)"
        case .freePlay(let difficulty, _):
            return "Libre · \(difficulty.label)"
        }
    }

    private var statusBar: some View {
        HStack(spacing: 16) {
            metricPill(
                icon: "arrow.up.and.down.and.arrow.left.and.right",
                text: "\(hud.moves)"
            )

            metricPill(
                icon: "clock",
                text: ShareFormatter.formatDuration(elapsedSeconds)
            )

            Spacer()

            Text("\(hud.clearedBlocks) / \(hud.totalBlocks)")
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .font(.subheadline.weight(.medium).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func metricPill(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
            Text(text)
        }
    }

    private var winOverlay: some View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.55 : 0.22)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(.tint)

                VStack(spacing: 4) {
                    Text(winTitle)
                        .font(.title3.weight(.bold))

                    Text("\(hud.moves) mov · \(ShareFormatter.formatDuration(elapsedSeconds))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 10) {
                    switch mode {
                    case .level(let current):
                        Button {
                            advance(to: .level(current + 1))
                        } label: {
                            Text("Siguiente nivel")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Capsule())

                    case .freePlay(let difficulty, _):
                        Button {
                            advance(to: .freePlay(difficulty: difficulty, seed: UInt64.random(in: 1 ... UInt64.max)))
                        } label: {
                            Text("Otro mapa")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Capsule())

                        Button {
                            dismiss()
                        } label: {
                            Text("Volver")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Capsule())

                    case .daily(let day):
                        let result = DailyResult(
                            day: day,
                            moves: hud.moves,
                            durationSeconds: elapsedSeconds,
                            parMoves: level.parMoves
                        )
                        let shareText = ShareFormatter.dailySummary(
                            gameName: "Shift",
                            result: result,
                            usesMoves: true
                        )
                        ShareLink(item: shareText) {
                            Label("Compartir resultado", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Capsule())

                        Button {
                            dismiss()
                        } label: {
                            Text("Volver")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                        }
                        .buttonStyle(.bordered)
                        .clipShape(Capsule())
                    }
                }
            }
            .padding(26)
            .frame(maxWidth: 310)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.14), radius: 28, y: 12)
        }
    }

    private var winTitle: String {
        switch mode {
        case .level: "Nivel completado"
        case .daily: "Reto diario completado"
        case .freePlay: "Mapa completado"
        }
    }

    private func advance(to nextMode: GameSessionMode) {
        let nextLevel = Self.makeLevel(for: nextMode)
        mode = nextMode
        level = nextLevel
        hasRecordedWin = false
        elapsedSeconds = 0
        scene.setLevel(nextLevel)
    }

    private func restartCurrentLevel() {
        hasRecordedWin = false
        elapsedSeconds = 0
        scene.reset()
    }

    private func recordWin(moves: Int) {
        switch mode {
        case .level(let number):
            store.recordLevelClear(
                game: .shift,
                level: number,
                moves: moves,
                durationSeconds: elapsedSeconds
            )
        case .freePlay:
            store.recordFreePlayClear(
                game: .shift,
                moves: moves,
                durationSeconds: elapsedSeconds
            )
        case .daily(let day):
            store.recordDailyClear(
                game: .shift,
                day: day,
                moves: moves,
                durationSeconds: elapsedSeconds,
                parMoves: level.parMoves
            )
        }
    }

    private static func makeLevel(for mode: GameSessionMode) -> ShiftLevel {
        switch mode {
        case .level(let number):
            ShiftGenerator.level(number: number)
        case .daily(let day):
            ShiftGenerator.daily(day: day)
        case .freePlay(let difficulty, let seed):
            ShiftGenerator.freePlay(difficulty: difficulty, seed: seed)
        }
    }
}

private struct ShiftSceneHost: UIViewRepresentable {
    let scene: ShiftScene
    let isDark: Bool

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.backgroundColor = .clear
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.isMultipleTouchEnabled = false
        view.preferredFramesPerSecond = 120
        view.presentScene(scene)
        return view
    }

    func updateUIView(_ uiView: SKView, context: Context) {
        scene.setAppearance(isDark: isDark)
    }
}
