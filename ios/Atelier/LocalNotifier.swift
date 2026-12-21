import Foundation
import UserNotifications

/// Sans ce délégué, iOS masque l'alerte quand l'app est ouverte.
final class AffichageNotifications: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let partage = AffichageNotifications()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

/// Notifications locales quand une demande se termine.
enum LocalNotifier {
    static func demanderAutorisation() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func notifier(titre: String, corps: String) async {
        let content = UNMutableNotificationContent()
        content.title = titre
        content.body = corps
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        do { try await UNUserNotificationCenter.current().add(req) } catch {
            Journal.suivi.error("Notification refusée : \(error.localizedDescription)")
        }
    }
}
