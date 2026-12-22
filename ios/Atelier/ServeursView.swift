import MaestroSSH
import SwiftUI
import UIKit

/// Serveurs enregistrés : un appui ouvre le terminal.
struct ServeursView: View {
    @Environment(AppModel.self) private var model
    @State private var fiche: SSHServer?
    @State private var aSupprimer: SSHServer?

    /// Commandes de lecture seule proposées pour un nouveau serveur.
    private static let raccourcisDeBase = [
        SSHServer.Shortcut(name: "Charge et mémoire", command: "uptime && free -h"),
        SSHServer.Shortcut(name: "Place sur le disque", command: "df -h /"),
        SSHServer.Shortcut(name: "Services en échec", command: "systemctl --failed --no-pager"),
    ]

    var body: some View {
        Group {
            if model.serveurs.isEmpty {
                ContentUnavailableView {
                    Label("Aucun serveur", systemImage: "server.rack")
                } description: {
                    Text("Ajoute ton VPS pour ouvrir un terminal depuis l'iPhone.")
                } actions: {
                    Button("Ajouter un serveur", action: ajouter).buttonStyle(.borderedProminent)
                }
            } else {
                liste
            }
        }
        .navigationTitle("Serveurs")
        .navigationBarTitleDisplayMode(.inline)
        .background(Theme.fond)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: ajouter) { Image(systemName: "plus") }.accessibilityLabel("Ajouter un serveur")
            }
        }
        .sheet(item: $fiche) { FicheServeurView(serveur: $0) }
        .confirmationDialog("Supprimer ce serveur ?", isPresented: Binding(get: { aSupprimer != nil }, set: { if !$0 { aSupprimer = nil } }), titleVisibility: .visible, presenting: aSupprimer) { s in
            Button("Supprimer", role: .destructive) { model.supprimer(s) }
        } message: { s in
            Text("« \(s.title) » et son mot de passe seront effacés de l'iPhone. Rien ne change sur le serveur.")
        }
    }

    private var liste: some View {
        List {
            Section {
                ForEach(model.serveurs) { serveur in
                    NavigationLink { EcranTerminal(id: serveur.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(serveur.title).font(.body.weight(.semibold)).foregroundStyle(Theme.texte)
                            Text(serveur.address).font(.caption.monospaced()).foregroundStyle(Theme.texteDiscret)
                        }
                    }
                    .swipeActions {
                        Button("Supprimer") { aSupprimer = serveur }.tint(Theme.echec)
                        Button("Modifier") { fiche = serveur }.tint(Theme.action)
                    }
                    .contextMenu {
                        Button("Modifier", systemImage: "pencil") { fiche = serveur }
                        Button("Supprimer", systemImage: "trash", role: .destructive) { aSupprimer = serveur }
                    }
                }
            } footer: {
                Text("Touche un serveur pour ouvrir son terminal. Glisse vers la gauche pour le modifier.")
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
    }

    private func ajouter() { fiche = SSHServer(shortcuts: Self.raccourcisDeBase) }
}

/// Création ou modification d'un serveur.
struct FicheServeurView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var serveur: SSHServer
    @State private var motDePasse = ""
    @State private var clePublique = ""
    @State private var copiee = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Serveur") {
                    champ("Nom", "Mon VPS", $serveur.name, majuscules: true)
                    champ("Adresse", "vps.exemple.fr ou IP", $serveur.host)
                    LabeledContent("Port") {
                        TextField("22", text: port)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    champ("Utilisateur", "root", $serveur.user)
                }
                .listRowBackground(Theme.surface)

                Section {
                    Picker("Connexion", selection: $serveur.method) {
                        Text("Mot de passe").tag(SSHServer.Method.password)
                        Text("Clé de l'iPhone").tag(SSHServer.Method.key)
                    }
                    .pickerStyle(.segmented)
                    if serveur.method == .password {
                        SecureField("Mot de passe", text: $motDePasse)
                    } else {
                        Text(clePublique)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.texteDiscret)
                            .textSelection(.enabled)
                        Button {
                            UIPasteboard.general.string = clePublique
                            copiee = true
                        } label: {
                            Label(copiee ? "Clé publique copiée" : "Copier la clé publique", systemImage: copiee ? "checkmark" : "doc.on.doc")
                        }
                    }
                } footer: {
                    Text(serveur.method == .password
                        ? "Gardé dans le trousseau chiffré de l'iPhone."
                        : "Plus sûr qu'un mot de passe. Ajoute cette ligne au fichier ~/.ssh/authorized_keys du serveur. La partie privée ne quitte pas l'iPhone.")
                }
                .listRowBackground(Theme.surface)

                Section {
                    ForEach($serveur.shortcuts) { $raccourci in
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Nom", text: $raccourci.name).font(.subheadline.weight(.semibold))
                            TextField("Commande", text: $raccourci.command.shell, axis: .vertical)
                                .font(.caption.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .onDelete { serveur.shortcuts.remove(atOffsets: $0) }
                    Button("Ajouter un raccourci", systemImage: "plus") {
                        serveur.shortcuts.append(.init(name: "", command: ""))
                    }
                } header: {
                    Text("Raccourcis")
                } footer: {
                    Text("Lancés d'un appui depuis le terminal : mise à jour du site, journaux, redémarrage…")
                }
                .listRowBackground(Theme.surface)

                if let empreinte = serveur.fingerprint {
                    Section {
                        Text(empreinte).font(.caption.monospaced()).foregroundStyle(Theme.texteDiscret).textSelection(.enabled)
                        Button("Oublier cette empreinte", role: .destructive) { serveur.fingerprint = nil }
                    } header: {
                        Text("Identité du serveur")
                    } footer: {
                        Text("À oublier seulement si tu as réinstallé le serveur.")
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .navigationTitle(serveur.title.isEmpty ? "Nouveau serveur" : serveur.title)
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(Theme.fond)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: enregistrer).fontWeight(.semibold).disabled(!nettoye.isComplete)
                }
            }
        }
        .onAppear { motDePasse = model.motDePasse(serveur) }
        .task(id: serveur.method) { if serveur.method == .key { clePublique = model.cleSSH().authorizedKey } }
    }

    /// Lu à chaque touche : le pavé numérique n'a pas de « retour » pour valider.
    private var port: Binding<String> {
        Binding(
            get: { serveur.port == 0 ? "" : String(serveur.port) },
            set: { serveur.port = Int($0.filter(\.isNumber).prefix(5)) ?? 0 }
        )
    }

    private var nettoye: SSHServer {
        var s = serveur
        s.name = s.name.trimmingCharacters(in: .whitespacesAndNewlines)
        s.host = s.host.trimmingCharacters(in: .whitespacesAndNewlines)
        s.user = s.user.trimmingCharacters(in: .whitespacesAndNewlines)
        s.shortcuts = s.shortcuts.filter { !$0.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        // Une autre adresse est une autre machine : son identité est à vérifier de nouveau.
        if let ancien = model.serveurs.first(where: { $0.id == s.id }), (ancien.host, ancien.port) != (s.host, s.port) { s.fingerprint = nil }
        return s
    }

    private func enregistrer() {
        model.enregistrer(nettoye, motDePasse: motDePasse)
        dismiss()
    }

    private func champ(_ titre: String, _ exemple: String, _ texte: Binding<String>, majuscules: Bool = false) -> some View {
        LabeledContent(titre) {
            TextField(exemple, text: texte)
                .multilineTextAlignment(.trailing)
                .textInputAutocapitalization(majuscules ? .sentences : .never)
                .autocorrectionDisabled()
        }
    }
}
