import Foundation

/// Objets fusionnés récursivement ; tableaux et valeurs simples remplacés par ceux du projet.
public func mergeConfig(_ defaults: JSONValue, _ override: JSONValue?) -> JSONValue {
    guard case .object(var out) = defaults, case .object(let over)? = override else { return defaults }
    for (key, value) in over {
        if case .object = value, let base = out[key], case .object = base {
            out[key] = mergeConfig(base, value)
        } else {
            out[key] = value
        }
    }
    return .object(out)
}

/// Ce qui, dans `effective`, diffère de `defaults` : la surcharge partielle à enregistrer.
public func diffConfig(_ defaults: JSONValue, _ effective: JSONValue) -> JSONValue {
    guard case .object(let eff) = effective else { return effective == defaults ? .object([:]) : effective }
    let base = defaults.objectValue ?? [:]
    var out: [String: JSONValue] = [:]
    for (key, value) in eff {
        if case .object = value, let b = base[key], case .object = b {
            let sub = diffConfig(b, value)
            if sub != .object([:]) { out[key] = sub }
        } else if base[key] != value {
            out[key] = value
        }
    }
    return .object(out)
}

/// « a, b\nc » → ["a", "b", "c"]
public func parseWords(_ text: String) -> [String] {
    text.split(whereSeparator: { $0 == "," || $0 == "\n" })
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
}
