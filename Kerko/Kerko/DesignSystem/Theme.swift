import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Colour tokens (light + dark)

extension Color {
    /// Dynamic colour that resolves per appearance.
    init(light: UInt32, dark: UInt32) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #else
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
        #endif
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif

/// A colour defined once per appearance. Kept as plain numbers so tests can check contrast (WCAG) for every pairing.
nonisolated struct ThemeColor: Sendable {
    let light: UInt32
    let dark: UInt32

    func hex(dark isDark: Bool) -> UInt32 { isDark ? dark : light }
}

extension Color {
    init(_ theme: ThemeColor) { self.init(light: theme.light, dark: theme.dark) }
}

nonisolated enum KPalette {
    static let background = ThemeColor(light: 0xF5F7FA, dark: 0x0B0F12)
    static let surface = ThemeColor(light: 0xFFFFFF, dark: 0x15181D)
    static let surfaceRaised = ThemeColor(light: 0xEEF0F4, dark: 0x1E2229)
    static let separator = ThemeColor(light: 0xE4EAF0, dark: 0x27303A)
    static let textPrimary = ThemeColor(light: 0x0E1A24, dark: 0xF2F5F8)
    static let textSecondary = ThemeColor(light: 0x5B6472, dark: 0x9AA3B2)
    /// Text on the accent colour. Dark in dark mode because the accent is a light blue there (contrast).
    static let textOnAccent = ThemeColor(light: 0xFFFFFF, dark: 0x0B0F12)
    /// Brand navy (from the design reference); a lighter teal in dark mode so it stays legible on dark surfaces.
    static let accent = ThemeColor(light: 0x102F43, dark: 0x5CD6B8)
    static let accentSoft = ThemeColor(light: 0xE3EDF2, dark: 0x143038)
    static let success = ThemeColor(light: 0x0E7C4A, dark: 0x3DD68C)
    static let successSoft = ThemeColor(light: 0xE2F5EC, dark: 0x12301F)
    static let warning = ThemeColor(light: 0x9A5B00, dark: 0xF5B84B)
    static let warningSoft = ThemeColor(light: 0xFFF1D6, dark: 0x362808)
    static let danger = ThemeColor(light: 0xC0262D, dark: 0xFF7A80)
    static let dangerSoft = ThemeColor(light: 0xFCE6E7, dark: 0x3A1517)
    static let neutralSoft = ThemeColor(light: 0xECEEF2, dark: 0x23272E)
}

enum KColor {
    static let background = Color(KPalette.background)
    static let surface = Color(KPalette.surface)
    static let surfaceRaised = Color(KPalette.surfaceRaised)
    static let separator = Color(KPalette.separator)

    static let textPrimary = Color(KPalette.textPrimary)
    static let textSecondary = Color(KPalette.textSecondary)
    /// Text on the accent colour. Dark in dark mode because the accent is a light blue there (contrast).
    static let textOnAccent = Color(KPalette.textOnAccent)

    /// Brand navy (from the design reference); a lighter teal in dark mode so it stays legible on dark surfaces.
    static let accent = Color(KPalette.accent)
    static let accentSoft = Color(KPalette.accentSoft)

    static let success = Color(KPalette.success)
    static let successSoft = Color(KPalette.successSoft)
    static let warning = Color(KPalette.warning)
    static let warningSoft = Color(KPalette.warningSoft)
    static let danger = Color(KPalette.danger)
    static let dangerSoft = Color(KPalette.dangerSoft)
    static let neutralSoft = Color(KPalette.neutralSoft)
}
// MARK: - Spacing, radius, typography

enum KSpacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let screenMargin: CGFloat = 20
}

enum KRadius {
    static let control: CGFloat = 14
    static let card: CGFloat = 20
}

extension Font {
    static let kLargeTitle = Font.system(.largeTitle, design: .default, weight: .bold)
    static let kTitle = Font.system(.title2, design: .default, weight: .semibold)
    static let kHeadline = Font.system(.headline, design: .default, weight: .semibold)
    static let kBody = Font.system(.body, design: .default)
    static let kCallout = Font.system(.callout, design: .default)
    static let kCaption = Font.system(.caption, design: .default, weight: .medium)
    /// Large currency figure. Monospaced digits keep amounts from jittering as they change.
    static func kAmount(_ style: Font.TextStyle = .largeTitle) -> Font {
        .system(style, design: .rounded, weight: .bold).monospacedDigit()
    }
}

// MARK: - Haptics

enum Haptics {
    static func success() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
    static func error() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        #endif
    }
    static func tap() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}
