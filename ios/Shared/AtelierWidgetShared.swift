import ActivityKit
import Foundation
import WidgetKit

/// Attributs partagés de la Live Activity (Dynamic Island & écran verrouillé).
struct AtelierActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var titreTache: String
        var moteur: String
        var enCours: Int
        var prPretes: Int
        var resetDate: Date?
    }

    var projet: String
}

/// Instantané partagé entre l'app et le widget d'écran d'accueil.
struct WidgetSnapshot: Codable, Equatable {
    var projet: String
    var enCours: Int
    var prPretes: Int
    var resetDate: Date?
    var maj: Date
}

enum WidgetSnapshotStore {
    static let suiteName = "group.com.nolansvt.atelier"
    private static let key = "atelier.widget.snapshot"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: suiteName) ?? .standard
    }

    static func save(projet: String, enCours: Int, prPretes: Int, resetDate: Date?) {
        let snap = WidgetSnapshot(projet: projet, enCours: enCours, prPretes: prPretes, resetDate: resetDate, maj: Date())
        if let data = try? JSONEncoder().encode(snap) {
            defaults.set(data, forKey: key)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    static func load() -> WidgetSnapshot {
        if let data = defaults.data(forKey: key),
           let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) {
            return snap
        }
        return WidgetSnapshot(projet: "site-perso", enCours: 1, prPretes: 1, resetDate: Date().addingTimeInterval(3600 * 2.5), maj: Date())
    }
}
