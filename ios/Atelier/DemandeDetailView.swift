import AtelierCore
import SwiftUI

/// Écran de détail d'une demande Atelier ou d'une PR externe : résumé, fichiers modifiés, diff et merge.
struct DemandeDetailView: View {
    enum Cible {
        case demande(AgentRequest)
        case pullExterne(ExternalPullRequest)

        var titre: String {
            switch self {
            case .demande(let d): d.title
            case .pullExterne(let p): p.title
            }
        }

        var numeroAffiche: String {
            switch self {
            case .demande(let d): "#\(d.number)"
            case .pullExterne(let p): "PR #\(p.number)"
            }
        }
    }

    @Environment(AppModel.self) private var model
    let cible: Cible
    let onChangement: () -> Void

    @State private var chargement = Chargement<RequestDetail>.enCours
    @State private var preview: PreviewContent?
    @State private var jobs: [WorkflowJob] = []
    @State private var logsTexte: String?
    @State private var logsOuverts = false
    @State private var fichiersOuverts: Set<String> = []
    @State private var methodeMerge = MethodeMerge.squash
    @State private var confirmerMerge = false
    @State private var confirmerFermeture = false
    @State private var occupe = false
    @State private var erreurAction: Error?
    @State private var toast: String?
    @State private var succesCount = 0
    @State private var ouvrirSuite = false

    enum MethodeMerge: String, CaseIterable, Identifiable {
        case squash, merge, rebase
        var id: String { rawValue }
        var nom: String {
            switch self {
            case .squash: "Squash & merge"
            case .merge: "Merge commit"
            case .rebase: "Rebase & merge"
            }
        }
    }

