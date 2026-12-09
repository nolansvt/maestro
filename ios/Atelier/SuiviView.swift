import AtelierCore
import SwiftUI

struct SuiviView: View {
    @Environment(AppModel.self) private var model
    @State private var chargement = Chargement<[AgentRequest]>.enCours
    @State private var suite: AgentRequest?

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
        .sheet(item: $suite) { demande in SuiteView(demande: demande) }
        .task(id: model.projet) { await suivre() }
    }

    @ViewBuilder private var contenu: some View {
        switch chargement {
        case .enCours:
            ProgressView("Chargement des demandes…").frame(maxWidth: .infinity, maxHeight: .infinity)
        case .erreur(let e):
            ScrollView { ErreurView(erreur: e) { Button("Réessayer") { Task { await charger() } } }.padding() }
        case .pret(let demandes) where demandes.isEmpty:
            ContentUnavailableView {
                Label("Aucune demande", systemImage: "tray")
            } description: {
                Text("Les demandes que tu envoies pour \(model.projet ?? "ce projet") apparaissent ici.")
            } actions: {
                Button("Écrire une demande") { model.onglet = .demande }.buttonStyle(.borderedProminent)
            }
        case .pret(let demandes):
            List(demandes) { ligne($0) }
                .refreshable { await charger() }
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
            }
            HStack(spacing: Theme.Espace.s) {
                if let pr = d.prURL {
                    Link(destination: pr) { Label("Ouvrir la PR", systemImage: "arrow.triangle.pull") }
                        .buttonStyle(.borderedProminent)
                }
                if d.state != .enCours {
                    Button("Continuer") { suite = d }.buttonStyle(.bordered)
                }
                Spacer()
                if let projet = model.projet, let url = URL(string: "https://github.com/\(projet)/issues/\(d.number)") {
                    Link(destination: url) { Image(systemName: "safari") }
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Voir l'issue sur GitHub")
                }
            }
            .controlSize(.regular)
        }
        .padding(.vertical, 6)
    }

    private func charger() async {
        guard let projet = model.projet else { return }
        do { chargement = .pret(try await model.github.listRequests(projet)) } catch { chargement = .erreur(error) }
    }

    /// Charge, puis actualise toutes les 20 s tant qu'une demande avance.
    private func suivre() async {
        chargement = .enCours
        await charger()
        while !Task.isCancelled {
            guard case .pret(let demandes) = chargement, demandes.contains(where: { $0.state == .enCours || $0.state == .enAttente }) else { return }
            try? await Task.sleep(for: .seconds(20))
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
                    Text("Repart de la branche principale et ouvre une nouvelle PR. Ajoute #claude ou #agy pour changer de moteur.")
                }
                if let erreur { Section { ErreurView(erreur: erreur) } }
            }
            .navigationTitle("Suite de #\(demande.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if occupe { ProgressView() } else {
                        Button("Envoyer") { Task { await envoyer() } }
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
