import AtelierCore
import BackgroundTasks
import Foundation

/// Utilisation des IA et surveillance des demandes, au premier plan comme en fond.
extension AppModel {
    nonisolated static let tacheDeFond = "com.nolansvt.atelier.suivi"
    /// Délai minimal demandé à iOS, qui choisit lui-même le moment réel.
    private static let delaiDeFond: TimeInterval = 15 * 60
    private static let attenteReleve = 8
    private static let essaisReleve = 25
    private static let attenteActivation = 5
    private static let essaisActivation = 48

    // MARK: Activation

    /// Active un projet et attend qu'il le soit vraiment, pour le faire passer aussitôt dans les projets actifs.
    func activer(_ fullName: String) async {
        activations[fullName] = .enCours
        do {
            let precedente = try await github.activate(fullName)
            for _ in 0..<Self.essaisActivation {
                try await Task.sleep(for: .seconds(demo ? 1 : Self.attenteActivation))
                // Une coupure passagère ne fait pas échouer l'activation, qui continue sur GitHub.
                switch try? await github.activationStatus(fullName, after: precedente) {
                case .active:
                    repos = repos.map { $0.fullName == fullName ? Repo(fullName: fullName, active: true) : $0 }
                    activations[fullName] = nil
                    if projet == nil { projet = fullName }
                    annoncer("\(fullName.partiesDepot.nom) est actif")
                    return
                case .failed:
                    throw GitHubError(message: "L'activation a échoué. Son journal est sur GitHub, dans l'onglet Actions du dépôt \(atelierRepo).", status: 0)
                default: continue
                }
            }
            throw GitHubError(message: "L'activation prend plus de temps que prévu. Tire la liste vers le bas pour vérifier.", status: 0)
        } catch {
            activations[fullName] = .erreur(error)
        }
    }

    // MARK: Utilisation

    func chargerUtilisation() async {
        await chargerReposSiBesoin()
        let actifs = reposActifs.map(\.fullName)
        let projets = actifs.isEmpty ? [projet].compactMap { $0 } : actifs
        // Un relevé manqué garde le précédent à l'écran : la carte en affiche l'heure.
        if let lus = try? await github.listUsage(projects: projets), !Task.isCancelled { releves = lus }
        utilisationLue = true
    }

    /// Tant que l'app est ouverte : relève l'utilisation dès que le dernier relevé dépasse le délai choisi.
    func suivreUtilisation() async {
        guard hasToken, frequenceReleve > 0 else { return }
        if !utilisationLue { await chargerUtilisation() }
        while !Task.isCancelled {
            let dernier = max(releves.filter { !$0.windows.isEmpty }.map(\.date).max() ?? .distantPast, dernierReleveLance ?? .distantPast)
            if !releveEnCours, Date().timeIntervalSince(dernier) >= Double(frequenceReleve) * 60 {
                do { try await actualiserUtilisation() } catch {
                    if !(error is CancellationError) { Journal.suivi.error("Relevé automatique manqué : \(error.localizedDescription)") }
                }
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    /// Lance un relevé sur GitHub Actions et attend son résultat (une à deux minutes).
    func actualiserUtilisation() async throws {
        releveEnCours = true
        dernierReleveLance = Date()
        defer { releveEnCours = false }
        let precedent = try await github.latestUsageRefresh()?.id
        try await github.refreshUsage()
        for _ in 0..<Self.essaisReleve {
            try await Task.sleep(for: .seconds(demo ? 1 : Self.attenteReleve))
            guard let run = try await github.latestUsageRefresh(), run.id != precedent, !run.isActive else { continue }
            await chargerUtilisation()
            if run.conclusion != "success" {
                throw GitHubError(message: "Claude n'a pas répondu : limite atteinte, ou jeton Claude à renouveler dans Réglages.", status: 0)
            }
            return
        }
        throw GitHubError(message: "Le relevé prend plus de temps que prévu. Il s'affichera au prochain passage.", status: 0)
    }

    // MARK: Fin des demandes

    /// Retient l'état des demandes et prévient de celles qui viennent de se terminer.
    @discardableResult
    func constater(_ demandes: [AgentRequest], projet: String) async -> [AgentRequest] {
        let finies = AgentRequest.finished(since: passages[projet] ?? [:], now: demandes)
        passages[projet] = RequestSnapshot.of(demandes)
        guard notificationsActives else { return finies }
        for d in finies {
            let titre = switch d.state {
            case .prPrete: "PR prête"
            case .echec: "Échec"
            default: "Demande terminée"
            }
            await LocalNotifier.notifier(titre: "\(titre) (\(projet.partiesDepot.nom) #\(d.number))", corps: d.title)
        }
        return finies
    }

    /// Une demande envoyée est suivie tout de suite, même si le Suivi n'est jamais ouvert.
    func surveiller(_ numero: Int, projet: String) {
        passages[projet, default: [:]][numero] = RequestSnapshot(state: .enAttente)
    }

    func planifierVerification() {
        guard notificationsActives, hasToken, !demo else { return }
        let requete = BGAppRefreshTaskRequest(identifier: Self.tacheDeFond)
        requete.earliestBeginDate = Date(timeIntervalSinceNow: Self.delaiDeFond)
        do { try BGTaskScheduler.shared.submit(requete) } catch {
            Journal.suivi.error("Vérification en fond refusée : \(error.localizedDescription)")
        }
    }

    func verifierEnFond() async {
        planifierVerification()
        for projet in passages.keys.sorted() {
            guard !Task.isCancelled else { return }
            do {
                let demandes = try await github.listRequests(projet)
                await constater(demandes, projet: projet)
                if projet == self.projet { await publier(demandes, projet: projet, reset: nil) }
            } catch {
                Journal.suivi.error("Passage en fond manqué : \(error.localizedDescription)")
            }
        }
    }

    /// Met à jour le widget et l'activité en direct.
    func publier(_ demandes: [AgentRequest], projet: String, reset: Date?) async {
        let fin = reset ?? WidgetSnapshotStore.load().resetDate
        WidgetSnapshotStore.save(
            projet: projet.partiesDepot.nom,
            enCours: demandes.filter { $0.state == .enCours }.count,
            prPretes: demandes.filter { $0.state == .prPrete }.count,
            resetDate: fin
        )
        await LiveActivityManager.sync(projet: projet.partiesDepot.nom, requests: demandes, resetDate: fin)
    }
}
