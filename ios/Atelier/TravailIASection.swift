import AtelierCore
import SwiftUI

/// Ce que l'IA a fait pour une demande : son résumé, puis ses étapes à déplier. Une carte par passage.
struct TravailIASection: View {
    let rapports: [WorkReport]

    private var titre: String {
        let moteurs = Set(rapports.compactMap(\.engine))
        guard moteurs.count == 1, let moteur = moteurs.first else { return "Ce que les IA ont fait" }
        return "Ce que \(moteur.name) a fait"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(titre)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.texteDiscret)
                .textCase(.uppercase)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            ForEach(rapports) { RapportCard(rapport: $0) }
        }
    }
}

private struct RapportCard: View {
    let rapport: WorkReport
    @State private var ouvert: Bool

    init(rapport: WorkReport) {
        self.rapport = rapport
        // Sans résumé (échec), les étapes sont la seule explication.
        _ouvert = State(initialValue: rapport.summary == nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            entete
            if let resume = rapport.summary {
                TexteMarkdown(texte: resume)
            }
            if let raison = rapport.reason {
                Label(raison, systemImage: "arrow.triangle.branch")
                    .font(.caption)
                    .foregroundStyle(Theme.texteDiscret)
                    .accessibilityLabel("Pourquoi cette IA : \(raison)")
            }
            if let log = rapport.log {
                Divider()
                etapes(log)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carte()
    }

    private var entete: some View {
        HStack(spacing: 8) {
            if let moteur = rapport.engine { BadgeMoteur(moteur: moteur) }
            Spacer(minLength: 4)
            if let secondes = rapport.log?.seconds {
                Label(Duration.seconds(secondes).formatted(.units(allowed: [.minutes, .seconds], width: .narrow)), systemImage: "timer")
                    .accessibilityLabel("Durée : \(Duration.seconds(secondes).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))")
            }
            if let date = rapport.date {
                Text(date.formatted(.dateTime.day().month().hour().minute()))
            }
        }
        .font(.caption)
        .foregroundStyle(Theme.texteDiscret)
    }

    @ViewBuilder private func etapes(_ log: WorkLog) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { ouvert.toggle() }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ouvert ? "Masquer les étapes" : "Voir les étapes")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.action)
                    Text(log.bilan)
                        .font(.caption)
                        .foregroundStyle(Theme.texteDiscret)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: ouvert ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.action)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if ouvert {
            VStack(alignment: .leading, spacing: 10) {
                if log.omitted > 0 {
                    Text("\(log.omitted) étape\(log.omitted > 1 ? "s" : "") plus ancienne\(log.omitted > 1 ? "s" : "") non affichée\(log.omitted > 1 ? "s" : "")")
                        .font(.caption)
                        .foregroundStyle(Theme.texteDiscret)
                }
                ForEach(Array(log.steps.enumerated()), id: \.offset) { ligne($0.element) }
            }
        }
    }

    private func ligne(_ etape: WorkStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: etape.kind.icone)
                .font(.caption.weight(.semibold))
                .foregroundStyle(etape.kind.couleur)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if etape.kind != .note {
                    Text(etape.kind.libelle)
                        .font(.caption2)
                        .foregroundStyle(Theme.texteDiscret)
                }
                Text(etape.text)
                    .font(etape.kind.estFichier ? .footnote.monospaced() : .footnote)
                    .foregroundStyle(Theme.texte)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension WorkLog {
    /// « 3 fichiers lus · 2 modifiés · 1 commande »
    var bilan: String {
        func fichiers(_ kinds: WorkStep.Kind...) -> Int { Set(steps.filter { kinds.contains($0.kind) }.map(\.text)).count }
        let lus = fichiers(.lu), changes = fichiers(.modifie, .cree)
        let commandes = steps.count { $0.kind == .commande }
        let parties = [
            lus > 0 ? "\(lus) fichier\(lus > 1 ? "s" : "") lu\(lus > 1 ? "s" : "")" : nil,
            changes > 0 ? "\(changes) fichier\(changes > 1 ? "s" : "") changé\(changes > 1 ? "s" : "")" : nil,
            commandes > 0 ? "\(commandes) commande\(commandes > 1 ? "s" : "")" : nil,
        ].compactMap { $0 }
        return parties.isEmpty ? "\(steps.count) étape\(steps.count > 1 ? "s" : "")" : parties.joined(separator: " · ")
    }
}

private extension WorkStep.Kind {
    var estFichier: Bool { self == .lu || self == .modifie || self == .cree }

    var libelle: String {
        switch self {
        case .note: "Explication"
        case .lu: "Fichier lu"
        case .recherche: "Recherche"
        case .modifie: "Fichier modifié"
        case .cree: "Fichier écrit"
        case .commande: "Commande"
        }
    }

    var icone: String {
        switch self {
        case .note: "text.bubble"
        case .lu: "doc.text"
        case .recherche: "magnifyingglass"
        case .modifie: "pencil"
        case .cree: "doc.badge.plus"
        case .commande: "terminal"
        }
    }

    var couleur: Color {
        switch self {
        case .note: Theme.action
        case .lu, .recherche: Theme.texteDiscret
        case .modifie, .cree: Theme.succes
        case .commande: Theme.enCours
        }
    }
}

/// Markdown simple des IA : titres, puces, gras, code. Le reste s'affiche tel quel.
struct TexteMarkdown: View {
    let texte: String

    private var lignes: [String] {
        texte.split(whereSeparator: \.isNewline).map(String.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(lignes.enumerated()), id: \.offset) { ligne($0.element) }
        }
        .font(.callout)
        .foregroundStyle(Theme.texte)
    }

    @ViewBuilder private func ligne(_ brute: String) -> some View {
        let l = brute.trimmingCharacters(in: .whitespaces)
        if l.hasPrefix("- ") || l.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(Theme.texteDiscret).accessibilityHidden(true)
                Text(Self.enLigne(String(l.dropFirst(2))))
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if l.hasPrefix("#") {
            Text(Self.enLigne(l.trimmingCharacters(in: CharacterSet(charactersIn: "# "))))
                .fontWeight(.semibold)
        } else {
            Text(Self.enLigne(l))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Version courte pour une liste : sans lignes vides, avec de vraies puces.
    static func condense(_ texte: String) -> AttributedString {
        enLigne(texte.split(whereSeparator: \.isNewline).map { l in
            l.hasPrefix("- ") || l.hasPrefix("* ") ? "• \(l.dropFirst(2))" : String(l)
        }.joined(separator: "\n"))
    }

    static func enLigne(_ texte: String) -> AttributedString {
        (try? AttributedString(markdown: texte, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(texte)
    }
}
