import Foundation
import Observation

/// The language the user picked inside the app. "System" follows the phone's language.
nonisolated enum LanguageChoice: String, CaseIterable, Identifiable, Sendable {
    case system, en, sq
    var id: String { rawValue }

    /// Languages are shown in their own name so people can always find theirs.
    var endonym: String? {
        switch self {
        case .system: nil
        case .en: "English"
        case .sq: "Shqip"
        }
    }

    /// Short code for compact menus.
    var shortCode: String? {
        switch self {
        case .system: nil
        case .en: "EN"
        case .sq: "SQ"
        }
    }
}

/// Process-wide language used by non-view code (error messages, status names, history sentences).
/// Views get the same language through the SwiftUI `locale` environment (see `LanguageStore`).
nonisolated enum AppLanguage {
    nonisolated(unsafe) static private(set) var choice: LanguageChoice = .system
    nonisolated(unsafe) static private(set) var bundle: Bundle = .main
    nonisolated(unsafe) static private(set) var locale: Locale = .autoupdatingCurrent

    static let supported = ["en", "sq"]

    static func apply(_ choice: LanguageChoice) {
        self.choice = choice
        let code: String
        switch choice {
        case .system:
            code = Bundle.main.preferredLocalizations.first(where: { supported.contains($0) }) ?? "en"
            locale = .autoupdatingCurrent
        case .en, .sq:
            code = choice.rawValue
            locale = Locale(identifier: choice == .sq ? "sq_XK" : "en_XK")
        }
        // Each language lives in its own `<code>.lproj` folder inside the app bundle.
        if let path = Bundle.main.path(forResource: code, ofType: "lproj"), let b = Bundle(path: path) { bundle = b } else { bundle = .main }
    }
}

/// Localizes a string in the in-app language. Use this instead of `String(localized:)` everywhere outside SwiftUI
/// views so the in-app language switch also reaches error messages, statuses and history sentences.
nonisolated func loc(_ value: String.LocalizationValue) -> String {
    String(localized: value, bundle: AppLanguage.bundle, locale: AppLanguage.locale)
}

/// Holds the user's choice (saved on this device) and tells SwiftUI to re-render when it changes.
@Observable
final class LanguageStore {
    private static let key = "kerko.language"
    private let defaults: UserDefaults

    var choice: LanguageChoice {
        didSet {
            defaults.set(choice.rawValue, forKey: Self.key)
            AppLanguage.apply(choice)
        }
    }

    /// Reading `choice` here makes SwiftUI re-read the locale whenever the user switches language.
    var locale: Locale {
        _ = choice
        return AppLanguage.locale
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        #if DEBUG
        if UITestSupport.isActive { defaults.removeObject(forKey: Self.key) }   // tests start from a clean slate
        #endif
        // An explicit in-app choice wins over the phone's language; "system" follows the phone.
        let saved = defaults.string(forKey: Self.key).flatMap(LanguageChoice.init(rawValue:)) ?? .system
        self.choice = saved
        AppLanguage.apply(saved)
    }
}

nonisolated extension Date {
    func kFormatted(date: Date.FormatStyle.DateStyle = .omitted, time: Date.FormatStyle.TimeStyle = .omitted) -> String {
        formatted(Date.FormatStyle(date: date, time: time).locale(AppLanguage.locale))
    }

    func kRelative() -> String {
        formatted(.relative(presentation: .named).locale(AppLanguage.locale))
    }

    func kDayMonth() -> String {
        formatted(.dateTime.day().month(.abbreviated).locale(AppLanguage.locale))
    }
}
