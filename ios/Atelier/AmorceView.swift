import AtelierCore
import SwiftUI

/// Réglage de l'amorce automatique de la fenêtre de 5 h (Claude).
/// Tu choisis ton heure de pointe : Atelier amorce 5 h avant pour que le quota se réinitialise pile au milieu de ta grosse session.
struct AmorceView: View {
    @Environment(AppModel.self) private var model

    @State private var chargement = Chargement<Donnees>.enCours
    @State private var config = AmorceConfig()
    @State private var occupe = false
    @State private var amorcageEnCours = false
    @State private var erreur: Error?
    @State private var confirmerEnregistrement = false
    @State private var toast: String?
    @State private var succesCount = 0

    struct Donnees {
        let atelier: String
        let fichier: JSONFile
        var initial: AmorceConfig { AmorceConfig(from: fichier.data) }
    }

    private let joursLabels: [(id: Int, lettre: String, nom: String)] = [
        (1, "L", "Lundi"), (2, "M", "Mardi"), (3, "M", "Mercredi"),
        (4, "J", "Jeudi"), (5, "V", "Vendredi"), (6, "S", "Samedi"), (7, "D", "Dimanche"),
    ]

    var body: some View {
        Group {
            switch chargement {
            case .enCours:
                ProgressView("Chargement…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .erreur(let e):
                ScrollView {
                    ErreurView(erreur: e) { Button("Réessayer") { Task { await charger() } } }
                        .padding()
                }
            case .pret(let d):
                contenu(d)
            }
        }
        .background(Theme.fond)
        .navigationTitle("Amorce fenêtre 5 h")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .top) {
            if let toast {
                ToastConfirmation(texte: toast)
            }
        }
        .animation(.easeOut(duration: 0.22), value: toast)
        .sensoryFeedback(.success, trigger: succesCount)
        .task { await charger() }
    }

    private func contenu(_ d: Donnees) -> some View {
        let modifie = config != d.initial

        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Espace.m) {
                carteTimeline

                // Activation + Heure de pointe
                VStack(alignment: .leading, spacing: 14) {
                    Toggle(isOn: $config.active) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Amorce automatique")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.texte)
                            Text("Envoie un micro-prompt Claude 5 h avant.")
                                .font(.caption)
                                .foregroundStyle(Theme.texteDiscret)
                        }
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Heure de pointe")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.texte)
                            Text("Le quota se remettra à 100 % à cette heure.")
                                .font(.caption)
                                .foregroundStyle(Theme.texteDiscret)
                        }
                        Spacer()
                        DatePicker(
                            "Heure de pointe",
                            selection: bindingHeure,
                            displayedComponents: .hourAndMinute
                        )
                        .labelsHidden()
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Jours actifs")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.texte)

