import CoreHaptics
import UIKit

@MainActor
final class Haptics {
    static let shared = Haptics()

    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let notificationGenerator = UINotificationFeedbackGenerator()

    private var engine: CHHapticEngine?
    private var supportsCoreHaptics: Bool
    private var lastContinuousPulseTime: TimeInterval = 0

    var config = HapticsConfig(
        enabled: true,
        intensity: .soft,
        dragMode: .pickupAndDrop,
        disintegrateMode: .single,
        winEnabled: true
    )

    private init() {
        self.supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        if supportsCoreHaptics {
            setupEngine()
        }
    }

    private func setupEngine() {
        do {
            let created = try CHHapticEngine()
            created.isAutoShutdownEnabled = true
            created.resetHandler = { [weak self] in
                Task { @MainActor in
                    try? self?.engine?.start()
                }
            }
            engine = created
        } catch {
            supportsCoreHaptics = false
        }
    }

    func prepare() {
        guard config.enabled else { return }
        lightImpact.prepare()
        softImpact.prepare()
        if config.dragMode == .perCell {
            selectionGenerator.prepare()
        }
        if supportsCoreHaptics {
            try? engine?.start()
        }
    }

    func pickup() {
        guard config.enabled, config.dragMode != .off else { return }
        lightImpact.impactOccurred(intensity: CGFloat(0.60 * config.intensity.multiplier))
    }

    func drop() {
        guard config.enabled, config.dragMode != .off else { return }
        softImpact.impactOccurred(intensity: CGFloat(0.52 * config.intensity.multiplier))
    }

    func buttonTap() {
        guard config.enabled else { return }
        lightImpact.impactOccurred(intensity: CGFloat(0.50 * config.intensity.multiplier))
    }

    func step() {
        guard config.enabled, config.dragMode == .perCell else { return }
        if supportsCoreHaptics {
            playTransient(intensity: 0.30 * config.intensity.multiplier, sharpness: 0.45)
        } else {
            selectionGenerator.selectionChanged()
            selectionGenerator.prepare()
        }
    }

    /// Subtle continuous friction texture while sliding a block (only when `.continuous` is selected).
    func continuousDrag(speedCellsPerSec: CGFloat, now: TimeInterval) {
        guard config.enabled, config.dragMode == .continuous else { return }
        guard speedCellsPerSec > 0.35 else { return }
        let interval = max(0.036, 0.068 - Double(min(speedCellsPerSec, 14.0)) * 0.0022)
        guard now - lastContinuousPulseTime >= interval else { return }
        lastContinuousPulseTime = now

        let speedFactor = Float(min(1.0, max(0.25, speedCellsPerSec / 12.0)))
        let intensity = (0.16 + 0.16 * speedFactor) * config.intensity.multiplier
        if supportsCoreHaptics {
            playTransient(intensity: intensity, sharpness: 0.30)
        } else {
            softImpact.impactOccurred(intensity: CGFloat(intensity))
        }
    }

    func disintegrate(duration: Double, overrideMode: DisintegrateHapticMode? = nil) {
        guard config.enabled else { return }
        let mode = overrideMode ?? config.disintegrateMode
        let scale = config.intensity.multiplier

        switch mode {
        case .off:
            return

        case .single:
            if supportsCoreHaptics {
                playTransient(intensity: 0.72 * scale, sharpness: 0.65)
            } else {
                mediumImpact.impactOccurred(intensity: CGFloat(0.72 * scale))
            }

        case .progressive:
            guard supportsCoreHaptics, let engine else {
                mediumImpact.impactOccurred(intensity: CGFloat(0.65 * scale))
                return
            }
            do {
                try engine.start()
                let clamped = max(0.16, min(duration, 0.42))
                let ticks = max(4, Int(clamped / 0.048))
                var events: [CHHapticEvent] = []

                for i in 0 ..< ticks {
                    let progress = Double(i) / Double(max(1, ticks - 1))
                    let time = progress * (clamped * 0.82)
                    let intensity = Float(0.18 + 0.28 * progress) * scale
                    let sharpness = Float(0.42 + 0.30 * progress)
                    events.append(
                        CHHapticEvent(
                            eventType: .hapticTransient,
                            parameters: [
                                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
                            ],
                            relativeTime: time
                        )
                    )
                }

                events.append(
                    CHHapticEvent(
                        eventType: .hapticTransient,
                        parameters: [
                            CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.58 * scale),
                            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.72),
                        ],
                        relativeTime: clamped * 0.90
                    )
                )

                let pattern = try CHHapticPattern(events: events, parameters: [])
                let player = try engine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
            } catch {
                mediumImpact.impactOccurred(intensity: CGFloat(0.65 * scale))
            }
        }
    }

    func win() {
        guard config.enabled, config.winEnabled else { return }
        notificationGenerator.notificationOccurred(.success)
    }

    func error() {
        guard config.enabled else { return }
        notificationGenerator.notificationOccurred(.error)
    }

    private func playTransient(intensity: Float, sharpness: Float) {
        guard let engine else { return }
        do {
            try engine.start()
            let event = CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: min(1.0, max(0.05, intensity))),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: min(1.0, max(0.05, sharpness))),
                ],
                relativeTime: 0
            )
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            // Silently ignore transient playback errors.
        }
    }
}
