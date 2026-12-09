import AtelierCore
import SwiftUI

struct SuiviView: View {
    @Environment(AppModel.self) private var model
    @State private var chargement = Chargement<[AgentRequest]>.enCours
    @State private var suite: AgentRequest?
    /// Change à chaque relance voulue (Réessayer, actualisation, suite envoyée) : relance le suivi.
    @State private var tour = 0

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasToken { SansJeton(pour: "suivre tes demandes") }
                else if model.projet == nil { SansProjet() }
                else { contenu }
            }
            .navigationTitle("Suivi")
            .background(Theme.fond)
            .safeAreaInset(edge: .top) {
                if let annonce = model.annonce {
                    Label(annonce, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.succes)
                        .padding(.horizontal, Theme.Espace.m).padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
            .animation(.easeOut(duration: 0.25), value: model.annonce)
        }
        .sheet(item: $suite, onDismiss: { tour += 1 }) { demande in SuiteView(demande: demande) }
        .task(id: Cle(projet: model.projet, tour: tour)) { await suivre() }
    }

    @ViewBuilder private var contenu: some View {
        switch chargement {
        case .enCours:
            ProgressView("Chargement des demandes…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .erreur(let e):
            ScrollView { ErreurView(erreur: e) { Button("Réessayer") { tour += 1 } }.padding() }
        case .pret(let demandes) where demandes.isEmpty:
            ContentUnavailableView {
                Label("Aucune demande", systemImage: "tray")
            } description: {
                Text("Les demandes que tu envoies pour \(model.projet ?? "ce projet") apparaissent ici.")
            } actions: {
                Button("Écrire une demande") { model.onglet = .demande }.buttonStyle(.borderedProminent)
            }
        case .pret(let demandes):
            List(demandes) { ligne($0).listRowBackground(Theme.surface) }
                .scrollContentBackground(.hidden)
                .refreshable {
                    await charger()
                    tour += 1
                }
        }
    }

    private func ligne(_ d: AgentRequest) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(d.title).font(.body.weight(.semibold)).foregroundStyle(Theme.texte)
                Spacer(minLength: Theme.Espace.s)
                Text("#\(d.number)").font(.subheadline).monospacedDigit().foregroundStyle(Theme.texteDiscret)
            }
            HStack(spacing: Theme.Espace.s) {
                BadgeEtat(etat: d.state)
                if let moteur = d.engine { BadgeMoteur(moteur: moteur) }
                Spacer(minLength: 0)
                if let projet = model.projet, let url = URL(string: "https://github.com/\(projet)/issues/\(d.number)") {
                    Link(destination: url) { Image(systemName: "safari") }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Voir l'issue sur GitHub")
                }
            }
            if d.prURL != nil || d.state != .enCours {
            HStack(spacing: Theme.Espace.s) {
                if let pr = d.prURL {
                    Link(destination: pr) { Text("Ouvrir la PR").lineLimit(1) }
                        .buttonStyle(.borderedProminent)
                        .fixedSize()
                }
                if d.state != .enCours {
                    Button("Continuer") { suite = d }.buttonStyle(.bordered).fixedSize()
                }
            }
            .controlSize(.large)
            }
        }
        .padding(.vertical, 6)
    }

    private struct Cle: Equatable { let projet: String?; let tour: Int }

    /// Charge les demandes ; une réponse arrivée après un changement de projet ou une annulation est ignorée.
    private func charger() async {
        guard let projet = model.projet else { return }
        do {
            let demandes = try await model.github.listRequests(projet)
            if !Task.isCancelled, model.projet == projet { chargement = .pret(demandes) }
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, model.projet == projet { chargement = .erreur(error) }
        }
    }

    /// Charge, puis actualise tant qu'une demande avance : toutes les 20 s, plus espacé après une erreur.
    private func suivre() async {
        if case .pret = chargement {} else { chargement = .enCours }
        await charger()
        var attente = 20.0
        while !Task.isCancelled {
            switch chargement {
            case .pret(let demandes) where !demandes.contains(where: \.state.avance): return
            case .erreur: attente = min(attente * 2, 300)
            default: attente = 20
            }
            try? await Task.sleep(for: .seconds(attente))
            if !Task.isCancelled, suite == nil { await charger() }
        }
    }
}

/// Feuille « Continuer » : la suite part en commentaire « /agent … ».
struct SuiteView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let demande: AgentRequest
    @State private var texte = ""
    @State private var occupe = false
    @State private var erreur: Error?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ce qu'il reste à faire", text: $texte, axis: .vertical)
                        .lineLimit(4...10)
                } header: {
                    Text(demande.title)
                } footer: {
                    Text("Repart de la branche principale et ouvre une nouvelle PR. Ajoute #claude, #agy ou #codex pour changer de moteur.")
                }
                if let erreur { Section { ErreurView(erreur: erreur) } }
            }
            .navigationTitle("Suite de #\(demande.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if occupe { ProgressView() } else {
                        Button("Envoyer") { occupe = true; Task { await envoyer() } }
                            .disabled(texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.error, trigger: erreur != nil) { _, nouveau in nouveau }
    }

    private func envoyer() async {
        guard let projet = model.projet else { return }
        occupe = true
        erreur = nil
        defer { occupe = false }
        do {
            try await model.github.comment(projet, number: demande.number, body: "/agent \(texte.trimmingCharacters(in: .whitespacesAndNewlines))")
            model.annoncer("Suite envoyée sur #\(demande.number)")
            dismiss()
        } catch {
            erreur = error
        }
    }
}
