#if DEBUG
import Foundation

/// Launch flags used by the UI tests (`KerkoUITests`). They only exist in Debug builds.
/// `-KERKO_UITEST` starts with an in-memory backend, a signed-in demo user and sample data;
/// add `-KERKO_UITEST_SIGNEDOUT` to start on the welcome screen instead.
enum UITestSupport {
    static var isActive: Bool { ProcessInfo.processInfo.arguments.contains("-KERKO_UITEST") }
    static var startsSignedOut: Bool { ProcessInfo.processInfo.arguments.contains("-KERKO_UITEST_SIGNEDOUT") }

    nonisolated(unsafe) private static var didPrepare = false

    static func prepare(_ environment: AppEnvironment) async {
        guard isActive, !startsSignedOut, !didPrepare, let backend = environment.localBackend else { return }
        didPrepare = true
        _ = try? await backend.signUp(displayName: "Arta Krasniqi", email: "arta@example.com", password: "uitest-password")
        await SampleData.seed(backend: backend, requester: "Arta Krasniqi")
        await SampleData.seedGroup(backend: backend)
    }
}
#endif
