import AtelierCore
import SwiftUI

/// Alertes envoyées par GitHub dès la fin d'une demande, reçues par l'app gratuite ntfy.
struct NotificationsImmediatesView: View {
    @Environment(AppModel.self) private var model
    @State private var enCours = false
    @State private var copie = false
    @State private var message: String?
    @State private var erreur: Error?

    private var actives: Bool { !model.sujetNtfy.isEmpty }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { actives }, set: { actif in
                    agir(actif ? "Tes projets préviendront ntfy." : "Tes projets ne préviennent plus ntfy.") {
                        if actif { try await model.activerNtfy() } else { try await model.couperNtfy() }
                    }
                })) {
                    HStack {
                        Label("Activer", systemImage: "bolt.badge.clock")
                        if enCours { Spacer(); ProgressView() }
                    }
                }
                .disabled(enCours)
                if let erreur { ErreurView(erreur: erreur) }
            } footer: {
                Text("GitHub prévient ton iPhone dès qu'une demande se termine, même app fermée. Le message passe par le service ntfy.sh : il contient le nom du projet, le numéro de la demande et l'IA, jamais son texte.")
            }
            .listRowBackground(Theme.surface)

            if actives { reception }
        }
        .navigationTitle("Notifications immédiates")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Theme.fond)
    }

    private var reception: some View {
        Section {
            Link(destination: Ntfy.appStore) { Label("1. Installer l'app ntfy", systemImage: "arrow.down.app") }
            Button {
                UIPasteboard.general.string = model.sujetNtfy
                copie = true
            } label: {
                Label(copie ? "Sujet copié" : "2. Copier ton sujet", systemImage: copie ? "checkmark" : "doc.on.doc")
            }
            Button { agir("Envoyé. L'alerte arrive en quelques secondes si tu es abonné au sujet.") { try await model.essayerNtfy() } } label: {
                Label("3. Envoyer un essai", systemImage: "paperplane")
            }
            .disabled(enCours)
        } header: {
            Text("Sur ton iPhone")
        } footer: {
            Text(message ?? "Dans ntfy, touche +, colle le sujet et abonne-toi. Garde ce sujet pour toi : il suffit à lire tes alertes.")
        }
        .listRowBackground(Theme.surface)
    }

    private func agir(_ reussite: String, _ action: @escaping () async throws -> Void) {
        enCours = true
        erreur = nil
        message = nil
        Task {
            defer { enCours = false }
            do {
                try await action()
                message = reussite
                AccessibilityNotification.Announcement(reussite).post()
            } catch {
                erreur = error
            }
        }
    }
}
