import DropEngine
import SceneKit
import SimpleCore
import SwiftUI

struct DropView: View {
    let initialMode: GameSessionMode

    @Environment(ProgressStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    @State private var mode: GameSessionMode
    @State private var level: DropLevel
    @State private var controller: DropSceneController
    @State private var hud: DropHUDState
    @State private var popupHost = DropPopupRelay()
    @State private var hasRecordedWin = false

    init(mode: GameSessionMode) {
        self.initialMode = mode
        let loaded = Self.makeLevel(for: mode)
        self._mode = State(initialValue: mode)
        self._level = State(initialValue: loaded)
        self._controller = State(initialValue: DropSceneController(level: loaded, isDark: false))
        self._hud = State(
            initialValue: DropHUDState(
                remainingByTarget: Dictionary(uniqueKeysWithValues: loaded.targets.map { ($0.id, $0.count) }),
                sizeLevel: 1,
                remainingSeconds: loaded.timeLimitSeconds,
                totalSeconds: loaded.timeLimitSeconds,
                isWon: false,
                isTimeUp: false
            )
        )
    }

    var body: some View {
        ZStack {
            // Full-bleed 120 Hz 3D SceneKit canvas (also draws CALayer joystick & CATextLayer popups with 0 SwiftUI redraws)
            DropSceneHost(controller: controller, popupRelay: popupHost, isDark: colorScheme == .dark)
                .ignoresSafeArea()

            // Subtle size pill sitting cleanly beneath the centered hole
            VStack {
                Spacer()
                Text("Tamaño \(hud.sizeLevel)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.ultraThinMaterial, in: Capsule())
                    .offset(y: 78)
                Spacer()
            }
            .allowsHitTesting(false)

            // Minimalist top HUD (Back · Countdown Timer · Reset + clean Target Goal chips)
            VStack(spacing: 10) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 8)

                targetStrip
                    .padding(.horizontal, 18)

                Spacer()
            }

            if hud.isWon {
                winOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            } else if hud.isTimeUp {
                timeUpOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.86), value: hud.isWon)
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: hud.isTimeUp)
        .onAppear {
            controller.setAppearance(isDark: colorScheme == .dark)
            controller.onHUDChange = { newState in
                hud = newState
                if newState.isWon && !hasRecordedWin {
                    hasRecordedWin = true
                    recordWin()
                }
            }
            controller.onPopup = { popup in
                popupHost.emit(popup)
            }
        }
        .onChange(of: colorScheme) { _, newScheme in
            controller.setAppearance(isDark: newScheme == .dark)
        }
    }

    private var elapsedSeconds: Int {
        max(1, hud.totalSeconds - hud.remainingSeconds)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            circleIconButton(systemName: "chevron.left", label: "Volver") {
                dismiss()
            }

            Spacer()

            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Text(shortModeLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(ShareFormatter.formatDuration(hud.remainingSeconds))
                        .font(.headline.weight(.bold).monospacedDigit())
                        .foregroundStyle(hud.remainingSeconds <= 15 ? .red : .primary)
                }

                GeometryReader { geo in
                    let ratio = Double(hud.remainingSeconds) / Double(max(1, hud.totalSeconds))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.primary.opacity(0.10))
                        Capsule()
                            .fill(ratio > 0.30 ? Color.green : (ratio > 0.15 ? Color.orange : Color.red))
                            .frame(width: geo.size.width * max(0, min(1, ratio)))
                    }
                }
                .frame(width: 112, height: 4)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: Capsule())

            Spacer()

            circleIconButton(systemName: "arrow.counterclockwise", label: "Reiniciar") {
                restartCurrentLevel()
            }
        }
    }

    private var targetStrip: some View {
        HStack(spacing: 8) {
            ForEach(level.targets) { target in
                let remaining = hud.remainingByTarget[target.id] ?? 0
                let done = remaining <= 0
                HStack(spacing: 6) {
                    TargetShapeIcon(kind: target.kind, color: DropPalette.swiftUIColor(target.color))
                        .frame(width: 22, height: 22)

                    if done {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.green)
                    } else {
                        Text("\(remaining)")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(.primary)
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .opacity(done ? 0.58 : 1.0)
            }
        }
    }

    private var shortModeLabel: String {
        switch mode {
        case .level(let number): "Niv. \(number)"
        case .daily(let day): day.shortSpanishLabel
        case .freePlay(let difficulty, _): difficulty.label
        }
    }

    private func circleIconButton(
        systemName: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }

    private var timeUpOverlay: some View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.55 : 0.25)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                Image(systemName: "clock.badge.exclamationmark.fill")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(.orange)

                VStack(spacing: 4) {
                    Text("Tiempo agotado")
                        .font(.title3.weight(.bold))
                    Text("Te faltaron \(hud.remainingByTarget.values.reduce(0, +)) piezas objetivo.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 10) {
                    Button {
                        restartCurrentLevel()
                    } label: {
                        Text("Reintentar")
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
            .padding(26)
            .frame(maxWidth: 300)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.14), radius: 28, y: 12)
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

                    Text("Tiempo \(ShareFormatter.formatDuration(elapsedSeconds)) · Tamaño \(hud.sizeLevel)")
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
                            moves: 0,
                            durationSeconds: elapsedSeconds
                        )
                        let shareText = ShareFormatter.dailySummary(
                            gameName: "Drop",
                            result: result,
                            usesMoves: false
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
        controller.loadLevel(nextLevel)
    }

    private func restartCurrentLevel() {
        hasRecordedWin = false
        controller.reset()
    }

    private func recordWin() {
        switch mode {
        case .level(let number):
            store.recordLevelClear(
                game: .drop,
                level: number,
                moves: 0,
                durationSeconds: elapsedSeconds
            )
        case .freePlay:
            store.recordFreePlayClear(
                game: .drop,
                moves: 0,
                durationSeconds: elapsedSeconds
            )
        case .daily(let day):
            store.recordDailyClear(
                game: .drop,
                day: day,
                moves: 0,
                durationSeconds: elapsedSeconds
            )
        }
    }

    private static func makeLevel(for mode: GameSessionMode) -> DropLevel {
        switch mode {
        case .level(let number):
            DropGenerator.level(number: number)
        case .daily(let day):
            DropGenerator.daily(day: day)
        case .freePlay(let difficulty, let seed):
            DropGenerator.freePlay(difficulty: difficulty, seed: seed)
        }
    }
}

