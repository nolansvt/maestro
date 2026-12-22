import AtelierCore
import SwiftUI

/// Un commit lu dans l'app : message, fichiers modifiés et diff.
struct CommitDetailView: View {
    @Environment(AppModel.self) private var model
    let commit: RepoCommit
    @State private var chargement = Chargement<CommitDetail>.enCours
    @State private var ouverts: Set<String> = []

    var body: some View {
        Group {
            switch chargement {
            case .enCours:
                ProgressView("Chargement du commit…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .erreur(let e):
                ScrollView {
                    ErreurView(erreur: e) { Button("Réessayer") { Task { await charger() } } }
                        .padding()
                }
            case .pret(let detail):
                contenu(detail)
            }
        }
        .background(Theme.fond)
        .navigationTitle(commit.shortSha)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let url = commit.url {
                ToolbarItem(placement: .topBarTrailing) {
                    Link(destination: url) { Image(systemName: "safari") }
                        .accessibilityLabel("Ouvrir sur GitHub")
                }
            }
        }
        .task { await charger() }
    }

    private func contenu(_ detail: CommitDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Espace.m) {
                carteMessage(detail)
                if detail.files.isEmpty {
                    Text("Ce commit ne modifie aucun fichier.")
                        .font(.footnote)
                        .foregroundStyle(Theme.texteDiscret)
                } else {
                    FichiersModifies(fichiers: detail.files, ouverts: $ouverts)
                }
            }
            .padding(Theme.Espace.m)
        }
        .refreshable { await charger() }
    }

    private func carteMessage(_ detail: CommitDetail) -> some View {
        let lignes = detail.message.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let corps = lignes.count > 1 ? lignes[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return VStack(alignment: .leading, spacing: 10) {
            Text(lignes.first ?? "")
                .font(.titre(.title3))
                .foregroundStyle(Theme.texte)
                .fixedSize(horizontal: false, vertical: true)
            if !corps.isEmpty {
                Text(corps)
                    .font(.callout)
                    .foregroundStyle(Theme.texteDiscret)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Label(detail.author, systemImage: "person.circle.fill")
                    .foregroundStyle(Theme.texteDiscret)
                    .lineLimit(1)
                if let date = detail.date {
                    Text(date, format: .dateTime.day().month().hour().minute())
                        .foregroundStyle(Theme.texteDiscret)
                }
                Spacer(minLength: 4)
                Text("+\(detail.additions)").foregroundStyle(Theme.succes)
                Text("−\(detail.deletions)").foregroundStyle(Theme.echec)
            }
            .font(.caption.weight(.medium))
        }
        .carte()
    }

    private func charger() async {
        guard let projet = model.projet else { return }
        do {
            let detail = try await model.github.getCommitDetail(projet, sha: commit.sha)
            chargement = .pret(detail)
            if ouverts.isEmpty, detail.files.count <= 3 { ouverts = Set(detail.files.prefix(1).map(\.filename)) }
        } catch is CancellationError {
        } catch {
            chargement = .erreur(error)
        }
    }
}
