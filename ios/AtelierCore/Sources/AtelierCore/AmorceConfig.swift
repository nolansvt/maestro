import Foundation

/// Configuration de l'amorce automatique de la fenêtre glissante de 5 h (Claude).
/// L'amorce part exactement 5 h avant l'heure de pointe afin que le quota se réinitialise
/// pile à l'heure de pointe (divisant une grosse session en 2 fenêtres pleines).
public struct AmorceConfig: Equatable, Sendable {
    public var active: Bool
    /// Heure de pointe au format "HH:mm" (heure locale dans `fuseau`).
    public var heurePointe: String
    public var fuseau: String
    /// Jours ISO actifs (1 = lundi … 7 = dimanche).
    public var jours: Set<Int>

    public init(
        active: Bool = false,
        heurePointe: String = "14:00",
        fuseau: String = TimeZone.current.identifier,
        jours: Set<Int> = [1, 2, 3, 4, 5]
    ) {
        self.active = active
        self.heurePointe = Self.normaliserHeure(heurePointe)
        self.fuseau = fuseau.isEmpty ? TimeZone.current.identifier : fuseau
        self.jours = jours.filter { (1...7).contains($0) }
    }

    public init(from config: JSONValue) {
        let active = config[path: "amorce", "active"]?.boolValue ?? false
        let heure = config[path: "amorce", "heurePointe"]?.stringValue ?? "14:00"
        let fuseau = config[path: "amorce", "fuseau"]?.stringValue ?? TimeZone.current.identifier
        let rawJours: [Int]
        if case .array(let arr) = config[path: "amorce", "jours"] {
            rawJours = arr.compactMap(\.intValue)
        } else {
            rawJours = [1, 2, 3, 4, 5]
        }
        self.init(active: active, heurePointe: heure, fuseau: fuseau, jours: Set(rawJours))
    }

    public func apply(to config: JSONValue) -> JSONValue {
        var out = config
        out[path: "amorce", "active"] = .bool(active)
        out[path: "amorce", "heurePointe"] = .string(Self.normaliserHeure(heurePointe))
        out[path: "amorce", "fuseau"] = .string(fuseau)
        out[path: "amorce", "jours"] = .array(jours.sorted().map { .number(Double($0)) })
        return out
    }

    /// Minutes depuis minuit de l'heure de pointe.
    public var minutesPointe: Int {
        Self.parseMinutes(heurePointe) ?? 14 * 60
    }

    /// Minutes depuis minuit de l'heure d'amorce (5 h avant l'heure de pointe, modulo 24 h).
    public var minutesAmorce: Int {
        ((minutesPointe - 5 * 60) % 1440 + 1440) % 1440
    }

    /// Minutes depuis minuit de la fin de la 2ᵉ fenêtre (5 h après l'heure de pointe, modulo 24 h).
    public var minutesFinDeuxiemeFenetre: Int {
        (minutesPointe + 5 * 60) % 1440
    }

    public var heureAmorceFormatee: String { Self.formatMinutes(minutesAmorce) }
    public var heurePointeFormatee: String { Self.formatMinutes(minutesPointe) }
    public var finDeuxiemeFenetreFormatee: String { Self.formatMinutes(minutesFinDeuxiemeFenetre) }

    /// Créneau de 1 h centré sur l'heure de pointe (ex. "13:30 → 14:30").
    public var creneauPointeExemple: String {
        let debut = ((minutesPointe - 30) % 1440 + 1440) % 1440
        let fin = (minutesPointe + 30) % 1440
        return "\(Self.formatMinutes(debut)) – \(Self.formatMinutes(fin))"
    }

    public static func parseMinutes(_ raw: String) -> Int? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return h * 60 + m
    }

    public static func formatMinutes(_ total: Int) -> String {
        let norm = ((total % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", norm / 60, norm % 60)
    }

    public static func normaliserHeure(_ raw: String) -> String {
        formatMinutes(parseMinutes(raw) ?? 14 * 60)
    }
}
