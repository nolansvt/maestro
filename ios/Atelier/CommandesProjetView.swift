import AtelierCore
import MaestroSSH
import SwiftUI

extension Binding<String> {
    /// Redresse au fil de la frappe les guillemets et tirets que le clavier d'iOS transforme.
    var shell: Binding<String> { Binding(get: { wrappedValue }, set: { wrappedValue = $0.shellPunctuation }) }
}

/// Commandes de serveur d'un projet : où elles tournent et ce qu'elles font.
struct CommandesProjetView: View {
    @Environment(AppModel.self) private var model
    let projet: String
    @State private var recherche = false
    @State private var message: String?
    @State private var lancement: Lancement?

    private var commandes: Binding<ProjectCommands> {
        Binding(get: { model.commandes[projet] ?? ProjectCommands() }, set: { model.commandes[projet] = $0 })
    }

    var body: some View {
        Form {
            Section {
                if model.serveurs.isEmpty {
                    NavigationLink("Ajouter ton VPS") { ServeursView() }
                } else {
                    Picker("Serveur", selection: commandes.server) {
                        Text("Aucun").tag(UUID?.none)
                        ForEach(model.serveurs) { Text($0.title).tag(UUID?.some($0.id)) }
                    }
                    TextField("Dossier, ex. /opt/monsite", text: commandes.folder.shell)
                        .font(.callout.monospaced())
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityLabel("Dossier du projet sur le serveur")
                }
            } header: {
                Text("Serveur")
            } footer: {
                Text("Les commandes partent de ce dossier. Laisse vide si elles s'y rendent elles-mêmes avec « cd ».")
            }
            .listRowBackground(Theme.surface)

            Section {
                ForEach(commandes.list) { $commande in
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Nom, ex. Mettre à jour", text: $commande.name).font(.subheadline.weight(.semibold))
                            TextField("Commande", text: $commande.command.shell, axis: .vertical)
                                .font(.caption.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        BoutonLancer(projet: projet, commande: commande, lancement: $lancement) {
                            Image(systemName: "play.circle.fill").font(.title2)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .onDelete { commandes.wrappedValue.list.remove(atOffsets: $0) }
                Button("Ajouter une commande", systemImage: "plus") {
                    commandes.wrappedValue.list.append(.init(name: "", command: ""))
                }
                Button { Task { await proposer() } } label: {
                    HStack {
                        Label("Proposer d'après le dépôt", systemImage: "text.magnifyingglass")
                        if recherche { Spacer(); ProgressView() }
                    }
                }
                .disabled(recherche)
            } header: {
                Text("Commandes")
            } footer: {
                Text(message ?? "Une ligne par étape : la première erreur arrête tout. N'y écris pas de mot de passe. Glisse vers la gauche pour supprimer.")
            }
            .listRowBackground(Theme.surface)
        }
        .navigationTitle("Commandes sur le VPS")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.fond)
        .fenetreCommande($lancement)
        .onAppear {
            if commandes.wrappedValue.server == nil, model.serveurs.count == 1 { commandes.wrappedValue.server = model.serveurs[0].id }
        }
    }

    private func proposer() async {
        recherche = true
        defer { recherche = false }
        do {
            let connues = Set(commandes.wrappedValue.list.map(\.command))
            let nouvelles = try await model.github.suggestedCommands(projet).filter { !connues.contains($0.command) }
            commandes.wrappedValue.list += nouvelles.map { .init(name: $0.name, command: $0.command) }
            message = nouvelles.isEmpty
                ? "Rien de nouveau trouvé dans le dépôt."
                : "Trouvé dans le dépôt. Relis avant de lancer : ces commandes agissent sur ton vrai serveur."
        } catch {
            message = error.localizedDescription
        }
    }
}

/// Demande confirmation, puis lance une commande du projet.
struct BoutonLancer<Contenu: View>: View {
    @Environment(AppModel.self) private var model
    let projet: String
    let commande: SSHServer.Shortcut
    @Binding var lancement: Lancement?
    @ViewBuilder let contenu: Contenu
    @State private var confirmer = false

    private var nom: String { commande.name.isEmpty ? "Commande" : commande.name }

    var body: some View {
        let serveur = model.serveurCommandes(projet)
        Button { confirmer = true } label: { contenu }
            .disabled(serveur == nil || commande.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("Lancer \(nom)")
            .confirmationDialog("\(nom) sur \(serveur?.title ?? "") ?", isPresented: $confirmer, titleVisibility: .visible) {
                Button("Lancer") {
                    guard let serveur, let commandes = model.commandes[projet] else { return }
                    lancement = Lancement(nom: nom, script: commandes.script(commande.command), serveur: serveur.id)
                }
            } message: {
                Text(commande.command)
            }
    }
}

/// Les commandes du projet, à portée de main dans le Suivi et après un merge. Rien si aucune n'est réglée.
struct CommandesCard: View {
    @Environment(AppModel.self) private var model
    let projet: String
    var onFin: () -> Void = {}
    @State private var lancement: Lancement?

    var body: some View {
        if let serveur = model.serveurCommandes(projet), let liste = model.commandes[projet]?.list.filter({ !$0.command.isEmpty }), !liste.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label(serveur.title, systemImage: "server.rack")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(liste) { commande in
                            BoutonLancer(projet: projet, commande: commande, lancement: $lancement) {
                                Label(commande.name.isEmpty ? commande.command : commande.name, systemImage: "play.fill")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .foregroundStyle(Theme.action)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 36)
                                    .background(Theme.action.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .carte(padding: 14)
            .fenetreCommande($lancement, onFin: onFin)
        }
    }
}

extension View {
    func fenetreCommande(_ lancement: Binding<Lancement?>, onFin: @escaping () -> Void = {}) -> some View {
        sheet(item: lancement, onDismiss: onFin) { l in
            NavigationStack { EcranTerminal(id: l.serveur, lancement: l) }
        }
    }
}
