import MaestroSSH
import SwiftUI
import UIKit

/// Une commande de projet à lancer sur un serveur.
struct Lancement: Identifiable {
    let id = UUID()
    let nom: String
    let script: String
    let serveur: UUID
}

/// Terminal d'un serveur, avec ses raccourcis, ou déroulé d'une seule commande avec son résultat.
struct EcranTerminal: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let id: UUID
    var lancement: Lancement?
    @State private var etat = Etat.connexion
    @State private var essai = 0
    @State private var empreinte: String?
    @State private var fin: Fin?
    @State private var confirmerArret = false
    /// Identité confirmée pour cet écran, jusqu'à ce que l'app passe en arrière-plan.
    @State private var deverrouille = false

    private enum Etat { case connexion, ouvert(SSHSession), ferme(Error?) }
    /// nil : la connexion a été coupée avant la fin de la commande.
    private struct Fin { let code: Int? }

    private var enCours: Bool { if case .ouvert = etat { fin == nil } else { false } }

    private var serveur: SSHServer? { model.serveurs.first { $0.id == id } }

    var body: some View {
        Group {
            switch etat {
            case .connexion:
                ProgressView("Connexion à \(serveur?.title ?? "")…").frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ouvert(let session):
                SSHTerminal(session: session, keyboard: lancement == nil) {
                    if lancement == nil { etat = .ferme(nil) } else { fin = Fin(code: session.exitStatus) }
                }
                .padding(.horizontal, 6)
                .safeAreaInset(edge: .bottom) { if lancement != nil { resultat } }
                .background(Color(red: 0.043, green: 0.059, blue: 0.09))
            case .ferme(let erreur):
                ContentUnavailableView {
                    Label(erreur == nil ? "Connexion terminée" : "Connexion impossible", systemImage: erreur == nil ? "powerplug" : "exclamationmark.triangle")
                } description: {
                    Text(erreur?.localizedDescription ?? "Le serveur a fermé le terminal, ou l'app est restée trop longtemps en arrière-plan.")
                } actions: {
                    Button("Se reconnecter") { essai += 1 }.buttonStyle(.borderedProminent)
                }
            }
        }
        .background(Theme.fond)
        .navigationTitle(lancement?.nom ?? serveur?.title ?? "Terminal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            if lancement != nil {
                ToolbarItem(placement: .cancellationAction) {
                    if enCours { Button("Arrêter", role: .destructive) { confirmerArret = true } } else { Button("Fermer") { dismiss() } }
                }
            } else if case .ouvert(let session) = etat {
                ToolbarItem(placement: .primaryAction) { raccourcis(session) }
            }
        }
        .task(id: essai) { await connecter() }
        .onDisappear { fermer() }
        .onChange(of: phase) { _, nouvelle in if nouvelle == .background { deverrouille = false } }
        .interactiveDismissDisabled(enCours)
        // Un écran éteint coupe la connexion, et la commande avec elle.
        .onChange(of: enCours) { _, active in UIApplication.shared.isIdleTimerDisabled = active && lancement != nil }
        .sensoryFeedback(trigger: fin?.code) { _, code in code.map { $0 == 0 ? .success : .error } }
        .confirmationDialog("Arrêter la commande ?", isPresented: $confirmerArret, titleVisibility: .visible) {
            Button("Arrêter", role: .destructive) { dismiss() }
        } message: {
            Text("Elle sera interrompue en plein travail : le site peut rester à moitié mis à jour.")
        }
        .alert("Première connexion", isPresented: Binding(get: { empreinte != nil }, set: { if !$0 { empreinte = nil } }), presenting: empreinte) { valeur in
            Button("Faire confiance") { accepter(valeur) }
            Button("Annuler", role: .cancel) {}
        } message: { valeur in
            Text("Empreinte du serveur :\n\(valeur)\n\nPour la vérifier, lance « ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub » sur le serveur.")
        }
    }

    private var resultat: some View {
        HStack(spacing: 10) {
            switch fin?.code {
            case nil where fin == nil:
                ProgressView()
                Text("En cours…").foregroundStyle(Theme.texteDiscret)
            case nil:
                Image(systemName: "bolt.horizontal.circle.fill").foregroundStyle(Theme.echec).accessibilityHidden(true)
                Text("Connexion coupée avant la fin. Vérifie l'état du site avant de relancer.")
            case 0:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.succes).accessibilityHidden(true)
                Text("Terminé")
            case let code?:
                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.echec).accessibilityHidden(true)
                Text("Échec (code \(code)). Les étapes suivantes n'ont pas été lancées.")
            }
            Spacer(minLength: 4)
            if fin != nil { Button("Relancer") { essai += 1 }.fontWeight(.semibold) }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.texte)
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
        .padding(10)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func raccourcis(_ session: SSHSession) -> some View {
        if let liste = serveur?.shortcuts, !liste.isEmpty {
            Menu {
                ForEach(liste) { r in
                    Button(r.name.isEmpty ? r.command : r.name) { session.send(Array((r.command + "\n").utf8)) }
                }
            } label: {
                Label("Raccourcis", systemImage: "bolt.fill")
            }
        }
    }

    private func connecter() async {
        guard let serveur else { return }
        fermer()
        fin = nil
        etat = .connexion
        do {
            if !deverrouille {
                try await Verrou.ouvrir("Accéder à \(serveur.title)")
                deverrouille = true
            }
            let identifiant: SSHCredential = serveur.method == .password ? .password(model.motDePasse(serveur)) : .key(model.cleSSH())
            let session = try await SSHSession.open(serveur, credential: identifiant, command: lancement?.script, columns: 80, rows: 24)
            // L'écran a été quitté pendant la connexion.
            if Task.isCancelled { session.close() } else { etat = .ouvert(session) }
        } catch {
            guard !Task.isCancelled else { return }
            etat = .ferme(error)
            if case SSHError.unknownHost(let valeur) = error { empreinte = valeur }
        }
    }

    private func accepter(_ valeur: String) {
        guard var s = serveur else { return }
        s.fingerprint = valeur
        model.enregistrer(s, motDePasse: model.motDePasse(s))
        essai += 1
    }

    private func fermer() {
        if case .ouvert(let session) = etat { session.close() }
        if lancement != nil { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