@MainActor
private final class DropPopupRelay {
    weak var view: DropTouchSCNView?

    func emit(_ popup: DropFloatingPopup) {
        view?.spawnPopupLayer(popup)
    }
}

/// Goal icon with volume, so each shape reads at a glance: isometric cube, standing cylinder with
/// its lid, tilted capsule, shaded ball. Drawn in the shape's own color, as on the map.
private struct TargetShapeIcon: View {
    let kind: DropPropKind
    let color: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let light = Color.white.opacity(0.38)
            let shade = Color.black.opacity(0.22)

            func fill(_ path: Path, _ overlay: Color? = nil) {
                context.fill(path, with: .color(color))
                if let overlay { context.fill(path, with: .color(overlay)) }
            }

            switch kind {
            case .cube:
                let top = Path { p in
                    p.move(to: CGPoint(x: w * 0.5, y: h * 0.04))
                    p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.27))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.5))
                    p.addLine(to: CGPoint(x: w * 0.06, y: h * 0.27))
                    p.closeSubpath()
                }
                let left = Path { p in
                    p.move(to: CGPoint(x: w * 0.06, y: h * 0.27))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.5))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.96))
                    p.addLine(to: CGPoint(x: w * 0.06, y: h * 0.73))
                    p.closeSubpath()
                }
                let right = Path { p in
                    p.move(to: CGPoint(x: w * 0.94, y: h * 0.27))
                    p.addLine(to: CGPoint(x: w * 0.94, y: h * 0.73))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.96))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.5))
                    p.closeSubpath()
                }
                fill(left)
                fill(right, shade)
                fill(top, light)

            case .cylinder:
                let rx = w * 0.36, ry = h * 0.13
                let body = Path(CGRect(x: w * 0.5 - rx, y: h * 0.17, width: rx * 2, height: h * 0.66))
                let bottom = Path(ellipseIn: CGRect(x: w * 0.5 - rx, y: h * 0.83 - ry, width: rx * 2, height: ry * 2))
                let top = Path(ellipseIn: CGRect(x: w * 0.5 - rx, y: h * 0.17 - ry, width: rx * 2, height: ry * 2))
                fill(bottom)
                fill(body)
                context.fill(
                    Path(CGRect(x: w * 0.5 + rx * 0.35, y: h * 0.17, width: rx * 0.65, height: h * 0.66)),
                    with: .color(shade)
                )
                fill(top, light)

            case .capsule, .bar:
                var pill = context
                pill.translateBy(x: w * 0.5, y: h * 0.5)
                pill.rotate(by: .degrees(-35))
                let length = w * 1.0, thick = kind == .capsule ? w * 0.42 : w * 0.34
                let rect = CGRect(x: -length / 2, y: -thick / 2, width: length, height: thick)
                let shape = kind == .capsule
                    ? Path(roundedRect: rect, cornerRadius: thick / 2)
                    : Path(roundedRect: rect, cornerRadius: thick * 0.2)
                pill.fill(shape, with: .color(color))
                pill.fill(Path(CGRect(x: rect.minX, y: 0, width: length, height: thick / 2)).intersection(shape), with: .color(shade))
                pill.fill(
                    Path(roundedRect: CGRect(x: rect.minX + thick * 0.4, y: rect.minY + thick * 0.14, width: length * 0.5, height: thick * 0.2), cornerRadius: thick * 0.1),
                    with: .color(light)
                )

            case .sphere:
                let circle = Path(ellipseIn: CGRect(x: w * 0.04, y: h * 0.04, width: w * 0.92, height: h * 0.92))
                context.fill(circle, with: .radialGradient(
                    Gradient(colors: [Color.white.opacity(0.75), color, color, Color.black.opacity(0.35)]),
                    center: CGPoint(x: w * 0.36, y: h * 0.32), startRadius: 0, endRadius: w * 0.72
                ))
                context.fill(circle, with: .color(color.opacity(0.35)))

            case .disc, .ring:
                let rx = w * 0.46, ry = h * 0.2
                let side = Path(CGRect(x: w * 0.5 - rx, y: h * 0.42, width: rx * 2, height: h * 0.16))
                fill(Path(ellipseIn: CGRect(x: w * 0.5 - rx, y: h * 0.58 - ry, width: rx * 2, height: ry * 2)), shade)
                fill(side, shade)
                fill(Path(ellipseIn: CGRect(x: w * 0.5 - rx, y: h * 0.42 - ry, width: rx * 2, height: ry * 2)), light)
                if kind == .ring {
                    context.fill(
                        Path(ellipseIn: CGRect(x: w * 0.5 - rx * 0.5, y: h * 0.42 - ry * 0.5, width: rx, height: ry)),
                        with: .color(.black.opacity(0.45))
                    )
                }

            case .pyramid:
                let left = Path { p in
                    p.move(to: CGPoint(x: w * 0.5, y: h * 0.04))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.96))
                    p.addLine(to: CGPoint(x: w * 0.04, y: h * 0.8))
                    p.closeSubpath()
                }
                let right = Path { p in
                    p.move(to: CGPoint(x: w * 0.5, y: h * 0.04))
                    p.addLine(to: CGPoint(x: w * 0.96, y: h * 0.8))
                    p.addLine(to: CGPoint(x: w * 0.5, y: h * 0.96))
                    p.closeSubpath()
                }
                fill(left, light)
                fill(right, shade)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Custom SCNView that renders the translucent joystick and floating +1/+3/+6 popups purely
