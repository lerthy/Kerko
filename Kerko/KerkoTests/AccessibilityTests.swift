import Foundation
import Testing
@testable import Kerko

/// WCAG 2.x contrast ratios for every foreground/background pairing the interface actually uses, in light and dark mode.
/// Text needs at least 4.5:1 (AA for normal text).
struct ColourContrastTests {
    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ v: UInt32) -> Double {
            let c = Double(v) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel((hex >> 16) & 0xFF) + 0.7152 * channel((hex >> 8) & 0xFF) + 0.0722 * channel(hex & 0xFF)
    }

    static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    private typealias Pair = (name: String, fg: ThemeColor, bg: ThemeColor)

    private let pairs: [Pair] = [
        ("primary text / background", KPalette.textPrimary, KPalette.background),
        ("primary text / card", KPalette.textPrimary, KPalette.surface),
        ("primary text / raised", KPalette.textPrimary, KPalette.surfaceRaised),
        ("primary text / accent tint", KPalette.textPrimary, KPalette.accentSoft),
        ("secondary text / background", KPalette.textSecondary, KPalette.background),
        ("secondary text / card", KPalette.textSecondary, KPalette.surface),
        ("secondary text / raised", KPalette.textSecondary, KPalette.surfaceRaised),
        ("secondary text / neutral chip", KPalette.textSecondary, KPalette.neutralSoft),
        ("text on accent button", KPalette.textOnAccent, KPalette.accent),
        ("accent text / background", KPalette.accent, KPalette.background),
        ("accent text / card", KPalette.accent, KPalette.surface),
        ("accent text / accent tint (secondary button, 'created' chip)", KPalette.accent, KPalette.accentSoft),
        ("success / background", KPalette.success, KPalette.background),
        ("success / card", KPalette.success, KPalette.surface),
        ("success / success tint ('paid' chip)", KPalette.success, KPalette.successSoft),
        ("warning / warning tint (simulation banner, 'pending')", KPalette.warning, KPalette.warningSoft),
        ("warning / card", KPalette.warning, KPalette.surface),
        ("danger / background", KPalette.danger, KPalette.background),
        ("danger / card", KPalette.danger, KPalette.surface),
        ("danger / danger tint (errors, 'failed' chip)", KPalette.danger, KPalette.dangerSoft),
    ]

    @Test(arguments: [false, true])
    func everyTextPairingMeetsAA(dark: Bool) {
        for pair in pairs {
            let r = Self.ratio(pair.fg.hex(dark: dark), pair.bg.hex(dark: dark))
            #expect(r >= 4.5, "\(dark ? "dark" : "light"): \(pair.name) is only \(String(format: "%.2f", r)):1")
        }
    }

    @Test func ratioMathMatchesKnownValues() {
        #expect(abs(Self.ratio(0x000000, 0xFFFFFF) - 21) < 0.001)
        #expect(abs(Self.ratio(0x777777, 0xFFFFFF) - 4.48) < 0.02)    // the well-known "just fails AA" grey
    }
}
