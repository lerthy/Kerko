import Foundation
import UserNotifications

/// Local notifications only: they fire when the app itself notices a change (it polls while open).
/// There is no push, so nothing arrives while the app is fully closed.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    /// Call once at launch so alerts also show as banners while the app is open on another tab.
    func install() { UNUserNotificationCenter.current().delegate = self }

    func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    func post(title: String, body: String, id: UUID) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // Same id twice replaces instead of stacking.
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
