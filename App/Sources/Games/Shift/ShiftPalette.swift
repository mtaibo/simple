import ShiftEngine
import UIKit

struct ShiftPalette {
    let isDark: Bool

    var background: UIColor {
        isDark ? UIColor.black : UIColor(red: 0.949, green: 0.949, blue: 0.969, alpha: 1.0)
    }

    var trayFill: UIColor {
        isDark
            ? UIColor(red: 0.11, green: 0.11, blue: 0.118, alpha: 1.0)
            : UIColor(red: 0.99, green: 0.99, blue: 1.0, alpha: 1.0)
    }

    var trayBorder: UIColor {
        isDark
            ? UIColor(white: 1.0, alpha: 0.10)
            : UIColor(white: 0.0, alpha: 0.07)
    }

    var cellTile: UIColor {
        isDark
            ? UIColor(white: 1.0, alpha: 0.045)
            : UIColor(red: 0.935, green: 0.937, blue: 0.955, alpha: 1.0)
    }

    var wallFill: UIColor {
        isDark
            ? UIColor(red: 0.24, green: 0.24, blue: 0.26, alpha: 1.0)
            : UIColor(red: 0.78, green: 0.79, blue: 0.82, alpha: 1.0)
    }

    var wallDot: UIColor {
        isDark
            ? UIColor(white: 1.0, alpha: 0.18)
            : UIColor(white: 1.0, alpha: 0.55)
    }

    var crateFill: UIColor {
        isDark
            ? UIColor(red: 0.20, green: 0.20, blue: 0.22, alpha: 1.0)
            : UIColor(red: 0.86, green: 0.87, blue: 0.90, alpha: 1.0)
    }

    var crateStripe: UIColor {
        isDark
            ? UIColor(white: 1.0, alpha: 0.05)
            : UIColor(white: 1.0, alpha: 0.55)
    }

    var crateBorder: UIColor {
        isDark
            ? UIColor(white: 1.0, alpha: 0.14)
            : UIColor(white: 0.0, alpha: 0.10)
    }

    var counterText: UIColor {
        isDark ? UIColor(white: 1.0, alpha: 0.92) : UIColor(white: 0.0, alpha: 0.72)
    }

    /// A frozen gate: its color washed out towards ice.
    func frozenFill(for color: BlockColor) -> UIColor {
        let ice = isDark
            ? UIColor(red: 0.62, green: 0.78, blue: 0.92, alpha: 1.0)
            : UIColor(red: 0.76, green: 0.88, blue: 0.97, alpha: 1.0)
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        fill(for: color).getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        ice.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        let t: CGFloat = 0.7
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1.0)
    }

    var shadowColor: UIColor {
        isDark
            ? UIColor(white: 0.0, alpha: 0.58)
            : UIColor(white: 0.0, alpha: 0.18)
    }

    func fill(for color: BlockColor) -> UIColor {
        switch color {
        case .coral:
            isDark
                ? UIColor(red: 1.00, green: 0.34, blue: 0.31, alpha: 1.0)
                : UIColor(red: 0.95, green: 0.27, blue: 0.24, alpha: 1.0)
        case .blue:
            isDark
                ? UIColor(red: 0.14, green: 0.55, blue: 1.00, alpha: 1.0)
                : UIColor(red: 0.03, green: 0.47, blue: 0.98, alpha: 1.0)
        case .mint:
            isDark
                ? UIColor(red: 0.18, green: 0.81, blue: 0.55, alpha: 1.0)
                : UIColor(red: 0.13, green: 0.74, blue: 0.48, alpha: 1.0)
        case .amber:
            isDark
                ? UIColor(red: 1.00, green: 0.66, blue: 0.12, alpha: 1.0)
                : UIColor(red: 0.97, green: 0.57, blue: 0.05, alpha: 1.0)
        case .indigo:
            isDark
                ? UIColor(red: 0.44, green: 0.43, blue: 0.98, alpha: 1.0)
                : UIColor(red: 0.35, green: 0.34, blue: 0.88, alpha: 1.0)
        case .rose:
            isDark
                ? UIColor(red: 1.00, green: 0.30, blue: 0.54, alpha: 1.0)
                : UIColor(red: 0.93, green: 0.22, blue: 0.46, alpha: 1.0)
        }
    }

    func topLight(for color: BlockColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        fill(for: color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: max(0.25, s * 0.84), brightness: min(1.0, b * 1.14), alpha: a)
    }

    func rimShade(for color: BlockColor) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        fill(for: color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: min(1.0, s * 1.12), brightness: max(0.18, b * 0.72), alpha: a)
    }
}
