import SwiftUI
import UserNotifications

@main
struct AtelierApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    init() { UNUserNotificationCenter.current().delegate = AffichageNotifications.partage }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.action)
                .preferredColorScheme(model.apparence.colorScheme)
        }
        .onChange(of: phase) { _, nouvelle in
            if nouvelle == .background { model.planifierVerification() }
        }
        .backgroundTask(.appRefresh(AppModel.tacheDeFond)) { [model] in
            await model.verifierEnFond()
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    @Environment(\.scenePhase) private var phase

    private struct Rythme: Equatable { let ouverte: Bool; let minutes: Int; let connecte: Bool }

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.onglet) {
            Tab("Projets", systemImage: "square.stack.3d.up", value: Onglet.projets) { ProjetsView() }
            Tab("Demande", systemImage: "square.and.pencil", value: Onglet.demande) { DemandeView() }
            Tab("Suivi", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90", value: Onglet.suivi) { SuiviView() }
            Tab("Réglages", systemImage: "gearshape", value: Onglet.reglages) { ReglagesView() }
        }
        .task(id: Rythme(ouverte: phase == .active, minutes: model.frequenceReleve, connecte: model.hasToken)) {
            if phase == .active { await model.suivreUtilisation() }
        }
    }
}

#Preview("Démo") {
    RootView()
        .environment(AppModel(demo: true))
        .tint(Theme.action)
}
