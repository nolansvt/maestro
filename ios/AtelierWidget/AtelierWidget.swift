import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Widget Écran d'accueil (Small & Medium)

struct AtelierTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> AtelierEntry {
        AtelierEntry(date: Date(), snapshot: WidgetSnapshotStore.load())
    }

    func getSnapshot(in context: Context, completion: @escaping (AtelierEntry) -> Void) {
        completion(AtelierEntry(date: Date(), snapshot: WidgetSnapshotStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AtelierEntry>) -> Void) {
        let entry = AtelierEntry(date: Date(), snapshot: WidgetSnapshotStore.load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct AtelierEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct AtelierWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AtelierEntry

    private let indigo = Color(red: 0.51, green: 0.55, blue: 0.97)
    private let vert = Color(red: 0.29, green: 0.87, blue: 0.50)
    private let ambre = Color(red: 0.98, green: 0.75, blue: 0.14)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(indigo)
                Text(entry.snapshot.projet)
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                Spacer()
            }

            HStack(spacing: 10) {
                compteur(valeur: entry.snapshot.enCours, libelle: "En cours", couleur: ambre)
                compteur(valeur: entry.snapshot.prPretes, libelle: "PR prêtes", couleur: vert)
            }

            Spacer(minLength: 0)

            if let reset = entry.snapshot.resetDate, reset > Date() {
                HStack(spacing: 5) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(vert)
                    Text("Reset 5 h dans")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(reset, style: .relative)
                        .font(.caption2.monospacedDigit().weight(.bold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            } else {
                Text("Maestro prêt")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .containerBackground(for: .widget) {
            Color(red: 0.05, green: 0.07, blue: 0.10)
        }
        .preferredColorScheme(.dark)
    }

    private func compteur(valeur: Int, libelle: String, couleur: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(valeur)")
                .font(.title2.monospacedDigit().weight(.bold))
                .foregroundStyle(couleur)
            Text(libelle)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct AtelierStatusWidget: Widget {
    let kind = "AtelierStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AtelierTimelineProvider()) { entry in
            AtelierWidgetView(entry: entry)
        }
        .configurationDisplayName("Maestro")
        .description("Tâches en cours, PR prêtes et reset de la fenêtre 5 h.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - Live Activity (Dynamic Island & Écran verrouillé)

struct AtelierLiveActivity: Widget {
    private let indigo = Color(red: 0.51, green: 0.55, blue: 0.97)
    private let ambre = Color(red: 0.98, green: 0.75, blue: 0.14)
    private let vert = Color(red: 0.29, green: 0.87, blue: 0.50)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AtelierActivityAttributes.self) { context in
            // Écran verrouillé
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(context.attributes.projet, systemImage: "sparkles")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(indigo)
                    Spacer()
                    Text(context.state.moteur)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(ambre.opacity(0.2), in: Capsule())
                        .foregroundStyle(ambre)
                }
                Text(context.state.titreTache)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                HStack {
                    Text("\(context.state.enCours) en cours · \(context.state.prPretes) PR prête(s)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let reset = context.state.resetDate, reset > Date() {
                        HStack(spacing: 3) {
                            Text("Reset")
                            Text(reset, style: .relative)
                        }
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(vert)
                    }
                }
            }
            .padding(14)
            .activityBackgroundTint(Color(red: 0.08, green: 0.10, blue: 0.14))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.moteur, systemImage: "bolt.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ambre)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("\(context.state.prPretes) PR")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(vert)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(context.state.titreTache)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if let reset = context.state.resetDate, reset > Date() {
                            Text("Reset fenêtre 5 h : \(reset, style: .relative)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(ambre)
            } compactTrailing: {
                Text("\(context.state.enCours)")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(indigo)
            } minimal: {
                Image(systemName: "sparkles")
                    .foregroundStyle(indigo)
            }
        }
    }
}

@main
struct AtelierWidgetBundle: WidgetBundle {
    var body: some Widget {
        AtelierStatusWidget()
        AtelierLiveActivity()
    }
}
