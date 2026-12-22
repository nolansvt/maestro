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

public enum QuotaEstimator {
    private static let fiveHours: TimeInterval = 5 * 3600

    /// Fenêtre de 5 h de Claude : la vraie si un relevé la donne, sinon celle du planning d'amorce.
    public static func computeWindow(amorce: AmorceConfig?, usage: [EngineUsage], now: Date = Date()) -> WindowStatus? {
        // 1. Heure de renouvellement donnée par Claude.
        let claude = usage.first { $0.engine == .claude }?.windows.first { $0.minutes == 300 }
        if let reset = claude?.resetsAt, reset > now {
            let start = reset.addingTimeInterval(-fiveHours)
            return WindowStatus(
                start: start,
                reset: reset,
                progress: max(0, min(1, now.timeIntervalSince(start) / fiveHours)),
                remainingSeconds: reset.timeIntervalSince(now),
                source: "Relevé Claude"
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
}
