import SwiftUI
import UIKit

extension Color {
    /// Calendar color tuned so fills, borders, and titles stay readable in the current scheme.
    func eventDisplayColor(for colorScheme: ColorScheme) -> Color {
        let ui = UIColor(self)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0

        guard ui.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return self
        }

        switch colorScheme {
        case .dark:
            // Keep chroma, lift brightness so borders/titles read on dark backgrounds.
            return Color(
                UIColor(
                    hue: hue,
                    saturation: min(max(saturation, 0.45), 0.85),
                    brightness: max(brightness, 0.72),
                    alpha: alpha
                )
            )
        default:
            // Boost chroma and only gently deepen so fills stay vivid on white (not muddy).
            return Color(
                UIColor(
                    hue: hue,
                    saturation: min(max(saturation * 1.12, 0.55), 0.95),
                    brightness: min(max(brightness, 0.58), 0.84),
                    alpha: alpha
                )
            )
        }
    }

    /// Title color for a solid filled event — picks light or dark ink for contrast on `self`.
    func contrastingTitleColor() -> Color {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return .white
        }
        // Relative luminance (sRGB).
        let luminance = (0.2126 * red) + (0.7152 * green) + (0.0722 * blue)
        return luminance > 0.62
            ? Color(red: 0.08, green: 0.09, blue: 0.11)
            : Color.white
    }
}
