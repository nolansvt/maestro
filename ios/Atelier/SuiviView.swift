import AtelierCore
import SwiftUI

struct SuiviView: View {
    @Environment(AppModel.self) private var model
    @State private var chargement = Chargement<ProjectActivity>.enCours
    @State private var runsRecents: [WorkflowRun] = []
    @State private var amorceConfig: AmorceConfig?
    @State private var runAAnnuler: WorkflowRun?
    @State private var suite: AgentRequest?

    private var runsActifs: [WorkflowRun] { runsRecents.filter(\.isActive) }
    @State private var vue = VueSuivi.demandes
    @State private var filtre = FiltreSuivi.toutes
    @State private var filtreGit = FiltreGit.tout
    /// Change à chaque relance voulue (Réessayer, actualisation, suite envoyée) : relance le suivi.
    @State private var tour = 0

    enum VueSuivi: String, CaseIterable, Identifiable {
        case demandes, git
        var id: String { rawValue }
        var nom: String { self == .demandes ? "Demandes" : "Activité Git" }
        var icone: String { self == .demandes ? "sparkles" : "arrow.triangle.branch" }
    }

    enum FiltreSuivi: String, CaseIterable, Identifiable {
        case toutes, enCours, pretes, echecs
        var id: String { rawValue }
        var nom: String {
            switch self {
            case .toutes: "Toutes"
            case .enCours: "En cours"
            case .pretes: "PR prêtes"
            case .echecs: "Échecs"
            }
        }
        func correspond(_ d: AgentRequest) -> Bool {
            switch self {
            case .toutes: true
            case .enCours: d.state == .enCours || d.state == .enAttente
            case .pretes: d.state == .prPrete
            case .echecs: d.state == .echec
            }
        }
    }

