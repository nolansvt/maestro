import Foundation

/// Une action de Claude pendant une demande (`lib/etapes.mjs`).
public struct WorkStep: Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case note, lu, recherche, modifie, cree, commande
    }

    public let kind: Kind
    public let text: String

    public init(kind: Kind, text: String) {
        self.kind = kind; self.text = text
    }
}

/// Étapes d'une exécution, dans l'ordre.
public struct WorkLog: Equatable, Sendable {
    public let engine: Engine
    public let steps: [WorkStep]
    /// Étapes du début, laissées de côté quand il y en a trop.
    public let omitted: Int
    public let seconds: Int?

    public init(engine: Engine, steps: [WorkStep], omitted: Int = 0, seconds: Int? = nil) {
        self.engine = engine; self.steps = steps; self.omitted = omitted; self.seconds = seconds
    }

    public static func parse(_ text: String) -> WorkLog? {
        struct S: Decodable { let type: String; let texte: String }
        struct L: Decodable { let moteur: String; let duree: Int?; let etapes: [S]; let omises: Int? }
        guard let l = HiddenMarker.values(named: "atelier-etapes", in: text, as: L.self).first,
              let engine = Engine(rawValue: l.moteur) else { return nil }
        let steps = l.etapes.compactMap { s in WorkStep.Kind(rawValue: s.type).map { WorkStep(kind: $0, text: s.texte) } }
        return steps.isEmpty ? nil : WorkLog(engine: engine, steps: steps, omitted: l.omises ?? 0, seconds: l.duree)
    }
}

/// Ce qu'une exécution a fait : résumé écrit par l'IA et étapes, reconstruits depuis le commentaire du robot.
public struct WorkReport: Equatable, Sendable, Identifiable {
    /// Identifiant du commentaire d'origine.
    public let id: Int
    public let engine: Engine?
    /// Pourquoi ce moteur (tri, choix manuel, repli).
    public let reason: String?
    public let date: Date?
    public let summary: String?
    public let log: WorkLog?
    /// Tout le commentaire est repris ici : inutile de l'afficher une seconde fois.
    public let replacesComment: Bool

    /// Du plus récent au plus ancien. Seuls les commentaires du robot comptent : n'importe qui peut écrire sur un dépôt public.
    public static func build(comments: [IssueComment], pull: PullDetails?) -> [WorkReport] {
        comments.filter { $0.author == GitHubClient.botLogin }
            .compactMap { report($0, pull: pull) }
            .sorted { $0.id > $1.id }
    }

    /// Partie « Résumé » d'une PR ouverte par `open-pr.sh`.
    public static func summary(ofPull body: String) -> String? {
        guard let titre = body.range(of: "### Résumé\n") else { return nil }
        return nonEmpty(String(body[titre.upperBound...]))
    }

    private static func report(_ c: IssueComment, pull: PullDetails?) -> WorkReport? {
        let text = c.visibleBody
        let log = WorkLog.parse(c.body)
        let premier = text.hasPrefix("Pull request prête")
        guard premier || text.hasPrefix("Pull request mise à jour") else {
            return log.map { WorkReport(id: c.id, engine: $0.engine, reason: nil, date: c.createdAt, summary: nil, log: $0, replacesComment: false) }
        }
        let (engine, reason) = engineLine(text)
        let paragraphes = text.components(separatedBy: "\n\n").dropFirst()
        let averti = paragraphes.first?.hasPrefix("> ⚠️") == true
        let suite = paragraphes.dropFirst(averti ? 1 : 0).joined(separator: "\n\n")
        return WorkReport(
            id: c.id, engine: engine ?? log?.engine, reason: reason, date: c.createdAt,
            summary: premier ? pull.flatMap { summary(ofPull: $0.body) } : nonEmpty(suite),
            log: log, replacesComment: !averti
        )
    }

    /// « Moteur : Claude — raison »
    private static func engineLine(_ text: String) -> (Engine?, String?) {
        let prefixe = "Moteur : "
        guard let ligne = text.split(separator: "\n").first(where: { $0.hasPrefix(prefixe) })?.dropFirst(prefixe.count) else { return (nil, nil) }
        let engine = Engine.allCases.first { ligne.hasPrefix($0.name) }
        return (engine, ligne.range(of: " — ").flatMap { nonEmpty(String(ligne[$0.upperBound...])) })
    }

    private static func nonEmpty(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty || t == "(aucun résumé)" ? nil : t
    }
}
