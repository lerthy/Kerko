import Foundation

/// Runtime configuration. No secrets live here: only the public Supabase URL and the public **anon** key
/// (protected by Row Level Security). The service-role key must never be added to the app.
///
/// Resolution order: process environment (Xcode scheme) → optional bundled `SupabaseConfig.plist`.
/// With no Supabase values present the app runs on the local demo backend.
struct AppConfiguration: Sendable {
    var supabaseURL: URL?
    var supabaseAnonKey: String?
    var publicBaseURL: URL

    static let placeholderPublicBaseURL = URL(string: "https://pay.kerko.example")!

    var backendMode: BackendMode {
        supabaseURL != nil && !(supabaseAnonKey ?? "").isEmpty ? .supabase : .local
    }

    static func load(bundle: Bundle = .main, environment: [String: String] = ProcessInfo.processInfo.environment) -> AppConfiguration {
        var values: [String: String] = [:]
        if let url = bundle.url(forResource: "SupabaseConfig", withExtension: "plist"),
           let dict = NSDictionary(contentsOf: url) as? [String: String] {
            values = dict
        }
        func value(_ key: String) -> String? {
            let v = environment[key] ?? values[key]
            return (v?.isEmpty ?? true) ? nil : v
        }
        return AppConfiguration(
            supabaseURL: value("SUPABASE_URL").flatMap(URL.init(string:)),
            supabaseAnonKey: value("SUPABASE_ANON_KEY"),
            publicBaseURL: value("KERKO_PUBLIC_BASE_URL").flatMap(URL.init(string:)) ?? placeholderPublicBaseURL
        )
    }
}
