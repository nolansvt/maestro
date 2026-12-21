import Foundation

/// Repère et résout les fichiers locaux cités par une page HTML ou une feuille CSS.
enum WebAssets {
    struct Reference { let value: String; let range: NSRange }

    /// Le groupe 1 capture l'adresse.
    static let htmlReference = "(?i)\\b(?:src|href)\\s*=\\s*[\"']([^\"']+)[\"']"
    static let cssReference = "(?i)url\\(\\s*[\"']?([^\"')\\s]+)[\"']?\\s*\\)"
    /// Script source (React, Vite…) que seul un outil de build sait servir.
    private static let buildEntry = "(?i)<script[^>]+src\\s*=\\s*[\"'](?:[^\"']+\\.(?:tsx|jsx|ts)|/src/[^\"']+)[\"']"

    private static let mimes = [
        "css": "text/css", "js": "text/javascript", "mjs": "text/javascript",
        "svg": "image/svg+xml", "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg",
        "gif": "image/gif", "webp": "image/webp", "ico": "image/x-icon", "woff": "font/woff", "woff2": "font/woff2",
    ]

    static func mime(_ path: String) -> String? {
        mimes[(path as NSString).pathExtension.lowercased()]
    }

    static func needsBuild(_ html: String) -> Bool {
        html.range(of: buildEntry, options: .regularExpression) != nil
    }

    static func references(in text: String, pattern: String) -> [Reference] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            Reference(value: ns.substring(with: $0.range(at: 1)), range: $0.range(at: 1))
        }
    }

    /// Chemin dans le dépôt, ou nil pour une adresse externe. « / » désigne le dossier de la page.
    static func resolve(_ reference: String, from page: String) -> String? {
        let clean = reference.prefix { $0 != "?" && $0 != "#" }
        guard !clean.isEmpty, !clean.hasPrefix("//"), !clean.contains(":") else { return nil }
        let folder = page.split(separator: "/").dropLast().map(String.init)
        let parts = clean.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        return (folder + parts).reduce(into: [String]()) { path, part in
            switch part {
            case ".": break
            case "..": _ = path.popLast()
            default: path.append(part)
            }
        }.joined(separator: "/")
    }
}
