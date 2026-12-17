import AtelierCore
import SwiftUI

/// Carte en direct dans Suivi : compte à rebours de la fenêtre 5 h Claude + tokens restants estimés par moteur.
struct FenetreQuotaCard: View {
    let amorce: AmorceConfig?
    let runs: [WorkflowRun]
    @State private var detailOuvert = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let fenetre = QuotaEstimator.computeWindow(amorce: amorce, runs: runs, now: now)
            let quotas = QuotaEstimator.estimateQuotas(runs: runs, now: now)

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.action)
                    Text("Fenêtre 5 h & tokens")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.texte)
                    Spacer()
                    if let fenetre {
                        HStack(spacing: 4) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.caption2.weight(.bold))
                            Text("Reset \(fenetre.remainingFormatted)")
                                .font(.caption.monospacedDigit().weight(.bold))
                        }
                        .foregroundStyle(Theme.succes)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Theme.succes.opacity(0.13), in: Capsule())
                    }
                    NavigationLink {
                        AmorceView()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.texteDiscret)
                            .frame(width: 28, height: 28)
                            .background(Theme.surfaceHaute, in: Circle())
                    }
                    .accessibilityLabel("Configurer l'amorce 5 h")
                }

                // Barre de progression de la fenêtre 5 h
                if let fenetre {
                    VStack(alignment: .leading, spacing: 5) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.surfaceHaute)
                                Capsule()
                                    .fill(LinearGradient(colors: [Theme.action, Theme.succes], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(8, geo.size.width * fenetre.progress))
                            }
                        }
                        .frame(height: 6)

                        HStack {
                            Text(fenetre.start, style: .time)
                            Spacer()
                            Text(fenetre.source)
                            Spacer()
                            Text("Reset \(fenetre.reset, style: .time)")
                        }
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.texteDiscret)
                    }
                }

                // Barres de tokens restants estimés par moteur
                HStack(spacing: 8) {
                    ForEach(quotas) { q in
                        let couleur = Theme.couleur(pour: q.engine)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 4) {
                                Image(systemName: Theme.icone(pour: q.engine))
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(couleur)
                                Text(q.engine.name)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.texte)
                                    .lineLimit(1)
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.surfaceHaute)
                                    Capsule()
                                        .fill(q.remainingPercent < 25 ? Theme.echec : couleur)
                                        .frame(width: max(4, geo.size.width * q.remainingRatio))
                                }
                            }
                            .frame(height: 5)

                            HStack {
                                Text("\(q.remainingPercent) %")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(Theme.texte)
                                Spacer()
                                Text("~\(EngineQuotaEstimate.formatTokens(q.estimatedTokensRemaining))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(Theme.texteDiscret)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity)
                        .background(Theme.fond, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { detailOuvert.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(detailOuvert ? "Masquer le détail" : "Estimation basée sur tes runs récents")
                        Image(systemName: detailOuvert ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                    }
                    .font(.caption2)
                    .foregroundStyle(Theme.texteDiscret)
                }
                .buttonStyle(.plain)

                if detailOuvert {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(quotas) { q in
                            HStack {
                                Text("\(q.engine.name) (\(q.windowLabel))")
                                Spacer()
                                Text("\(q.runsInWindow) run\(q.runsInWindow > 1 ? "s" : "") · ~\(EngineQuotaEstimate.formatTokens(q.estimatedTokensUsed)) / \(EngineQuotaEstimate.formatTokens(q.estimatedTokensCapacity))")
                                    .monospacedDigit()
                            }
                            .font(.caption2)
                            .foregroundStyle(Theme.texteDiscret)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .carte(padding: 14)
        }
    }
}
