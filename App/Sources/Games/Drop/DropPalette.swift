import DropEngine
import SwiftUI
import UIKit

struct DropPalette {
    let isDark: Bool

    var background: UIColor {
        isDark ? UIColor(red: 0.06, green: 0.065, blue: 0.08, alpha: 1.0)
               : UIColor(red: 0.90, green: 0.91, blue: 0.94, alpha: 1.0)
    }

    var floor: UIColor {
        isDark
            ? UIColor(red: 0.145, green: 0.155, blue: 0.185, alpha: 1.0)
            : UIColor(red: 0.955, green: 0.960, blue: 0.978, alpha: 1.0)
    }

    var borderWall: UIColor {
        isDark
            ? UIColor(red: 0.22, green: 0.23, blue: 0.27, alpha: 1.0)
            : UIColor(red: 0.84, green: 0.855, blue: 0.895, alpha: 1.0)
    }

    var holeRim: UIColor {
        isDark
            ? UIColor(red: 0.82, green: 0.84, blue: 0.89, alpha: 1.0)
            : UIColor(red: 0.80, green: 0.82, blue: 0.86, alpha: 1.0)
    }

    var xpTrack: UIColor {
        isDark
            ? UIColor(white: 1.0, alpha: 0.14)
            : UIColor(white: 0.0, alpha: 0.10)
    }

    var xpFill: UIColor {
        UIColor(red: 1.0, green: 0.78, blue: 0.12, alpha: 1.0)
    }

    var holePit: UIColor {
        UIColor(red: 0.025, green: 0.025, blue: 0.032, alpha: 1.0)
    }

    func propColor(_ color: DropPropColor) -> UIColor {
        switch color {
        case .coral:
            isDark
                ? UIColor(red: 1.00, green: 0.36, blue: 0.33, alpha: 1.0)
                : UIColor(red: 0.95, green: 0.28, blue: 0.25, alpha: 1.0)
        case .blue:
            isDark
                ? UIColor(red: 0.18, green: 0.58, blue: 1.00, alpha: 1.0)
                : UIColor(red: 0.05, green: 0.48, blue: 0.98, alpha: 1.0)
        case .mint:
            isDark
                ? UIColor(red: 0.20, green: 0.83, blue: 0.56, alpha: 1.0)
                : UIColor(red: 0.14, green: 0.74, blue: 0.48, alpha: 1.0)
        case .amber:
            isDark
                ? UIColor(red: 1.00, green: 0.68, blue: 0.14, alpha: 1.0)
                : UIColor(red: 0.97, green: 0.57, blue: 0.06, alpha: 1.0)
        case .indigo:
            isDark
                ? UIColor(red: 0.46, green: 0.45, blue: 0.98, alpha: 1.0)
                : UIColor(red: 0.36, green: 0.35, blue: 0.88, alpha: 1.0)
        case .rose:
            isDark
                ? UIColor(red: 1.00, green: 0.31, blue: 0.55, alpha: 1.0)
                : UIColor(red: 0.93, green: 0.23, blue: 0.46, alpha: 1.0)
        case .teal:
            isDark
                ? UIColor(red: 0.20, green: 0.78, blue: 0.86, alpha: 1.0)
                : UIColor(red: 0.08, green: 0.66, blue: 0.76, alpha: 1.0)
        case .lime:
            isDark
                ? UIColor(red: 0.72, green: 0.88, blue: 0.20, alpha: 1.0)
                : UIColor(red: 0.58, green: 0.78, blue: 0.10, alpha: 1.0)
        case .hazard:
            UIColor(red: 0.11, green: 0.11, blue: 0.13, alpha: 1.0)
        }
    }

    static func swiftUIColor(_ color: DropPropColor) -> Color {
        switch color {
        case .coral: Color(red: 0.96, green: 0.30, blue: 0.27)
        case .blue: Color(red: 0.08, green: 0.52, blue: 1.00)
        case .mint: Color(red: 0.16, green: 0.78, blue: 0.52)
        case .amber: Color(red: 0.98, green: 0.62, blue: 0.08)
        case .indigo: Color(red: 0.40, green: 0.39, blue: 0.92)
        case .rose: Color(red: 0.95, green: 0.26, blue: 0.50)
        case .teal: Color(red: 0.10, green: 0.70, blue: 0.80)
        case .lime: Color(red: 0.62, green: 0.82, blue: 0.14)
        case .hazard: Color(white: 0.14)
        }
    }
}
