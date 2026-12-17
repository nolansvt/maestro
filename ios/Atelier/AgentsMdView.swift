import AtelierCore
import SwiftUI

/// Éditeur de `AGENTS.md` pour le projet actif : conventions, architecture et journal lus par les agents.
struct AgentsMdView: View {
    @Environment(AppModel.self) private var model
    let projet: String

    @State private var chargement = Chargement<Donnees>.enCours
    @State private var contenu = ""
    @State private var occupe = false
    @State private var erreur: Error?
    @State private var confirmerEnregistrement = false
    @State private var toast: String?
    @State private var succesCount = 0

    struct Donnees {
        let initial: String
        let sha: String?
    }

    private static let modeleInitial = """
    # Instructions pour les agents (AGENTS.md)

    ## Conventions
    - Écrire les textes visibles par l'utilisateur en français.
    - Faire des modifications ciblées et vérifiées par des tests.

    ## Architecture
    - Décris ici les dossiers clés et les règles à respecter.

    ## Journal
    """

    private let sectionsRapides = ["## Conventions", "## Architecture", "## Tests", "## Journal"]

    var body: some View {
        Group {
            switch chargement {
            case .enCours:
                ProgressView("Chargement de AGENTS.md…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .erreur(let e):
                ScrollView {
                    ErreurView(erreur: e) { Button("Réessayer") { Task { await charger() } } }
                        .padding()
                }
            case .pret(let d):
                editeur(d)
            }
        }
        .background(Theme.fond)
        .navigationTitle("AGENTS.md")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            if let toast { ToastConfirmation(texte: toast) }
        }
        .animation(.easeOut(duration: 0.22), value: toast)
        .sensoryFeedback(.success, trigger: succesCount)
        .task { await charger() }
    }

    private func editeur(_ d: Donnees) -> some View {
        let modifie = contenu != d.initial || d.sha == nil
        return VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text(projet.partiesDepot.nom)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.action)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.action.opacity(0.12), in: Capsule())

                    ForEach(sectionsRapides, id: \.self) { sec in
                        Button {
                            if !contenu.hasSuffix("\n") && !contenu.isEmpty { contenu += "\n" }
                            contenu += "\n\(sec)\n- "
                        } label: {
                            Text(sec)
                                .font(.caption.monospaced().weight(.medium))
                                .foregroundStyle(Theme.texte)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Theme.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.trait, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.Espace.m)
                .padding(.vertical, 10)
            }

            if let erreur {
                ErreurView(erreur: erreur)
                    .padding(.horizontal, Theme.Espace.m)
                    .padding(.bottom, 8)
            }

            TextEditor(text: $contenu)
                .font(.system(.callout, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
                .padding(.horizontal, Theme.Espace.m)
                .padding(.bottom, Theme.Espace.m)
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if occupe {
                    ProgressView()
                } else {
                    Button("Enregistrer") { confirmerEnregistrement = true }
                        .fontWeight(.semibold)
                        .disabled(!modifie)
                }
            }
        }
        .confirmationDialog("Enregistrer AGENTS.md ?", isPresented: $confirmerEnregistrement, titleVisibility: .visible) {
            Button("Enregistrer sur GitHub") { Task { await enregistrer(d) } }
        } message: {
            Text("Un commit sera créé sur \(projet) pour mettre à jour les instructions lues par Antigravity, Claude et Codex.")
        }
    }

    private func charger() async {
        do {
            if let file = try await model.github.readTextFileWithSHA(projet, path: "AGENTS.md") {
                contenu = file.content
                chargement = .pret(Donnees(initial: file.content, sha: file.sha))
            } else {
                contenu = Self.modeleInitial
                chargement = .pret(Donnees(initial: "", sha: nil))
            }
        } catch {
            chargement = .erreur(error)
        }
    }

    private func enregistrer(_ d: Donnees) async {
        occupe = true
        erreur = nil
        defer { occupe = false }
        do {
            try await model.github.writeTextFile(
                projet,
                path: "AGENTS.md",
                content: contenu,
                message: "docs: met à jour AGENTS.md depuis Atelier",
                sha: d.sha
            )
            succesCount += 1
            afficherToast("AGENTS.md enregistré sur GitHub")
            await charger()
        } catch {
            self.erreur = error
        }
    }

    private func afficherToast(_ message: String) {
        toast = message
        AccessibilityNotification.Announcement(message).post()
        Task {
            try? await Task.sleep(for: .seconds(3.0))
            if toast == message { toast = nil }
        }
    }
}
