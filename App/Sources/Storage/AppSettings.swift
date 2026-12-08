import Observation
import SwiftUI

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Sistema"
        case .light: "Claro"
        case .dark: "Oscuro"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum HapticIntensity: String, CaseIterable, Identifiable {
    case soft
    case medium
    case strong

    var id: String { rawValue }

    var label: String {
        switch self {
        case .soft: "Suave"
        case .medium: "Media"
        case .strong: "Fuerte"
        }
    }

    var multiplier: Float {
        switch self {
        case .soft: 0.55
        case .medium: 0.80
        case .strong: 1.0
        }
    }
}

enum DragHapticMode: String, CaseIterable, Identifiable {
    case off
    case pickupAndDrop
    case perCell
    case continuous

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: "Desactivada"
        case .pickupAndDrop: "Solo al coger y soltar"
        case .perCell: "Al pasar por casillas"
        case .continuous: "Continua durante el arrastre"
        }
    }
}

enum DisintegrateHapticMode: String, CaseIterable, Identifiable {
    case off
    case single
    case progressive

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: "Desactivada"
        case .single: "Un solo toque"
        case .progressive: "Progresiva"
        }
    }
}

struct HapticsConfig: Equatable {
    var enabled: Bool
    var intensity: HapticIntensity
    var dragMode: DragHapticMode
    var disintegrateMode: DisintegrateHapticMode
    var winEnabled: Bool
}

@MainActor
@Observable
final class AppSettings {
    var soundEnabled: Bool {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: Keys.sound) }
    }

    var hapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(hapticsEnabled, forKey: Keys.haptics) }
    }

    var hapticIntensity: HapticIntensity {
        didSet { UserDefaults.standard.set(hapticIntensity.rawValue, forKey: Keys.hapticIntensity) }
    }

    var dragHapticMode: DragHapticMode {
        didSet { UserDefaults.standard.set(dragHapticMode.rawValue, forKey: Keys.dragHapticMode) }
    }

    var disintegrateHapticMode: DisintegrateHapticMode {
        didSet { UserDefaults.standard.set(disintegrateHapticMode.rawValue, forKey: Keys.disintegrateHapticMode) }
    }

    var winHapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(winHapticsEnabled, forKey: Keys.winHaptics) }
    }

    var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }

    var hapticsConfig: HapticsConfig {
        HapticsConfig(
            enabled: hapticsEnabled,
            intensity: hapticIntensity,
            dragMode: dragHapticMode,
            disintegrateMode: disintegrateHapticMode,
            winEnabled: winHapticsEnabled
        )
    }

    private enum Keys {
        static let sound = "simple.soundEnabled"
        static let haptics = "simple.hapticsEnabled"
        static let hapticIntensity = "simple.hapticIntensity"
        static let dragHapticMode = "simple.dragHapticMode"
        static let disintegrateHapticMode = "simple.disintegrateHapticMode"
        static let winHaptics = "simple.winHapticsEnabled"
        static let appearance = "simple.appearance"
    }

    init() {
        let defaults = UserDefaults.standard
        self.soundEnabled = defaults.object(forKey: Keys.sound) as? Bool ?? true
        self.hapticsEnabled = defaults.object(forKey: Keys.haptics) as? Bool ?? true
        self.hapticIntensity = defaults.string(forKey: Keys.hapticIntensity)
            .flatMap(HapticIntensity.init(rawValue:)) ?? .soft
        self.dragHapticMode = defaults.string(forKey: Keys.dragHapticMode)
            .flatMap(DragHapticMode.init(rawValue:)) ?? .pickupAndDrop
        self.disintegrateHapticMode = defaults.string(forKey: Keys.disintegrateHapticMode)
            .flatMap(DisintegrateHapticMode.init(rawValue:)) ?? .single
        self.winHapticsEnabled = defaults.object(forKey: Keys.winHaptics) as? Bool ?? true
        self.appearance = defaults.string(forKey: Keys.appearance)
            .flatMap(AppAppearance.init(rawValue:)) ?? .system
    }
}
