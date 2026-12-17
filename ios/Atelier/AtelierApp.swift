import SwiftUI

@main
struct AtelierApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.action)
                .preferredColorScheme(model.apparence.colorScheme)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.onglet) {
            Tab("Projets", systemImage: "square.stack.3d.up", value: Onglet.projets) { ProjetsView() }
            Tab("Demande", systemImage: "square.and.pencil", value: Onglet.demande) { DemandeView() }
            Tab("Suivi", systemImage: "clock.arrow.trianglehead.counterclockwise.rotate.90", value: Onglet.suivi) { SuiviView() }
            Tab("Réglages", systemImage: "gearshape", value: Onglet.reglages) { ReglagesView() }
        }
    }
}

#Preview("Démo") {
    RootView()
        .environment(AppModel(demo: true))
        .tint(Theme.action)
}