                        HStack(spacing: 8) {
                            ForEach(joursLabels, id: \.id) { jour in
                                let actif = config.jours.contains(jour.id)
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        if actif {
                                            if config.jours.count > 1 { config.jours.remove(jour.id) }
                                        } else {
                                            config.jours.insert(jour.id)
                                        }
                                    }
                                } label: {
                                    Text(jour.lettre)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(actif ? Theme.surAction : Theme.texteDiscret)
                                        .frame(maxWidth: .infinity, minHeight: 38)
                                        .background(actif ? Theme.actionFond : Theme.surfaceHaute, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(jour.nom)\(actif ? ", actif" : "")")
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "globe.europe.africa")
                            .font(.caption)
                            .foregroundStyle(Theme.texteDiscret)
                        Text("Fuseau : \(config.fuseau)")
                            .font(.caption)
                            .foregroundStyle(Theme.texteDiscret)
                    }
                }
                .carte()

                if let erreur {
                    ErreurView(erreur: erreur)
                }

                // Action manuelle immédiate
                VStack(alignment: .leading, spacing: 10) {
                    Text("Déclenchement manuel")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.texteDiscret)
                        .textCase(.uppercase)
                    Button {
                        Task { await amorcerMaintenant() }
                    } label: {
                        if amorcageEnCours {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Amorce en cours…")
                            }
                        } else {
                            Label("Amorcer la fenêtre maintenant", systemImage: "bolt.fill")
                        }
                    }
                    .buttonStyle(BoutonSecondaire())
                    .disabled(amorcageEnCours || occupe)

                    Text("Lance le workflow amorce.yml tout de suite pour démarrer une fenêtre Claude de 5 h dès maintenant.")
                        .font(.caption)
                        .foregroundStyle(Theme.texteDiscret)
                }
                .carte()
            }
            .padding(Theme.Espace.m)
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
        .confirmationDialog("Enregistrer le planning d'amorce ?", isPresented: $confirmerEnregistrement, titleVisibility: .visible) {
            Button("Enregistrer sur GitHub") { Task { await enregistrer(d) } }
        } message: {
            Text(
                config.active
                    ? "Amorce automatique à \(config.heureAmorceFormatee) pour un reset à \(config.heurePointeFormatee) (\(config.fuseau))."
                    : "L'amorce automatique sera désactivée dans \(d.atelier)/atelier.config.json."
            )
        }
    }

    /// Timeline visuelle : Amorce (H-5) → Reset à l'heure de pointe (H) → Fin 2ᵉ fenêtre (H+5).
    private var carteTimeline: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Découpage de ta session", systemImage: "clock.badge.checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)
                Spacer()
                Text(config.active ? "Active" : "En pause")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(config.active ? Theme.succes : Theme.texteDiscret)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background((config.active ? Theme.succes : Theme.texteDiscret).opacity(0.13), in: Capsule())
            }

            HStack(spacing: 0) {
                jalon(heure: config.heureAmorceFormatee, titre: "Amorce", icone: "bolt.fill", couleur: Theme.action)
                barreProgression(couleur: Theme.action)
                jalon(heure: config.heurePointeFormatee, titre: "Reset 100 %", icone: "flame.fill", couleur: Theme.succes)
                barreProgression(couleur: Theme.succes)
                jalon(heure: config.finDeuxiemeFenetreFormatee, titre: "Fin 2ᵉ", icone: "clock", couleur: Theme.texteDiscret)
            }

            Text("Ta grosse session autour de **\(config.creneauPointeExemple)** est coupée en deux : tu utilises la fin de la 1ʳᵉ fenêtre (\(config.heureAmorceFormatee)–\(config.heurePointeFormatee)), puis le quota repart à 100 % à **\(config.heurePointeFormatee)**.")
                .font(.footnote)
                .foregroundStyle(Theme.texteDiscret)
                .fixedSize(horizontal: false, vertical: true)
        }
        .carte()
    }

    private func jalon(heure: String, titre: String, icone: String, couleur: Color) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(couleur.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: icone)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(couleur)
            }
            Text(heure)
                .font(.subheadline.monospacedDigit().weight(.bold))
                .foregroundStyle(Theme.texte)
            Text(titre)
                .font(.caption2.weight(.medium))
                .foregroundStyle(Theme.texteDiscret)
                .lineLimit(1)
        }
        .frame(width: 72)
    }

    private func barreProgression(couleur: Color) -> some View {
        VStack(spacing: 3) {
            Capsule()
                .fill(couleur.opacity(0.35))
                .frame(height: 4)
            Text("5 h")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.texteDiscret)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 22)
    }

    private var bindingHeure: Binding<Date> {
        Binding(
            get: {
                let mins = config.minutesPointe
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = mins / 60
                comps.minute = mins % 60
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { nouvelleDate in
                let comps = Calendar.current.dateComponents([.hour, .minute], from: nouvelleDate)
                let h = comps.hour ?? 14
                // Arrondi au pas de 30 min pour correspondre au cron GitHub Actions
                let m = ((comps.minute ?? 0) / 30) * 30
                config.heurePointe = String(format: "%02d:%02d", h, m)
            }
        )
    }

    private func charger() async {
        do {
            let github = model.github
            let atelier = "\(try await github.me())/\(github.atelierRepo)"
            guard let fichier = try await github.readJSON(atelier, path: "atelier.config.json") else {
                throw GitHubError(message: "atelier.config.json introuvable dans \(atelier).", status: 404)
            }
            let d = Donnees(atelier: atelier, fichier: fichier)
            config = d.initial
            chargement = .pret(d)
        } catch {
            chargement = .erreur(error)
        }
    }

    private func enregistrer(_ d: Donnees) async {
        occupe = true
        erreur = nil
        defer { occupe = false }
        do {
            let updated = config.apply(to: d.fichier.data)
            try await model.github.writeJSON(d.atelier, path: "atelier.config.json", data: updated, sha: d.fichier.sha)
            succesCount += 1
            afficherToast("Planning d'amorce enregistré")
            await charger()
        } catch {
            self.erreur = error
        }
    }

    private func amorcerMaintenant() async {
        amorcageEnCours = true
        erreur = nil
        defer { amorcageEnCours = false }
        do {
            try await model.github.triggerAmorce()
            succesCount += 1
            afficherToast("Fenêtre de 5 h amorcée")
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
