import Foundation

/// Limite d'un abonnement sur une durée glissante, telle que la CLI du moteur la donne.
public struct UsageWindow: Equatable, Sendable, Identifiable {
    public let minutes: Int
    public let usedPercent: Int
    public let resetsAt: Date?
    public var id: Int { minutes }

    public init(minutes: Int, usedPercent: Int, resetsAt: Date?) {
        self.minutes = minutes; self.usedPercent = usedPercent; self.resetsAt = resetsAt
    }

    public var label: String {
        minutes >= 1440 ? "\(minutes / 1440) jour\(minutes >= 2880 ? "s" : "")" : "\(max(1, minutes / 60)) h"
    }

    /// Une fois la limite renouvelée, tout est de nouveau disponible.
    public func remainingPercent(at now: Date) -> Int {
        if let resetsAt, resetsAt <= now { return 100 }
        return max(0, min(100, 100 - usedPercent))
    }
}

/// Un relevé écrit par une exécution (`lib/usage.mjs`).
public struct UsageReading: Equatable, Sendable {
    public let engine: Engine
    public let date: Date
    public let tokens: Int
    public let windows: [UsageWindow]
    public let exhausted: Bool

    public init(engine: Engine, date: Date, tokens: Int = 0, windows: [UsageWindow], exhausted: Bool = false) {
        self.engine = engine; self.date = date; self.tokens = tokens; self.windows = windows; self.exhausted = exhausted
    }

    /// Relevés cachés dans un commentaire ou un journal d'exécution.
    public static func parse(_ text: String) -> [UsageReading] {
        struct W: Decodable { let minutes: Int; let utilise: Int; let reset: Double? }
        struct R: Decodable { let moteur: String; let releve: String; let tokens: Int?; let fenetres: [W]?; let epuise: Bool? }
        return HiddenMarker.values(named: "atelier-usage", in: text, as: R.self).compactMap { r in
            guard let engine = Engine(rawValue: r.moteur), let date = GitHubClient.parseISO8601(r.releve) else { return nil }
            let windows = (r.fenetres ?? []).map {
                UsageWindow(minutes: $0.minutes, usedPercent: $0.utilise, resetsAt: $0.reset.map(Date.init(timeIntervalSince1970:)))
            }
            return UsageReading(engine: engine, date: date, tokens: r.tokens ?? 0, windows: windows, exhausted: r.epuise ?? false)
        }
    }
}

/// Utilisation d'un moteur : dernières limites connues et consommation des 24 dernières heures dans Atelier.
public struct EngineUsage: Equatable, Sendable, Identifiable {
    public let engine: Engine
    public let windows: [UsageWindow]
    /// Date des limites affichées ; nil tant qu'aucune exécution n'a donné de relevé.
    public let measuredAt: Date?
    public let tokensToday: Int
    public let runsToday: Int
    public let isExhausted: Bool
    public var id: String { engine.rawValue }

    public static func summarize(_ readings: [UsageReading], now: Date = Date()) -> [EngineUsage] {
        Engine.allCases.map { engine in
            let own = readings.filter { $0.engine == engine }.sorted { $0.date > $1.date }
            // Gemini gratuit ne donne aucune limite : son dernier relevé suffit.
            let latest = own.first { !$0.windows.isEmpty } ?? (engine == .agy ? own.first : nil)
            let today = own.filter { now.timeIntervalSince($0.date) < 24 * 3600 }
            return EngineUsage(
                engine: engine,
                windows: latest?.windows ?? [],
                measuredAt: latest?.date,
                tokensToday: today.reduce(0) { $0 + $1.tokens },
                runsToday: today.count,
                isExhausted: own.first.map { $0.exhausted && $0.date >= startOfGeminiDay(now) } ?? false
            )
        }
    }

    /// Le quota gratuit de Gemini se renouvelle à minuit, heure du Pacifique.
    private static func startOfGeminiDay(_ now: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        return calendar.startOfDay(for: now)
    }

    public static func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1f M", Double(count) / 1_000_000) }
        if count >= 1_000 { return "\(count / 1_000) k" }
        return "\(count)"
    }
}

/// Données que les scripts de l'atelier cachent dans un commentaire HTML : `<!-- nom {json} -->`.
enum HiddenMarker {
    static func values<T: Decodable>(named name: String, in text: String, as type: T.Type) -> [T] {
        guard let regex = try? NSRegularExpression(pattern: "<!-- \(name) (\\{.*?\\}) -->") else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            try? JSONDecoder().decode(T.self, from: Data(ns.substring(with: $0.range(at: 1)).utf8))
        }
    }
}

extension GitHubClient {
    /// Seul ce compte écrit les données cachées ; n'importe qui peut commenter un dépôt public.
    static let botLogin = "github-actions[bot]"
    private static let usageWorkflow = "utilisation.yml"

    /// Relevés des exécutions récentes de ces projets et du dernier relevé à la demande.
    /// Une source illisible est ignorée tant qu'une autre répond.
    public func listUsage(projects: [String]) async throws -> [UsageReading] {
        var results: [Result<[UsageReading], Error>] = []
        await withTaskGroup(of: Result<[UsageReading], Error>.self) { group in
            for project in projects { group.addTask { await Self.result { try await self.usageFromComments(project) } } }
            group.addTask { await Self.result { try await self.usageFromRefresh() } }
            for await result in group { results.append(result) }
        }
        let readings = results.compactMap { try? $0.get() }
        if readings.isEmpty, let first = results.first { return try first.get() }
        return readings.flatMap { $0 }
    }

    /// Demande un relevé frais (workflow de l'atelier, une à deux minutes).
    public func refreshUsage() async throws {
        let owner = try await me()
        _ = try await request("/repos/\(owner)/\(atelierRepo)/actions/workflows/\(Self.usageWorkflow)/dispatches", method: "POST", body: ["ref": "main"])
    }

    /// Dernier relevé à la demande ; avec `completed`, le dernier terminé.
    public func latestUsageRefresh(completed: Bool = false) async throws -> WorkflowRun? {
        let owner = try await me()
        return try await listRuns("/repos/\(owner)/\(atelierRepo)/actions/workflows/\(Self.usageWorkflow)/runs?per_page=1\(completed ? "&status=completed" : "")").first
    }

    private static func result<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private func usageFromComments(_ fullName: String) async throws -> [UsageReading] {
        struct User: Decodable { let login: String }
        struct C: Decodable { let body: String?; let user: User? }
        let data = try await request("/repos/\(fullName)/issues/comments?sort=created&direction=desc&per_page=50")
        return try decode([C].self, data).filter { $0.user?.login == Self.botLogin }.flatMap { UsageReading.parse($0.body ?? "") }
    }

    private func usageFromRefresh() async throws -> [UsageReading] {
        guard let run = try await latestUsageRefresh(completed: true) else { return [] }
        let owner = try await me()
        let atelier = "\(owner)/\(atelierRepo)"
        guard let job = try await listRunJobs(atelier, runId: run.id).first else { return [] }
        return UsageReading.parse(try await fetchJobLogsTail(atelier, jobId: job.id, maxLines: 400))
    }
}
