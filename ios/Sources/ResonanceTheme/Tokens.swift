import Foundation

/// Canonical design tokens for Resonance. This file is the only place product
/// colours, spacing and radii are defined; SwiftUI maps these values, and a
/// future canonical Negative token package can replace the values here without
/// touching a screen. No view owns a literal colour.
public struct ThemeColor: Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(hex: UInt32, alpha: Double = 1.0) {
        self.red = Double((hex >> 16) & 0xFF) / 255.0
        self.green = Double((hex >> 8) & 0xFF) / 255.0
        self.blue = Double(hex & 0xFF) / 255.0
        self.alpha = alpha
    }

    public var hex: UInt32 {
        let r = UInt32((red * 255.0).rounded())
        let g = UInt32((green * 255.0).rounded())
        let b = UInt32((blue * 255.0).rounded())
        return (r << 16) | (g << 8) | b
    }
}

/// Semantic colour roles. Values are the dark scheme shipped by the Android
/// app today; they are intentionally not named after a screen.
public struct ResonanceColors: Equatable, Sendable {
    public var primary: ThemeColor
    public var onPrimary: ThemeColor
    public var primaryContainer: ThemeColor
    public var onPrimaryContainer: ThemeColor
    public var background: ThemeColor
    public var surface: ThemeColor
    public var surfaceVariant: ThemeColor
    public var onBackground: ThemeColor
    public var onSurface: ThemeColor
    public var onSurfaceVariant: ThemeColor
    public var error: ThemeColor
    public var outline: ThemeColor
}

public struct ResonanceSpacing: Equatable, Sendable {
    public var xSmall: Double = 4
    public var small: Double = 8
    public var medium: Double = 12
    public var large: Double = 16
    public var xLarge: Double = 20
    public var xxLarge: Double = 24
}

public struct ResonanceRadii: Equatable, Sendable {
    public var card: Double = 16
    public var control: Double = 12
}

public struct ResonanceThemeDefinition: Equatable, Sendable {
    public var colors: ResonanceColors
    public var spacing: ResonanceSpacing
    public var radii: ResonanceRadii
}

public enum ResonanceBrand {
    /// The Android Resonance dark palette, transcribed once.
    public static let current = ResonanceThemeDefinition(
        colors: ResonanceColors(
            primary: ThemeColor(hex: 0xA1E9E2),
            onPrimary: ThemeColor(hex: 0x003739),
            primaryContainer: ThemeColor(hex: 0x0B5164),
            onPrimaryContainer: ThemeColor(hex: 0xC4F4EE),
            background: ThemeColor(hex: 0x0B1417),
            surface: ThemeColor(hex: 0x101D21),
            surfaceVariant: ThemeColor(hex: 0x17272C),
            onBackground: ThemeColor(hex: 0xE1E9EA),
            onSurface: ThemeColor(hex: 0xE1E9EA),
            onSurfaceVariant: ThemeColor(hex: 0xADBBBF),
            error: ThemeColor(hex: 0xFFB4AB),
            outline: ThemeColor(hex: 0x3A4A4F)
        ),
        spacing: ResonanceSpacing(),
        radii: ResonanceRadii()
    )

    /// A future canonical Negative token set can be supplied here and selected
    /// in one place, without screens reading raw values.
    public static var selected: ResonanceThemeDefinition = current
}

#if canImport(SwiftUI)
import SwiftUI

public extension ThemeColor {
    var color: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }
}

public extension ResonanceColors {
    var primaryColor: Color { primary.color }
    var onPrimaryColor: Color { onPrimary.color }
    var primaryContainerColor: Color { primaryContainer.color }
    var onPrimaryContainerColor: Color { onPrimaryContainer.color }
    var backgroundColor: Color { background.color }
    var surfaceColor: Color { surface.color }
    var surfaceVariantColor: Color { surfaceVariant.color }
    var onBackgroundColor: Color { onBackground.color }
    var onSurfaceColor: Color { onSurface.color }
    var onSurfaceVariantColor: Color { onSurfaceVariant.color }
    var errorColor: Color { error.color }
    var outlineColor: Color { outline.color }
}
#endif
