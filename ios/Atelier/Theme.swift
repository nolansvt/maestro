import AtelierCore
import SwiftUI
import UIKit

/// Palette brute (niveau global). Ne pas utiliser directement dans les vues.
private enum Palette {
    // Mode sombre — ardoise profonde et contrastée
    static let nuit = 0x0B0F17, carteSombre = 0x131924, surfaceHauteSombre = 0x1D2534, traitSombre = 0x2A3446
    static let texteClair = 0xF1F5F9, texteDiscretClair = 0x94A3B8
    static let indigoClair = 0x818CF8, indigoAccentSombre = 0x6366F1

    // Mode clair — neutre froid et net
    static let papier = 0xF4F6FA, blanc = 0xFFFFFF, surfaceHauteClair = 0xECEFF5, traitClair = 0xE2E6EF
    static let encre = 0x111827, encreDouce = 0x6B7280
    static let indigo = 0x4F46E5, indigoProfond = 0x4338CA
}

private func dynamic(light: Int, dark: Int) -> Color {
    Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) })
}

private extension UIColor {
    convenience init(rgb: Int) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Jetons sémantiques : ce que les vues utilisent.
enum Theme {
    static let fond = dynamic(light: Palette.papier, dark: Palette.nuit)
    static let surface = dynamic(light: Palette.blanc, dark: Palette.carteSombre)
    static let surfaceHaute = dynamic(light: Palette.surfaceHauteClair, dark: Palette.surfaceHauteSombre)
    static let trait = dynamic(light: Palette.traitClair, dark: Palette.traitSombre)
    static let texte = dynamic(light: Palette.encre, dark: Palette.texteClair)
    static let texteDiscret = dynamic(light: Palette.encreDouce, dark: Palette.texteDiscretClair)

    /// Accent principal : indigo vibrant et net.
    static let action = dynamic(light: Palette.indigo, dark: Palette.indigoClair)
    static let actionFond = dynamic(light: Palette.indigo, dark: Palette.indigoAccentSombre)
    static let actionProfond = dynamic(light: Palette.indigoProfond, dark: Palette.indigo)
    static let surAction = Color.white

    static let succes = dynamic(light: 0x15803D, dark: 0x4ADE80)
    static let enCours = dynamic(light: 0xB45309, dark: 0xFBBF24)
    static let echec = dynamic(light: 0xDC2626, dark: 0xF87171)

    static let claude = dynamic(light: 0xC2592B, dark: 0xF09E77)
    static let agy = dynamic(light: 0x2563EB, dark: 0x60A5FA)
    static let codex = dynamic(light: 0x7C3AED, dark: 0xA78BFA)

    static func couleur(pour moteur: Engine) -> Color {
        switch moteur {
        case .claude: claude
        case .agy: agy
        case .codex: codex
        }
    }

    static func icone(pour moteur: Engine) -> String {
        switch moteur {
        case .claude: "cpu"
        case .agy: "sparkles"
        case .codex: "terminal"
        }
    }

    enum Espace {
        static let xs: CGFloat = 4, s: CGFloat = 8, m: CGFloat = 16, l: CGFloat = 24, xl: CGFloat = 32
    }

    enum Rayon {
        static let carte: CGFloat = 18, champ: CGFloat = 14, puce: CGFloat = 10
    }
}

extension Font {
    /// Titres arrondis, à taille dynamique.
    static func titre(_ style: Font.TextStyle) -> Font {
        .system(style, design: .rounded).weight(.semibold)
    }
}

extension String {
    /// Sépare `owner/repo` en `(owner, repo)`.
    var partiesDepot: (owner: String, nom: String) {
        let parts = split(separator: "/", maxSplits: 1).map(String.init)
        if parts.count == 2 { return (parts[0], parts[1]) }
        return ("", self)
    }
}
