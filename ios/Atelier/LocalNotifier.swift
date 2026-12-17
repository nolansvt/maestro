import Foundation
import UserNotifications

/// Notifications locales quand une tâche en cours passe à « PR prête » ou « Échec ».
enum LocalNotifier {
    static func demanderAutorisation() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func notifier(titre: String, corps: String) {
        let content = UNMutableNotificationContent()
        content.title = titre
        content.body = corps
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
