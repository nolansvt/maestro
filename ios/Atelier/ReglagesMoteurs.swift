import AtelierCore
import Foundation
import Observation

/// Réglages des IA, communs (atelier.config.json) ou propres à un projet (.atelier.json), partagés par les écrans qui les montrent.
@Observable @MainActor
final class ReglagesMoteurs {
    struct Donnees {
        let atelier: String
        var defauts: JSONFile
        var surcharge: JSONFile?
        /// .atelier.json présent mais illisible : le workflow l'ignore aussi.
        var illisible = false
        var effectif: JSONValue { mergeConfig(defauts.data, surcharge?.data) }
    }

    /// nil : les réglages communs.
    let projet: String?
    private(set) var etat = Chargement<Donnees>.enCours
    var form = MoteursForm([:])
    private(set) var occupe = false
    var erreur: Error?
    /// Nombre d'enregistrements réussis, pour les retours visuels et tactiles.
    private(set) var enregistrements = 0

    init(projet: String?) { self.projet = projet }

    var donnees: Donnees? { if case .pret(let d) = etat { d } else { nil } }
    var modifie: Bool { donnees.map { form.apply(to: $0.effectif) != $0.effectif || $0.illisible } ?? false }
    var aSesPropresReglages: Bool { projet != nil && donnees?.surcharge != nil }

    func charger(_ github: GitHubClient) async {
        do {
            let atelier = "\(try await github.me())/\(github.atelierRepo)"
            guard let defauts = try await github.readJSON(atelier, path: "atelier.config.json") else {
                throw GitHubError(message: "atelier.config.json introuvable dans \(atelier). Vérifie le dépôt Maestro dans Réglages › Comptes et clés.", status: 404)
            }
            var d = Donnees(atelier: atelier, defauts: defauts)
            if let projet {
                do { d.surcharge = try await github.readJSON(projet, path: ".atelier.json") } catch let e as GitHubError where e.sha != nil {
                    d.surcharge = JSONFile(data: [:], sha: e.sha!)
                    d.illisible = true
                }
            }
            guard !Task.isCancelled else { return }
            form = MoteursForm(d.effectif)
            etat = .pret(d)
        } catch {
            if !(error is CancellationError), !Task.isCancelled { etat = .erreur(error) }
        }
    }

    /// Enregistre sur GitHub. Un choix fait pendant l'envoi part juste après, l'un derrière l'autre.
    func enregistrer(_ github: GitHubClient) async {
        guard !occupe else { return }
        occupe = true
        erreur = nil
        defer { occupe = false }
        while modifie, let d = donnees {
            let envoye = form
            do {
                etat = .pret(try await ecrire(envoye.apply(to: d.effectif), d, github))
                enregistrements += 1
                if form == envoye { return }
            } catch {
                // L'écran revient à ce qui est vraiment enregistré.
                await charger(github)
                erreur = error
                return
            }
        }
    }

    func annuler() {
        if !occupe, let d = donnees { form = MoteursForm(d.effectif) }
    }

    func revenirAuxDefauts(_ github: GitHubClient) async {
        guard !occupe, let projet, let s = donnees?.surcharge else { return }
        occupe = true
        defer { occupe = false }
        do {
            try await github.deleteFile(projet, path: ".atelier.json", sha: s.sha)
            enregistrements += 1
            await charger(github)
        } catch { erreur = error }
    }

    private func ecrire(_ effectif: JSONValue, _ d: Donnees, _ github: GitHubClient) async throws -> Donnees {
        var suite = d
        suite.illisible = false
        guard let projet else {
            let sha = try await github.writeJSON(d.atelier, path: "atelier.config.json", data: effectif, sha: d.defauts.sha)
            suite.defauts = JSONFile(data: effectif, sha: sha ?? d.defauts.sha)
            return suite
        }
        let ecarts = diffConfig(d.defauts.data, effectif)
        if ecarts != [:] {
            let sha = try await github.writeJSON(projet, path: ".atelier.json", data: ecarts, sha: d.surcharge?.sha)
            suite.surcharge = JSONFile(data: ecarts, sha: sha ?? d.surcharge?.sha ?? "")
        } else {
            if let s = d.surcharge { try await github.deleteFile(projet, path: ".atelier.json", sha: s.sha) }
            suite.surcharge = nil
        }
        return suite
    }
}