/// via Core Animation CALayers — zero SwiftUI re-renders during 120 Hz gameplay.
private final class DropTouchSCNView: SCNView {
    weak var controller: DropSceneController?

    private let joystickBaseLayer = CALayer()
    private let joystickKnobLayer = CALayer()
    private let joystickMaxRadius: CGFloat = 48.0
    private var joystickOrigin: CGPoint = .zero
    private var isDragging = false

    override init(frame: CGRect, options: [String: Any]? = nil) {
        super.init(frame: frame, options: options)
        setupJoystickLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupJoystickLayers() {
        joystickBaseLayer.bounds = CGRect(x: 0, y: 0, width: 96, height: 96)
        joystickBaseLayer.cornerRadius = 48
        joystickBaseLayer.backgroundColor = UIColor(white: 1.0, alpha: 0.14).cgColor
        joystickBaseLayer.borderColor = UIColor(white: 1.0, alpha: 0.34).cgColor
        joystickBaseLayer.borderWidth = 1.5
        joystickBaseLayer.isHidden = true
        layer.addSublayer(joystickBaseLayer)

        joystickKnobLayer.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
        joystickKnobLayer.cornerRadius = 22
        joystickKnobLayer.backgroundColor = UIColor(white: 1.0, alpha: 0.44).cgColor
        joystickKnobLayer.borderColor = UIColor(white: 1.0, alpha: 0.68).cgColor
        joystickKnobLayer.borderWidth = 1.5
        joystickKnobLayer.isHidden = true
        layer.addSublayer(joystickKnobLayer)
    }

    func spawnPopupLayer(_ popup: DropFloatingPopup) {
        let textLayer = CATextLayer()
        textLayer.contentsScale = window?.windowScene?.screen.scale ?? 3.0
        textLayer.string = popup.text
        textLayer.font = UIFont.systemFont(ofSize: popup.isPenalty ? 20 : 18, weight: .heavy)
        textLayer.fontSize = popup.isPenalty ? 20 : 18
        textLayer.alignmentMode = .center
        textLayer.foregroundColor = (popup.isPenalty ? UIColor.systemRed : UIColor.white).cgColor
        textLayer.shadowColor = UIColor.black.cgColor
        textLayer.shadowOpacity = 0.45
        textLayer.shadowRadius = 2.5
        textLayer.shadowOffset = CGSize(width: 0, height: 1)

        let startX = bounds.midX + popup.offsetX
        let startY = bounds.midY + popup.offsetY - 12
        textLayer.bounds = CGRect(x: 0, y: 0, width: 64, height: 28)
        textLayer.position = CGPoint(x: startX, y: startY)
        layer.addSublayer(textLayer)

        let duration: CFTimeInterval = 0.62
        let move = CABasicAnimation(keyPath: "position.y")
        move.fromValue = startY
        move.toValue = startY - 58
        move.duration = duration
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1.0
        fade.toValue = 0.0
        fade.duration = duration
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.78
        scale.toValue = 1.08
        scale.duration = duration * 0.45
        scale.timingFunction = CAMediaTimingFunction(name: .easeOut)

        let group = CAAnimationGroup()
        group.animations = [move, fade, scale]
        group.duration = duration
        group.fillMode = .forwards
        group.isRemovedOnCompletion = false
        textLayer.add(group, forKey: "rise")

        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) {
            textLayer.removeFromSuperlayer()
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: self)
        isDragging = true
        joystickOrigin = pt

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        joystickBaseLayer.position = pt
        joystickKnobLayer.position = pt
        joystickBaseLayer.isHidden = false
        joystickKnobLayer.isHidden = false
        CATransaction.commit()

        Haptics.shared.prepare()
        Haptics.shared.pickup()
        controller?.setJoystickInput(dirX: 0, dirZ: 0, isDragging: true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isDragging, let touch = touches.first else { return }
        let pt = touch.location(in: self)
        let dx = pt.x - joystickOrigin.x
        let dy = pt.y - joystickOrigin.y
        let dist = hypot(dx, dy)

        let knobPos: CGPoint
        let dirX: Float
        let dirZ: Float

        if dist < 4.0 {
            knobPos = pt
            dirX = 0
            dirZ = 0
        } else {
            let clamped = min(dist, joystickMaxRadius)
            let nx = dx / dist
            let ny = dy / dist
            let mag = Float(clamped / joystickMaxRadius)
            knobPos = CGPoint(x: joystickOrigin.x + nx * clamped, y: joystickOrigin.y + ny * clamped)
            dirX = Float(nx) * mag
            dirZ = Float(ny) * mag
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        joystickKnobLayer.position = knobPos
        CATransaction.commit()

        controller?.setJoystickInput(dirX: dirX, dirZ: dirZ, isDragging: true)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouch()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouch()
    }

    private func endTouch() {
        guard isDragging else { return }
        isDragging = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        joystickBaseLayer.isHidden = true
        joystickKnobLayer.isHidden = true
        CATransaction.commit()

        Haptics.shared.drop()
        controller?.setJoystickInput(dirX: 0, dirZ: 0, isDragging: false)
    }
}

private struct DropSceneHost: UIViewRepresentable {
    let controller: DropSceneController
    let popupRelay: DropPopupRelay
    let isDark: Bool

    func makeUIView(context: Context) -> DropTouchSCNView {
        let view = DropTouchSCNView(frame: .zero, options: nil)
        view.controller = controller
        popupRelay.view = view
        view.scene = controller.scene
        view.delegate = controller
        view.pointOfView = controller.cameraNode
        view.isPlaying = true
        view.rendersContinuously = true
        view.preferredFramesPerSecond = 120
        view.antialiasingMode = .multisampling2X
        view.allowsCameraControl = false
        view.isMultipleTouchEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ uiView: DropTouchSCNView, context: Context) {
        popupRelay.view = uiView
        controller.setAppearance(isDark: isDark)
    }
}
