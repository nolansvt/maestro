import AtelierCore
import SwiftUI

/// Carte du Suivi : part utilisée des limites de chaque IA, telle que les moteurs la donnent, et fenêtre de 5 h de Claude.
struct FenetreQuotaCard: View {
    @Environment(AppModel.self) private var model
    let amorce: AmorceConfig?
    @State private var erreur: String?

    private static let seuilAlerte = 75

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let usages = EngineUsage.summarize(model.releves, now: now)
            VStack(alignment: .leading, spacing: 12) {
                enTete(QuotaEstimator.computeWindow(amorce: amorce, usage: usages, now: now))
                ForEach(usages) { ligne($0, now: now) }
                if let erreur {
                    Text(erreur)
                        .font(.caption)
                        .foregroundStyle(Theme.echec)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .carte(padding: 14)
        }
    }

    private func enTete(_ fenetre: WindowStatus?) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Utilisation des IA", systemImage: "gauge.with.dots.needle.67percent")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)
                if let fenetre {
                    Text("Fenêtre de 5 h : renouvelée dans \(fenetre.remainingFormatted)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.texteDiscret)
                }
            }
            Spacer(minLength: 4)
            Button {
                Task { await actualiser() }
            } label: {
                Group {
                    if model.releveEnCours { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .modifier(PastilleIcone())
            }
            .buttonStyle(.plain)
            .disabled(model.releveEnCours)
            .accessibilityLabel(model.releveEnCours ? "Relevé en cours" : "Actualiser l'utilisation")
            NavigationLink { AmorceView() } label: {
                Image(systemName: "slider.horizontal.3").modifier(PastilleIcone())
            }
            .accessibilityLabel("Configurer l'amorce 5 h")
        }
    }

    private func ligne(_ usage: EngineUsage, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: Theme.icone(pour: usage.engine))
                    .foregroundStyle(Theme.couleur(pour: usage.engine))
                Text(usage.engine.name).foregroundStyle(Theme.texte)
                Spacer(minLength: 4)
                if usage.tokensToday > 0 {
                    Text("\(EngineUsage.formatTokens(usage.tokensToday)) tokens en 24 h")
                        .monospacedDigit()
                        .foregroundStyle(Theme.texteDiscret)
                }
            }
            .font(.caption.weight(.semibold))

            ForEach(usage.windows) { jauge($0, moteur: usage.engine, now: now) }

            Text(note(usage, now: now))
                .font(.caption2)
                .foregroundStyle(usage.isExhausted ? Theme.echec : Theme.texteDiscret)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.fond, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func jauge(_ w: UsageWindow, moteur: Engine, now: Date) -> some View {
        let utilise = w.usedPercent(at: now)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(w.label) : \(utilise) % utilisés")
                    .foregroundStyle(Theme.texte)
                Spacer(minLength: 4)
                if let reset = w.resetsAt, reset > now {
                    Text("repart à zéro \(reset.formatted(w.minutes >= 1440 ? .dateTime.weekday().hour().minute() : .dateTime.hour().minute()))")
                        .foregroundStyle(Theme.texteDiscret)
                }
            }
            .font(.caption2.monospacedDigit().weight(.medium))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.surfaceHaute)
                    Capsule()
                        .fill(utilise >= Self.seuilAlerte ? Theme.echec : Theme.couleur(pour: moteur))
                        .frame(width: geo.size.width * Double(utilise) / 100)
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ usage: EngineUsage, now: Date) -> String {
        if usage.isExhausted { return "Quota gratuit atteint : il se renouvelle à minuit, heure de Californie." }
        if usage.engine == .agy {
            let n = usage.runsToday
            return n == 0 ? "Google ne publie pas le quota gratuit restant." : "\(n) exécution\(n > 1 ? "s" : "") en 24 h. Google ne publie pas le quota restant."
        }
        guard let date = usage.measuredAt else { return "Aucun relevé : touche Actualiser." }
        let auto = model.frequenceReleve > 0 ? ", puis toutes les \(model.frequenceReleve) min" : ""
        return "Relevé \(date.formatted(.relative(presentation: .named)))\(auto)"
    }

    private func actualiser() async {
        erreur = nil
        do {
            try await model.actualiserUtilisation()
        } catch is CancellationError {
        } catch let e as GitHubError where e.status == 404 {
            erreur = "Relevé indisponible : le fichier utilisation.yml n'est pas encore sur GitHub dans le dépôt Maestro."
        } catch {
            erreur = error.localizedDescription
        }
    }
}

private struct PastilleIcone: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.texteDiscret)
            .frame(width: 32, height: 32)
            .background(Theme.surfaceHaute, in: Circle())
            .contentShape(Circle())
    }
}
