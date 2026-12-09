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
    @State private var level: ShiftLevel?
    @State private var scene: ShiftScene?
    @State private var hud = ShiftHUDState(moves: 0, clearedBlocks: 0, totalBlocks: 0, canUndo: false, isWon: false)
    @State private var elapsedSeconds: Int = 0
    @State private var hasRecordedWin: Bool = false
    /// Seed of the next free play map, generated while the current one is played.
    @State private var nextFreePlaySeed: UInt64?

    init(mode: GameSessionMode) {
        self.initialMode = mode
        self._mode = State(initialValue: mode)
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

                ZStack {
                    if let scene {
                        ShiftSceneHost(scene: scene, isDark: colorScheme == .dark)
                    }
                    if level == nil {
                        ProgressView()
                            .controlSize(.large)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 16)
            }

            if hud.isWon && level != nil {
                winOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: hud.isWon)
        .task {
            await load(initialMode)
        }
        .onChange(of: colorScheme) { _, newScheme in
            scene?.setAppearance(isDark: newScheme == .dark)
        }
        .task(id: level?.id) {
            guard level != nil else { return }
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

            HStack(spacing: 6) {
                Text(navigationTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                if level?.isHard == true {
                    Label("Difícil", systemImage: "flame.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.orange, in: Capsule())
                }
            }

            Spacer()

            HStack(spacing: 8) {
                circleIconButton(
                    systemName: "arrow.uturn.backward",
                    label: "Deshacer",
                    disabled: !hud.canUndo || hud.isWon
                ) {
                    scene?.undo()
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
                starRow

                VStack(spacing: 4) {
                    Text(winTitle)
                        .font(.title3.weight(.bold))

                    Text("\(hud.moves) mov · \(ShareFormatter.formatDuration(elapsedSeconds))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)

                    if let level, earnedStars < 3 {
                        Text("3 estrellas en \(ShareFormatter.formatDuration(level.starThresholds.three))")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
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
                            advance(to: .freePlay(difficulty: difficulty, seed: nextFreePlaySeed ?? UInt64.random(in: 1 ... UInt64.max)))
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
                            parMoves: level?.parMoves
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

    private var earnedStars: Int {
        level?.stars(forSeconds: elapsedSeconds) ?? 1
    }

    /// Stars for the time taken: the timer only counts up, there is no limit.
    private var starRow: some View {
        HStack(spacing: 6) {
            ForEach(0 ..< 3, id: \.self) { index in
                Image(systemName: index < earnedStars ? "star.fill" : "star")
                    .font(.system(size: index == 1 ? 40 : 32, weight: .semibold))
                    .foregroundStyle(index < earnedStars ? Color.yellow : Color.secondary.opacity(0.4))
                    .offset(y: index == 1 ? -6 : 0)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(earnedStars) de 3 estrellas")
    }

    private var winTitle: String {
        switch mode {
        case .level: "Nivel completado"
        case .daily: "Reto diario completado"
        case .freePlay: "Mapa completado"
        }
    }

    private func advance(to nextMode: GameSessionMode) {
        level = nil
        hud = ShiftHUDState(moves: 0, clearedBlocks: 0, totalBlocks: 0, canUndo: false, isWon: false)
        Task {
            await load(nextMode)
        }
    }

    /// Builds (or takes the prefetched) level for `nextMode` and shows it; prefetches the next campaign level.
    private func load(_ nextMode: GameSessionMode) async {
        let nextLevel = await ShiftLevelLoader.shared.level(for: nextMode)
        mode = nextMode
        hasRecordedWin = false
        elapsedSeconds = 0
        hud = ShiftHUDState(
            moves: 0,
            clearedBlocks: 0,
            totalBlocks: nextLevel.totalBlockCount,
            canUndo: false,
            isWon: false
        )
        if let scene {
            scene.setLevel(nextLevel)
        } else {
            let created = ShiftScene(level: nextLevel, isDark: colorScheme == .dark)
            created.onHUDChange = { newState in
                hud = newState
                if newState.isWon && !hasRecordedWin {
                    hasRecordedWin = true
                    recordWin(moves: newState.moves)
                }
            }
            scene = created
        }
        level = nextLevel
        switch nextMode {
        case .level(let number):
            await ShiftLevelLoader.shared.prefetch(.level(number + 1))
        case .freePlay(let difficulty, _):
            let seed = UInt64.random(in: 1 ... UInt64.max)
            nextFreePlaySeed = seed
            await ShiftLevelLoader.shared.prefetch(.freePlay(difficulty: difficulty, seed: seed))
        case .daily:
            break
        }
    }

    private func restartCurrentLevel() {
        hasRecordedWin = false
        elapsedSeconds = 0
        scene?.reset()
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
                parMoves: level?.parMoves
            )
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
