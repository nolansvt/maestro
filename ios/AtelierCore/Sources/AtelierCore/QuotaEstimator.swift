import Foundation

/// État en direct de la fenêtre glissante de 5 h.
public struct WindowStatus: Equatable, Sendable {
    public let start: Date
    public let reset: Date
    public let progress: Double
    public let remainingSeconds: TimeInterval
    public let source: String

    public var remainingFormatted: String {
        let totalMin = max(0, Int(remainingSeconds / 60))
        let h = totalMin / 60
        let m = totalMin % 60
        if h > 0 { return String(format: "%d h %02d", h, m) }
        return "\(m) min"
    }

    public init(start: Date, reset: Date, progress: Double, remainingSeconds: TimeInterval, source: String) {
        self.start = start
        self.reset = reset
        self.progress = progress
        self.remainingSeconds = remainingSeconds
        self.source = source
    }
}

/// Estimation de consommation et de tokens restants par moteur sur sa fenêtre courante.
public struct EngineQuotaEstimate: Equatable, Sendable, Identifiable {
    public let engine: Engine
    public let runsInWindow: Int
    public let estimatedTokensUsed: Int
    public let estimatedTokensCapacity: Int
    public let windowLabel: String

    public var id: String { engine.rawValue }
    public var estimatedTokensRemaining: Int { max(0, estimatedTokensCapacity - estimatedTokensUsed) }
    public var remainingRatio: Double {
        guard estimatedTokensCapacity > 0 else { return 0 }
        return max(0, min(1, Double(estimatedTokensRemaining) / Double(estimatedTokensCapacity)))
    }
    public var remainingPercent: Int { Int((remainingRatio * 100).rounded()) }

    public static func formatTokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return "\(count / 1_000)k" }
        return "\(count)"
    }

    public init(engine: Engine, runsInWindow: Int, estimatedTokensUsed: Int, estimatedTokensCapacity: Int, windowLabel: String) {
        self.engine = engine
        self.runsInWindow = runsInWindow
        self.estimatedTokensUsed = estimatedTokensUsed
        self.estimatedTokensCapacity = estimatedTokensCapacity
        self.windowLabel = windowLabel
    }
}

public enum QuotaEstimator {
    private static let fiveHours: TimeInterval = 5 * 3600

    /// Calcule la fenêtre active de 5 h (soit depuis le planning d'amorce, soit depuis le dernier run Claude).
    public static func computeWindow(amorce: AmorceConfig?, runs: [WorkflowRun], now: Date = Date()) -> WindowStatus? {
        // 1. Si un run Claude a démarré dans les 5 dernières heures, on suit sa fenêtre réelle.
        let recentClaude = runs
            .filter { ($0.name.lowercased().contains("claude") || ($0.headBranch ?? "").lowercased().contains("claude")) }
            .compactMap(\.createdAt)
            .filter { now.timeIntervalSince($0) >= 0 && now.timeIntervalSince($0) < fiveHours }
            .min()

        if let start = recentClaude {
            let reset = start.addingTimeInterval(fiveHours)
            let elapsed = now.timeIntervalSince(start)
            return WindowStatus(
                start: start,
                reset: reset,
                progress: max(0, min(1, elapsed / fiveHours)),
                remainingSeconds: max(0, reset.timeIntervalSince(now)),
                source: "Run Claude actif"
            )
        }

        // 2. Sinon, si l'amorce est active, on projette la fenêtre sur le planning configuré.
        if let amorce, amorce.active {
            let tz = TimeZone(identifier: amorce.fuseau) ?? .current
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            var comps = cal.dateComponents([.year, .month, .day], from: now)
            comps.hour = amorce.minutesAmorce / 60
            comps.minute = amorce.minutesAmorce % 60
            if let todayStart = cal.date(from: comps) {
                var start = todayStart
                if now < start { start = start.addingTimeInterval(-24 * 3600) }
                // Avance par tranches de 5 h jusqu'à couvrir `now`
                while now >= start.addingTimeInterval(fiveHours) {
                    start = start.addingTimeInterval(fiveHours)
                }
                let reset = start.addingTimeInterval(fiveHours)
                let elapsed = now.timeIntervalSince(start)
                return WindowStatus(
                    start: start,
                    reset: reset,
                    progress: max(0, min(1, elapsed / fiveHours)),
                    remainingSeconds: max(0, reset.timeIntervalSince(now)),
                    source: "Planning d'amorce"
                )
            }
        }
        return nil
    }

    /// Estime les tokens consommés et restants par moteur à partir des runs récents.
    public static func estimateQuotas(runs: [WorkflowRun], now: Date = Date()) -> [EngineQuotaEstimate] {
        let cutoff5h = now.addingTimeInterval(-fiveHours)
        let cutoff24h = now.addingTimeInterval(-24 * 3600)

        let claudeRuns = runs.filter { r in
            guard let d = r.createdAt, d >= cutoff5h else { return false }
            let hay = "\(r.name) \(r.headBranch ?? "")".lowercased()
            return hay.contains("claude")
        }.count

        let agyRuns = runs.filter { r in
            guard let d = r.createdAt, d >= cutoff24h else { return false }
            let hay = "\(r.name) \(r.headBranch ?? "")".lowercased()
            return hay.contains("agy") || hay.contains("antigravity")
        }.count

        let codexRuns = runs.filter { r in
            guard let d = r.createdAt, d >= cutoff5h else { return false }
            let hay = "\(r.name) \(r.headBranch ?? "")".lowercased()
            return hay.contains("codex")
        }.count

        return [
            EngineQuotaEstimate(
                engine: .claude,
                runsInWindow: claudeRuns,
                estimatedTokensUsed: claudeRuns * 28_000,
                estimatedTokensCapacity: 200_000,
                windowLabel: "Fenêtre 5 h"
            ),
            EngineQuotaEstimate(
                engine: .agy,
                runsInWindow: agyRuns,
                estimatedTokensUsed: agyRuns * 18_000,
                estimatedTokensCapacity: 1_000_000,
                windowLabel: "Quota 24 h"
            ),
            EngineQuotaEstimate(
                engine: .codex,
                runsInWindow: codexRuns,
                estimatedTokensUsed: codexRuns * 22_000,
                estimatedTokensCapacity: 150_000,
                windowLabel: "Session 5 h"
            ),
        ]
    }
}