    enum FiltreGit: String, CaseIterable, Identifiable {
        case tout, horsApp, commits, prs
        var id: String { rawValue }
        var nom: String {
            switch self {
            case .tout: "Tout"
            case .horsApp: "Hors-app"
            case .commits: "Commits"
            case .prs: "PRs"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasToken {
                    SansJeton(pour: "suivre tes demandes")
                } else if model.projet == nil {
                    SansProjet()
                } else {
                    contenu
                }
            }
            .navigationTitle("Suivi")
            .background(Theme.fond)
            .toolbar {
                if model.hasToken && model.projet != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        SelecteurProjet()
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            model.onglet = .demande
                        } label: {
                            Image(systemName: "square.and.pencil")
                        }
                        .accessibilityLabel("Nouvelle demande")
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                if let annonce = model.annonce {
                    ToastConfirmation(texte: annonce)
                }
            }
            .animation(.easeOut(duration: 0.25), value: model.annonce)
        }
        .sheet(item: $suite, onDismiss: { tour += 1 }) { demande in SuiteView(demande: demande) }
        .confirmationDialog(
            "Annuler l'exécution en cours ?",
            isPresented: Binding(get: { runAAnnuler != nil }, set: { if !$0 { runAAnnuler = nil } }),
            titleVisibility: .visible
        ) {
            if let run = runAAnnuler {
                Button("Annuler le run", role: .destructive) {
                    runAAnnuler = nil
                    Task { await annulerRun(run) }
                }
            }
        } message: {
            Text("Le job GitHub Actions « \(runAAnnuler?.name ?? "") » sera interrompu.")
        }
        .task(id: Cle(projet: model.projet, tour: tour)) { await suivre() }
    }

    @ViewBuilder private var contenu: some View {
        switch chargement {
        case .enCours:
            ProgressView("Chargement du suivi…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .erreur(let e):
            ScrollView {
                ErreurView(erreur: e) { Button("Réessayer") { tour += 1 } }
                    .padding()
            }
        case .pret(let activite):
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let projet = model.projet {
                        ApercuProjetCard(projet: projet, activite: activite, tour: tour)
                            .id(projet)
                        // Le site vient peut-être de changer : l'aperçu se recharge.
                        CommandesCard(projet: projet) { tour += 1 }
                            .id("commandes-\(projet)")
                    }

                    selecteurVue(activite)

                    switch vue {
                    case .demandes:
                        contenuDemandes(activite.requests)
                    case .git:
                        contenuGit(commits: activite.commits, prs: activite.externalPRs)
                    }
                }
                .padding(Theme.Espace.m)
            }
            .refreshable {
                await charger()
                await model.chargerUtilisation()
                tour += 1
            }
        }
    }

    private func selecteurVue(_ activite: ProjectActivity) -> some View {
        HStack(spacing: 6) {
            ForEach(VueSuivi.allCases) { onglet in
                let actif = vue == onglet
                let compte = onglet == .demandes
                    ? activite.requests.count
                    : activite.commits.count + activite.externalPRs.count
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { vue = onglet }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: onglet.icone)
                            .font(.caption.weight(.semibold))
                        Text(onglet.nom)
                            .font(.subheadline.weight(.semibold))
                        if compte > 0 {
                            Text("\(compte)")
                                .font(.caption2.weight(.bold))
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    actif ? Theme.action.opacity(0.14) : Theme.surfaceHaute,
                                    in: Capsule()
                                )
                        }
                    }
                    .foregroundStyle(actif ? Theme.action : Theme.texteDiscret)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        actif ? Theme.surface : Color.clear,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(actif ? Theme.trait : Color.clear, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Theme.surfaceHaute.opacity(0.85), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    // MARK: Demandes Atelier

    @ViewBuilder
    private func contenuDemandes(_ demandes: [AgentRequest]) -> some View {
        FenetreQuotaCard(amorce: amorceConfig)

        if !runsActifs.isEmpty {
            ForEach(runsActifs) { run in
                carteRunActif(run)
            }
        }

        if demandes.isEmpty {
            ContentUnavailableView {
                Label("Aucune demande", systemImage: "tray")
            } description: {
                Text("Les demandes que tu envoies pour \(model.projet?.partiesDepot.nom ?? "ce projet") apparaissent ici.")
            } actions: {
                Button("Écrire une demande") { model.onglet = .demande }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, Theme.Espace.l)
        } else {
            let filtrees = demandes.filter { filtre.correspond($0) }
            barreFiltres(demandes)

            if filtrees.isEmpty {
                ContentUnavailableView(
                    "Rien ici",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("Aucune demande dans « \(filtre.nom) ».")
                )
                .padding(.top, Theme.Espace.xl)
            } else {
                ForEach(filtrees) { carteDemande($0) }
            }
        }
    }

    private func barreFiltres(_ demandes: [AgentRequest]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FiltreSuivi.allCases) { f in
                    let compte = demandes.filter { f.correspond($0) }.count
                    let actif = filtre == f
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            filtre = f
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(f.nom)
                            if compte > 0 {
                                Text("\(compte)")
                                    .font(.caption2.weight(.bold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(
                                        actif ? Color.white.opacity(0.22) : Theme.surfaceHaute,
                                        in: Capsule()
                                    )
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(actif ? Theme.surAction : Theme.texte)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(actif ? Theme.actionFond : Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(actif ? Color.clear : Theme.trait, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 2)
        }
    }

    private func carteDemande(_ d: AgentRequest) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                DemandeDetailView(cible: .demande(d)) { tour += 1 }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        BadgeEtat(etat: d.state)
                        if let moteur = d.engine { BadgeMoteur(moteur: moteur) }
                        Spacer(minLength: 4)
                        Text("#\(d.number)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.texteDiscret)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.texteDiscret.opacity(0.7))
                    }

                    Text(d.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.texte)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if let resume = d.summary {
                        Text(TexteMarkdown.condense(resume))
                            .font(.footnote)
                            .foregroundStyle(Theme.texteDiscret)
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                            .accessibilityLabel("Ce que l'IA a fait : \(resume)")
                    }
                }
            }
            .buttonStyle(.plain)

            if d.prNumber != nil || d.prURL != nil || d.state != .enCours {
                HStack(spacing: 10) {
                    if d.prNumber != nil {
                        NavigationLink {
                            DemandeDetailView(cible: .demande(d)) { tour += 1 }
                        } label: {
                            Label("Revoir la PR", systemImage: "arrow.triangle.pull")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.surAction)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Theme.succes, in: RoundedRectangle(cornerRadius: Theme.Rayon.puce, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    } else if let pr = d.prURL {
                        Link(destination: pr) {
                            Label("Voir la PR", systemImage: "arrow.triangle.pull")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.surAction)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Theme.succes, in: RoundedRectangle(cornerRadius: Theme.Rayon.puce, style: .continuous))
                        }
                    }
                    if d.state != .enCours {
                        Button {
                            suite = d
                        } label: {
                            Label("Continuer", systemImage: "arrow.turn.up.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.texte)
                                .frame(maxWidth: (d.prNumber == nil && d.prURL == nil) ? .infinity : nil)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Theme.surfaceHaute, in: RoundedRectangle(cornerRadius: Theme.Rayon.puce, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
        }
        .carte()
    }

    // MARK: Activité Git (commits & PRs hors-app)

    @ViewBuilder
    private func contenuGit(commits: [RepoCommit], prs: [ExternalPullRequest]) -> some View {
        if commits.isEmpty && prs.isEmpty {
            ContentUnavailableView(
                "Aucune activité Git",
                systemImage: "arrow.triangle.branch",
                description: Text("Les commits et pull requests de \(model.projet?.partiesDepot.nom ?? "ce projet") apparaîtront ici.")
            )
            .padding(.top, Theme.Espace.l)
        } else {
            let commitsFiltres: [RepoCommit] = switch filtreGit {
            case .tout, .commits: commits
            case .horsApp: commits.filter { !$0.isFromAgent }
            case .prs: []
            }
            let prsFiltrees: [ExternalPullRequest] = switch filtreGit {
            case .tout, .horsApp, .prs: prs
            case .commits: []
            }

            barreFiltresGit(commits: commits, prs: prs)

            if prsFiltrees.isEmpty && commitsFiltres.isEmpty {
                ContentUnavailableView(
                    "Rien dans ce filtre",
                    systemImage: "line.3.horizontal.decrease.circle",
                    description: Text("Aucun élément dans « \(filtreGit.nom) ».")
                )
                .padding(.top, Theme.Espace.xl)
            } else {
                if !prsFiltrees.isEmpty {
                    Text("Pull requests hors-app")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.texteDiscret)
                        .textCase(.uppercase)
                        .padding(.horizontal, 4)

                    ForEach(prsFiltrees) { cartePRExterne($0) }
                }

                if !commitsFiltres.isEmpty {
                    Text("Commits récents")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.texteDiscret)
                        .textCase(.uppercase)
                        .padding(.horizontal, 4)
                        .padding(.top, prsFiltrees.isEmpty ? 0 : 4)

                    ForEach(commitsFiltres) { carteCommit($0) }
                }
            }
        }
    }

    private func barreFiltresGit(commits: [RepoCommit], prs: [ExternalPullRequest]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(FiltreGit.allCases) { f in
                    let compte: Int = switch f {
                    case .tout: commits.count + prs.count
                    case .horsApp: commits.filter { !$0.isFromAgent }.count + prs.count
                    case .commits: commits.count
                    case .prs: prs.count
                    }
                    let actif = filtreGit == f
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { filtreGit = f }
                    } label: {
                        HStack(spacing: 6) {
                            Text(f.nom)
                            if compte > 0 {
                                Text("\(compte)")
                                    .font(.caption2.weight(.bold))
                                    .monospacedDigit()
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(
                                        actif ? Color.white.opacity(0.22) : Theme.surfaceHaute,
                                        in: Capsule()
                                    )
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(actif ? Theme.surAction : Theme.texte)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(actif ? Theme.actionFond : Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(actif ? Color.clear : Theme.trait, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 2)
        }
    }

    private func cartePRExterne(_ pr: ExternalPullRequest) -> some View {
        let (libelle, couleur): (String, Color) = switch pr.state {
        case "merged": ("Mergée", Theme.codex)
        case "open": ("Ouverte", Theme.succes)
        default: ("Fermée", Theme.texteDiscret)
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.triangle.pull")
                        .font(.caption.weight(.semibold))
                    Text(libelle)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(couleur)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(couleur.opacity(0.13), in: Capsule())

                Text("Hors-app")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.surfaceHaute, in: Capsule())

                Spacer(minLength: 4)

                Text("#\(pr.number)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.texteDiscret)
            }

            Text(pr.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.texte)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                if let branch = pr.branch {
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.texteDiscret)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let date = pr.updatedAt {
                    Text(date, style: .relative)
                        .font(.caption)
                        .foregroundStyle(Theme.texteDiscret)
                }
            }

            NavigationLink {
                DemandeDetailView(cible: .pullExterne(pr)) { tour += 1 }
            } label: {
                Label("Revoir & merger", systemImage: "doc.text.magnifyingglass")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.action)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(Theme.action.opacity(0.1), in: RoundedRectangle(cornerRadius: Theme.Rayon.puce, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .carte()
    }

    private func carteCommit(_ commit: RepoCommit) -> some View {
        let contenuCarte = VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(commit.shortSha)
                    .font(.caption.monospaced().weight(.semibold))
                    .foregroundStyle(Theme.action)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Theme.action.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                if commit.isFromAgent {
                    Label("Agent", systemImage: "sparkles")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.agy)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Theme.agy.opacity(0.12), in: Capsule())
                } else {
                    Label("Hors-app", systemImage: "laptopcomputer")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.texteDiscret)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Theme.surfaceHaute, in: Capsule())
                }

                Spacer(minLength: 4)

                if let date = commit.date {
                    Text(date, style: .relative)
                        .font(.caption)
                        .foregroundStyle(Theme.texteDiscret)
                }

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret.opacity(0.7))
            }

            Text(commit.message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.texte)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 5) {
                Image(systemName: "person.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.texteDiscret)
                Text(commit.author)
                    .font(.caption)
                    .foregroundStyle(Theme.texteDiscret)
            }
        }
        .carte(padding: 14)

        return NavigationLink { CommitDetailView(commit: commit) } label: { contenuCarte }
            .buttonStyle(.plain)
    }

    private func carteRunActif(_ run: WorkflowRun) -> some View {
        HStack(spacing: 12) {
            PointPulsant(couleur: Theme.enCours)
            VStack(alignment: .leading, spacing: 2) {
                Text(run.displayTitle ?? run.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.texte)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let branch = run.headBranch {
                        Text(branch)
                            .font(.caption.monospaced())
                            .foregroundStyle(Theme.texteDiscret)
                            .lineLimit(1)
                    }
                    if let date = run.createdAt {
                        Text("·")
                            .foregroundStyle(Theme.texteDiscret)
                        Text(date, style: .relative)
                            .font(.caption)
                            .foregroundStyle(Theme.texteDiscret)
                    }
                }
            }
            Spacer(minLength: 6)
            Button("Annuler") {
                runAAnnuler = run
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.echec)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.echec.opacity(0.1), in: Capsule())
        }
        .padding(14)
        .background(Theme.enCours.opacity(0.08), in: RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.carte, style: .continuous).strokeBorder(Theme.enCours.opacity(0.28), lineWidth: 1))
    }

    private func annulerRun(_ run: WorkflowRun) async {
        guard let projet = model.projet else { return }
        do {
            try await model.github.cancelWorkflowRun(projet, runId: run.id)
            model.annoncer("Run annulé : \(run.name)")
            tour += 1
        } catch {
            model.annoncer("Impossible d'annuler le run")
        }
    }

    private struct Cle: Equatable { let projet: String?; let tour: Int }

    /// Charge l'activité complète, les runs récents et le planning d'amorce ; notifie et met à jour le widget/Live Activity.
    private func charger() async {
        guard let projet = model.projet else { return }
        do {
            async let activiteReq = model.github.listActivity(projet)
            async let runsReq = try? model.github.listWorkflowRuns(projet, limit: 20)
            let activite = try await activiteReq
            let runs = await runsReq ?? []
            if amorceConfig == nil, let owner = try? await model.github.me(),
               let cfg = try? await model.github.readJSON("\(owner)/\(model.github.atelierRepo)", path: "atelier.config.json") {
                amorceConfig = AmorceConfig(from: cfg.data)
            }
            if !Task.isCancelled, model.projet == projet {
                runsRecents = runs
                chargement = .pret(activite)
                let terminees = await model.constater(activite.requests, projet: projet)
                // Chaque exécution terminée laisse un relevé d'utilisation.
                if !model.utilisationLue || !terminees.isEmpty { await model.chargerUtilisation() }
                let fenetre = QuotaEstimator.computeWindow(amorce: amorceConfig, usage: EngineUsage.summarize(model.releves))
                await model.publier(activite.requests, projet: projet, reset: fenetre?.reset)
            }
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled, model.projet == projet { chargement = .erreur(error) }
        }
    }

    private static let delaiDemarrage: TimeInterval = 3 * 60
    private var suiteEnDemarrage: Bool {
        model.derniereSuite.map { Date().timeIntervalSince($0) < Self.delaiDemarrage } ?? false
    }

    /// Charge, puis actualise tant qu'une demande avance : toutes les 20 s, plus espacé après une erreur.
    private func suivre() async {
        if case .pret = chargement {} else { chargement = .enCours }
        await charger()
        var attente = 20.0
        while !Task.isCancelled {
            switch chargement {
            case .pret(let act) where !act.requests.contains(where: \.state.avance) && !suiteEnDemarrage: return
            case .erreur: attente = min(attente * 2, 300)
            default: attente = 20
            }
            try? await Task.sleep(for: .seconds(attente))
            if !Task.isCancelled, suite == nil { await charger() }
        }
    }
}
