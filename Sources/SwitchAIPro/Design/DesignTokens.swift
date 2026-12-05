import SwiftUI

/// Airbnb DESIGN.md (`VoltAgent/awesome-design-md`) × Soft Pastel Lavender-Iris System.
/// - 90% generous airy canvas & crisp cards (`#FFFFFF` / `#F7F7F7` Light, `#16161C` / `#1F1F27` Dark)
/// - Warm human ink ramp (`#222222` -> `#3F3F3F` -> `#6A6A6A` -> `#929292`)
/// - Single soft pastel Lavender-Iris accent (`#8E82F5` Light / `#ABA2FF` Dark — noticeably lighter & gentler)
/// - Delicate 1pt hairline borders (`#EBEBEB` / `#DDDDDD`) and Airbnb single-tier soft elevation.
struct LiquidTheme {
    let isDark: Bool

    var stageBackground: Color {
        isDark ? Color(hex: 0x14141B, opacity: 0.88) : Color(hex: 0xFFFFFF, opacity: 0.88)
    }

    var glassFill: Color {
        isDark ? Color(hex: 0x1F1F29, opacity: 0.76) : Color(hex: 0xFFFFFF, opacity: 0.86)
    }

    var glassFillElevated: Color {
        isDark ? Color(hex: 0x282835, opacity: 0.88) : Color(hex: 0xFFFFFF, opacity: 0.96)
    }

    /// Airbnb `surface-soft` (`#F7F7F7`) / `surface-strong` (`#F2F2F2`)
    var glassWellFill: Color {
        isDark ? Color(hex: 0x262632, opacity: 0.72) : Color(hex: 0xF5F5F8, opacity: 0.92)
    }

    var circleButtonFill: Color {
        isDark ? Color(hex: 0x2B2B38, opacity: 0.85) : Color(hex: 0xF2F2F6, opacity: 0.95)
    }

    /// Airbnb Ink (`#222222` Light, soft off-white Dark)
    var primaryInk: Color {
        isDark ? Color(hex: 0xF5F5FA) : Color(hex: 0x222222)
    }

    /// Airbnb Body (`#3F3F3F`) & Muted (`#6A6A6A`)
    var secondaryInk: Color {
        isDark ? Color(hex: 0xC8C8D6) : Color(hex: 0x54545C)
    }

    /// Airbnb Muted Soft (`#929292`)
    var mutedInk: Color {
        isDark ? Color(hex: 0x8E8E9E) : Color(hex: 0x8A8A93)
    }

    /// Airbnb `hairline-soft` (`#EBEBEB`) / `hairline` (`#DDDDDD`)
    var hairline: Color {
        isDark ? Color.white.opacity(0.09) : Color(hex: 0xE6E6EC)
    }

    /// Lighter, gentler Pastel Lavender-Iris (`更淡一点点的柔和紫`)
    var accentIris: Color {
        isDark ? Color(hex: 0xACA2FF) : Color(hex: 0x8B7EF2)
    }

    /// Whisper-pale Lavender Mist for pill backgrounds & active washes
    var accentPeriwinkle: Color {
        isDark ? Color(hex: 0xC8C1FF) : Color(hex: 0xA89EFA)
    }

    var accentSoftWash: Color {
        isDark ? Color(hex: 0xABA2FF, opacity: 0.15) : Color(hex: 0xF3F1FF)
    }

    var accentDeepIris: Color {
        isDark ? Color(hex: 0x887BF0) : Color(hex: 0x7768E5)
    }

    /// Soft Sage-Mint for completed state
    var accentMint: Color {
        isDark ? Color(hex: 0x52D1B0) : Color(hex: 0x22A884)
    }

    /// Soft Rose-Berry for high memory threshold
    var accentAlert: Color {
        isDark ? Color(hex: 0xF285B4) : Color(hex: 0xDE5B91)
    }

    /// Subtle Airbnb hairline + delicate Liquid Glass top meniscus highlight
    var rimGradient: LinearGradient {
        if isDark {
            return LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.18), location: 0.0),
                    .init(color: Color.white.opacity(0.07), location: 0.50),
                    .init(color: Color(hex: 0xBDB5FF, opacity: 0.14), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                stops: [
                    .init(color: Color(hex: 0xE5E4EE), location: 0.0),
                    .init(color: Color(hex: 0xECEBF3), location: 0.50),
                    .init(color: Color(hex: 0xDDD9F7), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    /// Airbnb single-tier gentle shadow (`rgba(0,0,0,0.04) 0 2px 6px, rgba(0,0,0,0.08) 0 4px 10px`)
    var cardShadowColor: Color {
        isDark ? Color.black.opacity(0.32) : Color.black.opacity(0.055)
    }

    /// Official 6-Color LGBTQ Pride Rainbow Spectrum (seamlessly wrapped for AngularGradient)
    static let prideRainbowColors: [Color] = [
        Color(hex: 0xFF3B30), // 1. Red
        Color(hex: 0xFF9500), // 2. Orange
        Color(hex: 0xFFD60A), // 3. Yellow
        Color(hex: 0x34C759), // 4. Green
        Color(hex: 0x0A84FF), // 5. Blue
        Color(hex: 0xAF52DE), // 6. Violet
        Color(hex: 0xFF3B30)  // Wrap seamlessly back to Red
    ]
}
