import AtelierCore
import SwiftUI

/// Liste dépliable des fichiers d'une PR ou d'un commit, avec leur diff.
struct FichiersModifies: View {
    let fichiers: [PullFile]
    @Binding var ouverts: Set<String>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Fichiers modifiés (\(fichiers.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret)
                    .textCase(.uppercase)
                Spacer()
                Button(ouverts.count == fichiers.count ? "Tout replier" : "Tout déplier") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if ouverts.count == fichiers.count {
                            ouverts.removeAll()
                        } else {
                            ouverts = Set(fichiers.map(\.filename))
                        }
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.action)
            }
            .padding(.horizontal, 4)

            ForEach(fichiers) { fichier in
                carteFichier(fichier)
            }
        }
    }

    private func carteFichier(_ fichier: PullFile) -> some View {
        let ouvert = ouverts.contains(fichier.filename)
        let (lettre, couleur): (String, Color) = switch fichier.status {
        case "added": ("A", Theme.succes)
        case "removed": ("D", Theme.echec)
        case "renamed": ("R", Theme.agy)
        default: ("M", Theme.enCours)
        }

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if ouvert { ouverts.remove(fichier.filename) } else { ouverts.insert(fichier.filename) }
                }
            } label: {
                HStack(spacing: 10) {
                    Text(lettre)
                        .font(.caption2.monospaced().weight(.bold))
                        .foregroundStyle(couleur)
                        .frame(width: 22, height: 22)
                        .background(couleur.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                    Text(fichier.filename)
                        .font(.footnote.monospaced().weight(.medium))
                        .foregroundStyle(Theme.texte)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 6)

                    HStack(spacing: 5) {
                        if fichier.additions > 0 {
                            Text("+\(fichier.additions)")
                                .foregroundStyle(Theme.succes)
                        }
                        if fichier.deletions > 0 {
                            Text("−\(fichier.deletions)")
                                .foregroundStyle(Theme.echec)
                        }
                    }
                    .font(.caption2.monospaced().weight(.semibold))

                    if fichier.patch != nil {
                        Image(systemName: ouvert ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.texteDiscret)
                    }
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if ouvert, let patch = fichier.patch {
                Divider()
                DiffView(patch: patch)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
    }
}

/// Rendu lisible d'un diff unifié avec coloration des ajouts, suppressions et hunks.
private struct DiffView: View {
    let patch: String

    var body: some View {
        let lignes = patch.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lignes.enumerated()), id: \.offset) { _, ligne in
                    let (fond, texte): (Color, Color) = if ligne.hasPrefix("@@") {
                        (Theme.action.opacity(0.09), Theme.action)
                    } else if ligne.hasPrefix("+") {
                        (Theme.succes.opacity(0.12), Theme.succes)
                    } else if ligne.hasPrefix("-") {
                        (Theme.echec.opacity(0.12), Theme.echec)
                    } else {
                        (Color.clear, Theme.texteDiscret)
                    }

                    Text(ligne.isEmpty ? " " : ligne)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(texte)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(fond)
                }
            }
            .padding(.vertical, 6)
        }
        .background(Theme.fond.opacity(0.6))
    }
}
