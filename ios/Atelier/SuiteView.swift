import AtelierCore
import SwiftUI

/// Feuille « Continuer » : la suite part en commentaire « /agent … » avec choix visuel du moteur.
struct SuiteView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let demande: AgentRequest
    @State private var texte = ""
    @State private var moteur = ChoixMoteur.auto
    @State private var occupe = false
    @State private var erreur: Error?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Espace.m) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(demande.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.texte)
                        TextField("Ce qu'il reste à faire…", text: $texte, axis: .vertical)
                            .lineLimit(4...10)
                            .padding(12)
                            .background(Theme.fond, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.trait))
                    }
                    .carte()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Moteur pour cette suite")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.texteDiscret)
                            .textCase(.uppercase)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(ChoixMoteur.allCases) { choix in
                                    let actif = moteur == choix
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.15)) { moteur = choix }
                                    } label: {
                                        Label(choix.nom, systemImage: choix.icone)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(actif ? Theme.surAction : Theme.texte)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(actif ? choix.couleur : Theme.surfaceHaute, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Text(destination)
                            .font(.footnote)
                            .foregroundStyle(Theme.texteDiscret)
                    }
                    .carte()

                    if let erreur { ErreurView(erreur: erreur) }
                }
                .padding(Theme.Espace.m)
            }
            .background(Theme.fond)
            .navigationTitle("Suite de #\(demande.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if occupe {
                        ProgressView()
                    } else {
                        Button("Envoyer") { occupe = true; Task { await envoyer() } }
                            .fontWeight(.semibold)
                            .disabled(texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.error, trigger: erreur != nil) { _, nouveau in nouveau }
    }

    private var destination: String {
        if demande.isPullOpen, let pr = demande.prNumber {
            return "Complète la PR #\(pr) : le travail s'ajoute à celui déjà fait."
        }
        return "Repart de la branche principale et ouvre une nouvelle PR."
    }

    private func envoyer() async {
        guard let projet = model.projet else { return }
        occupe = true
        erreur = nil
        defer { occupe = false }
        let propre = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        let tag = moteur == .auto ? "" : " #\(moteur.rawValue)"
        do {
            try await model.github.comment(projet, number: demande.number, body: "/agent \(propre)\(tag)")
            model.derniereSuite = Date()
            model.annoncer("Suite envoyée sur #\(demande.number)")
            dismiss()
        } catch {
            erreur = error
        }
    }
}
