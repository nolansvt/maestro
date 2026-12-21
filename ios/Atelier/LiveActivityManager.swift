import ActivityKit
import AtelierCore
import Foundation

/// Gère la Live Activity (Dynamic Island / écran verrouillé) lorsqu'une demande tourne.
enum LiveActivityManager {
    static func sync(projet: String, requests: [AgentRequest], resetDate: Date?) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let actives = requests.filter { $0.state == .enCours }
        let prPretes = requests.filter { $0.state == .prPrete }.count

        await Task.detached {
            guard let premiere = actives.first else {
                for activity in Activity<AtelierActivityAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
                return
            }

            let state = AtelierActivityAttributes.ContentState(
                titreTache: premiere.title,
                moteur: premiere.engine?.name ?? "Auto",
                enCours: actives.count,
                prPretes: prPretes,
                resetDate: resetDate
            )

            if let existing = Activity<AtelierActivityAttributes>.activities.first {
                await existing.update(ActivityContent(state: state, staleDate: Date().addingTimeInterval(600)))
            } else {
                let attrs = AtelierActivityAttributes(projet: projet)
                _ = try? Activity.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(600)),
                    pushType: nil
                )
            }
        }.value
    }
}