    var body: some View {
        Group {
            switch chargement {
            case .enCours:
                ProgressView("Chargement des détails…")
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
        .navigationTitle(cible.numeroAffiche)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let url = lienGitHub {
                ToolbarItem(placement: .topBarTrailing) {
                    Link(destination: url) {
                        Image(systemName: "safari")
                    }
                    .accessibilityLabel("Ouvrir sur GitHub")
                }
            }
        }
        .safeAreaInset(edge: .top) {
            if let toast {
                ToastConfirmation(texte: toast)
            }
        }
        .animation(.easeOut(duration: 0.22), value: toast)
        .sensoryFeedback(.success, trigger: succesCount)
        .sensoryFeedback(.error, trigger: erreurAction != nil) { _, nouveau in nouveau }
        .sheet(isPresented: $ouvrirSuite, onDismiss: {
            onChangement()
            Task { await charger() }
        }) {
            if case .demande(let d) = cible {
                SuiteView(demande: d)
            }
        }
        .task { await charger() }
    }

    private var lienGitHub: URL? {
        switch cible {
        case .demande(let d):
            if let pr = d.prURL { return pr }
            if let projet = model.projet { return URL(string: "https://github.com/\(projet)/issues/\(d.number)") }
            return nil
        case .pullExterne(let p):
            return p.url
        }
    }

    private func contenu(_ detail: RequestDetail) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Espace.m) {
                carteEnTete(detail.pull, avecTexte: comptesRendus(detail).allSatisfy { $0.summary == nil })

                if let erreurAction {
                    ErreurView(erreur: erreurAction)
                }

                if let pr = detail.pull {
                    sectionActionsPR(pr)
                } else if case .demande(let d) = cible, d.state != .enCours {
                    Button {
                        ouvrirSuite = true
                    } label: {
                        Label("Continuer cette demande", systemImage: "arrow.turn.up.right")
                    }
                    .buttonStyle(BoutonPrincipal())
                }

                let rapports = comptesRendus(detail)
                if !rapports.isEmpty {
                    TravailIASection(rapports: rapports)
                }

                if let preview {
                    PreviewCardView(preview: preview)
                }

                if !jobs.isEmpty {
                    sectionDiagnosticRun
                }

                let repris = Set(rapports.filter(\.replacesComment).map(\.id))
                let commentaires = detail.comments.filter { !repris.contains($0.id) && !$0.visibleBody.isEmpty }
                if !commentaires.isEmpty {
                    sectionCommentaires(commentaires)
                }

                if let pr = detail.pull, !pr.files.isEmpty {
                    FichiersModifies(fichiers: pr.files, ouverts: $fichiersOuverts)
                }
            }
            .padding(Theme.Espace.m)
        }
        .refreshable { await charger() }
    }

    /// Une PR faite hors de l'app n'a pas de compte rendu.
    private func comptesRendus(_ detail: RequestDetail) -> [WorkReport] {
        guard case .demande = cible else { return [] }
        return WorkReport.build(comments: detail.comments, pull: detail.pull)
    }

    // MARK: En-tête

    /// Sans `avecTexte`, le texte de la PR est déjà repris dans « Ce que Claude a fait ».
    private func carteEnTete(_ pr: PullDetails?, avecTexte: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                switch cible {
                case .demande(let d):
                    BadgeEtat(etat: d.state)
                    if let moteur = d.engine { BadgeMoteur(moteur: moteur) }
                case .pullExterne:
                    if let pr {
                        badgeEtatPR(pr)
                    }
                }
                Spacer(minLength: 4)
                if let pr {
                    Text("PR #\(pr.number)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.texteDiscret)
                }
            }

            Text(cible.titre)
                .font(.titre(.title3))
                .foregroundStyle(Theme.texte)
                .fixedSize(horizontal: false, vertical: true)

            if let pr {
                if let head = pr.headBranch, let base = pr.baseBranch {
                    HStack(spacing: 6) {
                        Text(head)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Theme.surfaceHaute, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.semibold))
                        Text(base)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Theme.surfaceHaute, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.texteDiscret)
                    .lineLimit(1)
                }

                HStack(spacing: 12) {
                    Label("\(pr.changedFiles) fichier\(pr.changedFiles > 1 ? "s" : "")", systemImage: "doc.text")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.texteDiscret)
                    Text("+\(pr.additions)")
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundStyle(Theme.succes)
                    Text("−\(pr.deletions)")
                        .font(.caption.monospaced().weight(.bold))
                        .foregroundStyle(Theme.echec)
                    Spacer()
                }
                .padding(.top, 2)

                if avecTexte, !pr.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Divider()
                    Text(pr.body.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.callout)
                        .foregroundStyle(Theme.texteDiscret)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .carte()
    }

    private func badgeEtatPR(_ pr: PullDetails) -> some View {
        let (libelle, icone, couleur): (String, String, Color) = if pr.isMerged {
            ("Mergée", "checkmark.circle.fill", Theme.codex)
        } else if pr.isOpen {
            ("Ouverte", "arrow.triangle.pull", Theme.succes)
        } else {
            ("Fermée", "xmark.circle.fill", Theme.texteDiscret)
        }
        return HStack(spacing: 5) {
            Image(systemName: icone).font(.caption.weight(.semibold))
            Text(libelle)
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(couleur)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(couleur.opacity(0.13), in: Capsule())
    }

    // MARK: Actions PR (Merge / Fermer / Continuer)

    @ViewBuilder
    private func sectionActionsPR(_ pr: PullDetails) -> some View {
        if pr.isMerged {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title3)
                    .foregroundStyle(Theme.codex)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pull request mergée")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.texte)
                    Text("Les changements sont intégrés dans \(pr.baseBranch ?? "la branche principale").")
                        .font(.caption)
                        .foregroundStyle(Theme.texteDiscret)
                }
                Spacer()
            }
            .padding(14)
            .background(Theme.codex.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous).strokeBorder(Theme.codex.opacity(0.25), lineWidth: 1))
            // Mergé n'est pas encore en ligne : la mise à jour du site est à un appui.
            if let projet = model.projet { CommandesCard(projet: projet) }
        } else if pr.isOpen {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        confirmerMerge = true
                    } label: {
                        if occupe {
                            HStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text("Merge en cours…")
                            }
                        } else {
                            Label("Merger la PR", systemImage: "arrow.triangle.merge")
                        }
                    }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(Color.white)
                    .background(Theme.succes.opacity(occupe ? 0.6 : 1), in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                    .disabled(occupe)

                    Menu {
                        Picker("Méthode", selection: $methodeMerge) {
                            ForEach(MethodeMerge.allCases) { m in
                                Text(m.nom).tag(m)
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundStyle(Theme.texte)
                            .frame(width: 50, height: 50)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
                    }
                    .accessibilityLabel("Méthode de merge : \(methodeMerge.nom)")
                }

                HStack(spacing: 10) {
                    if case .demande = cible {
                        Button {
                            ouvrirSuite = true
                        } label: {
                            Label("Continuer", systemImage: "arrow.turn.up.right")
                        }
                        .buttonStyle(BoutonSecondaire())
                        .disabled(occupe)
                    }

                    Button(role: .destructive) {
                        confirmerFermeture = true
                    } label: {
                        Label("Fermer la PR", systemImage: "xmark.circle")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .foregroundStyle(Theme.echec)
                            .background(Theme.echec.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.echec.opacity(0.25), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(occupe)
                }
            }
            .confirmationDialog("Merger la PR #\(pr.number) ?", isPresented: $confirmerMerge, titleVisibility: .visible) {
                Button("\(methodeMerge.nom)") { Task { await merger(pr) } }
            } message: {
                Text("Les modifications de \(pr.headBranch ?? "cette branche") seront fusionnées dans \(pr.baseBranch ?? "main").")
            }
            .confirmationDialog("Fermer la PR #\(pr.number) sans merger ?", isPresented: $confirmerFermeture, titleVisibility: .visible) {
                Button("Fermer la PR", role: .destructive) { Task { await fermer(pr) } }
            } message: {
                Text("La branche reste disponible sur GitHub si tu veux la rouvrir plus tard.")
            }
        }
    }

    // MARK: Commentaires

    private func sectionCommentaires(_ comments: [IssueComment]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Activité")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.texteDiscret)
                .textCase(.uppercase)
                .padding(.horizontal, 4)

            ForEach(comments) { c in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: c.author.contains("bot") ? "sparkles" : "person.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(c.author.contains("bot") ? Theme.action : Theme.texteDiscret)
                        Text(c.author)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.texte)
                        Spacer()
                        if let date = c.createdAt {
                            Text(date, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(Theme.texteDiscret)
                        }
                    }
                    TexteMarkdown(texte: c.visibleBody)
                }
                .carte(padding: 14)
            }
        }
    }

    // MARK: Diagnostic du run & logs

    private var sectionDiagnosticRun: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Diagnostic du run", systemImage: "terminal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)
                Spacer()
                if let logs = logsTexte {
                    Button {
                        UIPasteboard.general.string = logs
                        afficherToast("Logs copiés")
                    } label: {
                        Label("Copier", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.action)
                    }
                }
            }

            ForEach(jobs) { job in
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(job.steps) { step in
                        let (icone, couleur): (String, Color) = switch step.conclusion {
                        case "success": ("checkmark.circle.fill", Theme.succes)
                        case "failure": ("xmark.octagon.fill", Theme.echec)
                        default: (step.status == "in_progress" ? "bolt.circle.fill" : "circle", Theme.enCours)
                        }
                        HStack(spacing: 8) {
                            Image(systemName: icone)
                                .font(.caption)
                                .foregroundStyle(couleur)
                            Text(step.name)
                                .font(.footnote.weight(step.conclusion == "failure" ? .semibold : .regular))
                                .foregroundStyle(step.conclusion == "failure" ? Theme.echec : Theme.texte)
                            Spacer()
                        }
                    }
                }
            }

            if let logs = logsTexte {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { logsOuverts.toggle() }
                } label: {
                    HStack {
                        Text(logsOuverts ? "Masquer les logs" : "Voir les dernières lignes de log")
                        Spacer()
                        Image(systemName: logsOuverts ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.action)
                    .padding(.top, 2)
                }
                .buttonStyle(.plain)

                if logsOuverts {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(logs)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.texte)
                            .padding(10)
                    }
                    .background(Theme.fond, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
                }
            }
        }
        .carte()
    }

    // MARK: Actions réseau

    private func charger() async {
        guard let projet = model.projet else { return }
        if case .pret = chargement {} else { chargement = .enCours }
        do {
            let detail: RequestDetail
            switch cible {
            case .demande(let d):
                detail = try await model.github.getRequestDetail(projet, issueNumber: d.number, prNumber: d.prNumber)
            case .pullExterne(let p):
                let pull = try await model.github.getPullDetail(projet, prNumber: p.number)
                detail = RequestDetail(comments: [], pull: pull)
            }
            chargement = .pret(detail)
            if let pr = detail.pull {
                // Un aperçu en échec n'empêche pas de relire et de merger la PR.
                do {
                    preview = try await model.github.buildPreview(projet, pr: pr, comments: detail.comments)
                } catch is CancellationError {
                } catch {
                    erreurAction = error
                }
            }
            // Charge les jobs et logs du run associé (surtout utile en cas d'échec ou en cours)
            if case .demande(let d) = cible, (d.state == .echec || d.state == .enCours),
               let runs = try? await model.github.listWorkflowRuns(projet, limit: 15),
               let match = runs.first(where: { $0.belongs(to: d) }) {
                let loadedJobs = (try? await model.github.listRunJobs(projet, runId: match.id)) ?? []
                jobs = loadedJobs
                if let failedJob = loadedJobs.first(where: { $0.conclusion == "failure" }) ?? loadedJobs.first {
                    let tail = try? await model.github.fetchJobLogsTail(projet, jobId: failedJob.id)
                    if let tail, !tail.isEmpty {
                        logsTexte = tail
                        if d.state == .echec { logsOuverts = true }
                    }
                }
            }
            // Déplie automatiquement le premier fichier si la PR est petite
            if fichiersOuverts.isEmpty, let first = detail.pull?.files.first?.filename, (detail.pull?.files.count ?? 0) <= 3 {
                fichiersOuverts.insert(first)
            }
        } catch {
            chargement = .erreur(error)
        }
    }

    private func merger(_ pr: PullDetails) async {
        guard let projet = model.projet else { return }
        occupe = true
        erreurAction = nil
        defer { occupe = false }
        do {
            try await model.github.mergePull(projet, number: pr.number, method: methodeMerge.rawValue)
            succesCount += 1
            afficherToast("PR #\(pr.number) mergée")
            onChangement()
            await charger()
        } catch {
            erreurAction = error
        }
    }

    private func fermer(_ pr: PullDetails) async {
        guard let projet = model.projet else { return }
        occupe = true
        erreurAction = nil
        defer { occupe = false }
        do {
            try await model.github.closePull(projet, number: pr.number)
            succesCount += 1
            afficherToast("PR #\(pr.number) fermée")
            onChangement()
            await charger()
        } catch {
            erreurAction = error
        }
    }

    private func afficherToast(_ message: String) {
        toast = message
        AccessibilityNotification.Announcement(message).post()
        Task {
            try? await Task.sleep(for: .seconds(3.2))
            if toast == message { toast = nil }
        }
    }
}
