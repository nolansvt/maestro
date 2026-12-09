import SwiftUI
import UIKit

/// Palette brute (niveau global). Ne pas utiliser directement dans les vues.
private enum Palette {
    static let ardoise = 0x1B1F24, etabli = 0x262C34, etabliHaut = 0x313844, traitSombre = 0x3B4350
    static let craie = 0xECE8DF, craieEteinte = 0x9CA2A8, laiton = 0xC9A227
    static let papier = 0xF3F4F1, blanc = 0xFFFFFF, gris = 0xE7E9E4, traitClair = 0xCDD1CB
    static let encre = 0x1E2329, encreDouce = 0x5D646C, laitonFonce = 0x8A6A08
}

private func dynamic(light: Int, dark: Int) -> Color {
    Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) })
}

private extension UIColor {
    convenience init(rgb: Int) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255, blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

/// Jetons sémantiques : ce que les vues utilisent.
enum Theme {
    static let fond = dynamic(light: Palette.papier, dark: Palette.ardoise)
    static let surface = dynamic(light: Palette.blanc, dark: Palette.etabli)
    static let surfaceHaute = dynamic(light: Palette.gris, dark: Palette.etabliHaut)
    static let trait = dynamic(light: Palette.traitClair, dark: Palette.traitSombre)
    static let texte = dynamic(light: Palette.encre, dark: Palette.craie)
    static let texteDiscret = dynamic(light: Palette.encreDouce, dark: Palette.craieEteinte)
    /// Laiton : action principale uniquement.
    static let action = dynamic(light: Palette.laitonFonce, dark: Palette.laiton)
    static let surAction = dynamic(light: Palette.blanc, dark: Palette.ardoise)

    static let succes = dynamic(light: 0x2E7D4F, dark: 0x7FC79A)
    static let enCours = dynamic(light: 0x8A5A00, dark: 0xE3B65B)
    static let echec = dynamic(light: 0xB3392A, dark: 0xE0705F)
    static let claude = dynamic(light: 0xA9532E, dark: 0xE3A587)
    static let agy = dynamic(light: 0x2F5FA8, dark: 0x8FB3E8)
    static let codex = dynamic(light: 0x6A4FB0, dark: 0xB9A3E8)

    enum Espace {
        static let s: CGFloat = 8, m: CGFloat = 16, l: CGFloat = 24, xl: CGFloat = 32
    }
    enum Rayon {
        static let carte: CGFloat = 18, champ: CGFloat = 12
    }
}

extension Font {
    /// Titres arrondis, à taille dynamique.
    static func titre(_ style: Font.TextStyle) -> Font { .system(style, design: .rounded).weight(.semibold) }
}
