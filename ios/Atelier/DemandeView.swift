import AtelierCore
import PhotosUI
import SwiftUI
import UIKit

struct DemandeView: View {
    @Environment(AppModel.self) private var model
    @State private var occupe = false
    @State private var erreur: Error?
    @State private var reponse = ""
    @State private var envois = 0
    @State private var confirmerRecommencer = false
    @State private var gererModeles = false
    @State private var photoSelection: PhotosPickerItem?
    @State private var dictee = SpeechRecognizer()
    @State private var texteAvantDictee = ""
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasToken {
                    SansJeton(pour: "envoyer une demande")
                } else if model.projet == nil {
                    SansProjet()
                } else if model.brouillon.etape == .questions {
                    ecranQuestions
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Espace.m) {
                            barreEtapes
                            switch model.brouillon.etape {
                            case .ecrire:
                                ecrire
                            case .ticket:
                                TicketView(
                                    occupe: $occupe,
                                    erreur: $erreur,
                                    retourIdee: {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            model.brouillon.etape = .ecrire
                                            erreur = nil
                                        }
                                    },
                                    envoyer: { lancer { await envoyer() } }
                                )
                            case .questions:
                                EmptyView()
                            }
                        }
                        .padding(Theme.Espace.m)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .background(Theme.fond)
                }
            }
            .navigationTitle("Demande")
            .toolbar {
                if model.hasToken && model.projet != nil {
                    ToolbarItem(placement: .topBarLeading) {
                        SelecteurProjet()
                    }
                }
                if model.brouillon.etape != .ecrire {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Recommencer", role: .destructive) { confirmerRecommencer = true }
                            .disabled(occupe)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Terminé") { focus = false }
                        .fontWeight(.semibold)
                }
            }
        }
        .sheet(isPresented: $gererModeles) {
            ModelesDemandeSheet()
        }
        .onChange(of: photoSelection) { _, item in
            guard let item else { return }
            Task {
                if let raw = try? await item.loadTransferable(type: Data.self) {
                    if let uiImage = UIImage(data: raw), let jpeg = uiImage.jpegData(compressionQuality: 0.72) {
                        model.brouillon.imageJointe = jpeg
                    } else {
                        model.brouillon.imageJointe = raw
                    }
                }
                photoSelection = nil
            }
        }
        .onDisappear { dictee.arreter() }
        .confirmationDialog("Effacer cette demande ?", isPresented: $confirmerRecommencer, titleVisibility: .visible) {
            Button("Effacer la demande", role: .destructive) { recommencer() }
        } message: {
            Text("Le texte, les réponses et l'issue proposée seront perdus.")
        }
        .sensoryFeedback(.success, trigger: envois)
        .sensoryFeedback(.error, trigger: erreur != nil) { _, nouveau in nouveau }
    }

    // MARK: Indicateur d'étapes

    private var barreEtapes: some View {
        let etapes: [(Brouillon.Etape, String)] = [
            (.ecrire, "1. Idée"),
            (.questions, "2. Questions"),
            (.ticket, "3. Ticket"),
        ]
        return HStack(spacing: 6) {
            ForEach(etapes, id: \.0.rawValue) { etape, libelle in
                let actif = model.brouillon.etape == etape
                let passe = model.brouillon.etape.rawValue > etape.rawValue
                HStack(spacing: 5) {
                    if passe {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.succes)
                    }
                    Text(libelle)
                        .font(.caption.weight(actif ? .semibold : .medium))
                        .foregroundStyle(actif ? Theme.action : (passe ? Theme.texte : Theme.texteDiscret))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    actif ? Theme.action.opacity(0.11) : Theme.surfaceHaute.opacity(0.7),
                    in: Capsule()
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Étape \(model.brouillon.etape.rawValue + 1) sur 3")
    }

    // MARK: Étape 1 — Écrire

    private var ecrire: some View {
        @Bindable var model = model
        let vide = model.brouillon.texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: Theme.Espace.m) {
            // Carte de saisie principale
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Label("Décris ton besoin", systemImage: "text.bubble")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.texte)
                    Spacer()

                    // Bouton pièce jointe (capture / photo)
                    PhotosPicker(selection: $photoSelection, matching: .images) {
                        Image(systemName: model.brouillon.imageJointe == nil ? "photo.badge.plus" : "photo.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(model.brouillon.imageJointe == nil ? Theme.texteDiscret : Theme.action)
                            .frame(width: 32, height: 32)
                            .background(
                                (model.brouillon.imageJointe == nil ? Theme.surfaceHaute : Theme.action.opacity(0.12)),
                                in: Circle()
                            )
                    }
                    .accessibilityLabel("Joindre une capture d'écran")

                    // Bouton dictée vocale
                    Button {
                        if !dictee.enEcoute {
                            texteAvantDictee = model.brouillon.texte
                            focus = false
                        }
                        dictee.basculer { transcription in
                            let base = texteAvantDictee.trimmingCharacters(in: .whitespacesAndNewlines)
                            model.brouillon.texte = base.isEmpty ? transcription : "\(base) \(transcription)"
                        }
                    } label: {
                        Image(systemName: dictee.enEcoute ? "stop.fill" : "mic.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(dictee.enEcoute ? Color.white : Theme.action)
                            .frame(width: 32, height: 32)
                            .background(dictee.enEcoute ? Theme.echec : Theme.action.opacity(0.12), in: Circle())
                    }
                    .accessibilityLabel(dictee.enEcoute ? "Arrêter la dictée" : "Dicter à la voix")

                    if !model.brouillon.texte.isEmpty {
                        Button {
                            dictee.arreter()
                            model.brouillon.texte = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.texteDiscret)
                        }
                        .accessibilityLabel("Effacer le texte")
                    }
                }

                if dictee.enEcoute {
                    HStack(spacing: 6) {
                        PointPulsant(couleur: Theme.echec)
                        Text("Écoute en cours… parle naturellement.")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.echec)
                    }
                }

                if let errDictee = dictee.erreur {
                    Text(errDictee)
                        .font(.caption)
                        .foregroundStyle(Theme.echec)
                }

                ZStack(alignment: .topLeading) {
                    if model.brouillon.texte.isEmpty {
                        Text("Ex. : Ajoute un mode sombre à la page d'accueil avec un bouton dans l'en-tête.")
                            .foregroundStyle(Theme.texteDiscret.opacity(0.75))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 8)
                            .accessibilityHidden(true)
                    }
                    TextEditor(text: $model.brouillon.texte)
                        .focused($focus)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 140)
                        .accessibilityLabel("Ta demande")
                }

                if let imgData = model.brouillon.imageJointe, let uiImage = UIImage(data: imgData) {
                    HStack(spacing: 10) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Capture jointe")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.texte)
                            Text("Sera téléversée et liée dans l'issue GitHub.")
                                .font(.caption2)
                                .foregroundStyle(Theme.texteDiscret)
                        }
                        Spacer()
                        Button {
                            withAnimation { model.brouillon.imageJointe = nil }
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.echec)
                                .padding(8)
                                .background(Theme.echec.opacity(0.1), in: Circle())
                        }
                        .accessibilityLabel("Retirer la capture")
                    }
                    .padding(8)
                    .background(Theme.fond, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if model.hasGeminiKey {
                    Divider()
                    HStack(spacing: 8) {
                        Text("Assistant")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.texteDiscret)
                        Spacer()
                        ForEach(ModeAssistant.allCases) { mode in
                            let choisi = model.modeAssistant == mode
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    model.modeAssistant = mode
                                }
                            } label: {
                                Label(mode.nom, systemImage: mode.icone)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(choisi ? Theme.surAction : Theme.texteDiscret)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(choisi ? Theme.actionFond : Theme.surfaceHaute, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .carte()

            // Modèles de demandes personnalisables
            if model.brouillon.texte.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Modèles rapides")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.texteDiscret)
                        Spacer()
                        Button {
                            gererModeles = true
                        } label: {
                            Label("Personnaliser", systemImage: "slider.horizontal.3")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Theme.action)
                        }
                    }
                    .padding(.horizontal, 4)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.modelesDemande) { item in
                                Button {
                                    model.brouillon.texte = item.amorce
                                    focus = true
                                } label: {
                                    Label(item.titre, systemImage: item.icone)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Theme.texte)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Theme.surface, in: Capsule())
                                        .overlay(Capsule().strokeBorder(Theme.trait, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if let erreur {
                ErreurView(erreur: erreur) {
                    Button("Réessayer") { lancer { await lancerAssistant() } }
                    Button("Passer au ticket") { sansAssistant() }
                }
            }

            VStack(spacing: 10) {
                if model.hasGeminiKey {
                    Button { lancer { await lancerAssistant() } } label: {
                        if occupe {
                            HStack(spacing: 10) {
                                ProgressView().tint(Theme.surAction)
                                Text("Rédaction en cours…")
                            }
                        } else {
                            Label(
                                model.modeAssistant == .questions ? "Affiner avec l'assistant" : "Rédiger avec l'assistant",
                                systemImage: "sparkles"
                            )
                        }
                    }
                    .buttonStyle(BoutonPrincipal())
                    .disabled(vide || occupe)
                    .accessibilityLabel(occupe ? "Rédaction en cours" : "Rédiger avec l'assistant")
                }

                Button { sansAssistant() } label: {
                    Label("Passer directement au ticket", systemImage: "doc.text")
                }
                .buttonStyle(BoutonSecondaire())
                .disabled(vide || occupe)
            }

            Text(
                model.hasGeminiKey
                    ? (model.modeAssistant == .questions
                        ? "L'assistant te posera quelques questions ciblées, puis rédigera l'issue. Tout reste modifiable avant l'envoi."
                        : "L'assistant structure ta demande en issue claire. Tout reste modifiable avant l'envoi.")
                    : "Ajoute une clé Gemini dans Réglages pour te faire aider à rédiger."
            )
            .font(.footnote)
            .foregroundStyle(Theme.texteDiscret)
            .padding(.horizontal, 4)
        }
    }

    // MARK: Étape 2 — Questions (chat épinglé en bas)

    private var ecranQuestions: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    barreEtapes
                        .padding(.bottom, 4)

                    ForEach(model.brouillon.conversation) { message in
                        bulle(message)
                            .id(message.id)
                    }

                    if occupe {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("L'assistant réfléchit…")
                                .font(.footnote)
                                .foregroundStyle(Theme.texteDiscret)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.trait))
                        .id("reflexion")
                    }

                    if let erreur {
                        ErreurView(erreur: erreur) {
                            Button("Réessayer") { lancer { await lancerAssistant() } }
                            Button("Générer le ticket") { lancer { await lancerAssistant(forcer: true) } }
                        }
                    }
                }
                .padding(Theme.Espace.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.fond)
            .onChange(of: model.brouillon.conversation.count) { _, _ in
                if let last = model.brouillon.conversation.last?.id {
                    withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                barreReponse
            }
        }
    }

    private func bulle(_ message: ChatMessage) -> some View {
        let estMoi = message.role == .user
        return HStack(alignment: .top, spacing: 8) {
            if estMoi { Spacer(minLength: 40) }
            if !estMoi {
                ZStack {
                    Circle()
                        .fill(Theme.action.opacity(0.14))
                        .frame(width: 28, height: 28)
                    Image(systemName: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.action)
                }
                .padding(.top, 2)
            }
            Text(message.text)
                .font(.body)
                .foregroundStyle(estMoi ? Theme.surAction : Theme.texte)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    estMoi ? AnyShapeStyle(Theme.actionFond) : AnyShapeStyle(Theme.surface),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(estMoi ? Color.clear : Theme.trait, lineWidth: 1)
                )
            if !estMoi { Spacer(minLength: 28) }
        }
        .accessibilityLabel("\(estMoi ? "Toi" : "Assistant") : \(message.text)")
    }

    private var barreReponse: some View {
        let pret = !occupe && !reponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ta réponse…", text: $reponse, axis: .vertical)
                    .focused($focus)
                    .lineLimit(1...5)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.trait))

                Button {
                    let texte = reponse.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !texte.isEmpty else { return }
                    model.brouillon.conversation.append(.init(role: .user, text: texte))
                    reponse = ""
                    lancer { await lancerAssistant() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.surAction)
                        .frame(width: 40, height: 40)
                        .background(Theme.actionFond.opacity(pret ? 1 : 0.35), in: Circle())
                }
                .disabled(!pret)
                .accessibilityLabel("Envoyer la réponse")
            }

            Button {
                lancer { await lancerAssistant(forcer: true) }
            } label: {
                Label("Générer le ticket maintenant", systemImage: "doc.badge.checkmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.action)
            }
            .disabled(occupe)
        }
        .padding(.horizontal, Theme.Espace.m)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: Actions

    private func lancer(_ action: @escaping @MainActor () async -> Void) {
        guard !occupe else { return }
        dictee.arreter()
        occupe = true
        Task { await action() }
    }

    private func sansAssistant() {
        dictee.arreter()
        model.brouillon.issue = draftWithoutAssistant(model.brouillon.texte)
        withAnimation(.easeInOut(duration: 0.2)) {
            model.brouillon.etape = .ticket
        }
        erreur = nil
    }

    private func lancerAssistant(forcer: Bool = false) async {
        focus = false
        occupe = true
        erreur = nil
        defer { occupe = false }
        let brouillon = model.brouillon.id
        do {
            if model.modeAssistant == .questions || model.brouillon.etape == .questions {
                if model.brouillon.etape == .ecrire {
                    model.brouillon.conversation = [.init(role: .user, text: model.brouillon.texte.trimmingCharacters(in: .whitespacesAndNewlines))]
                }
                let posees = model.brouillon.conversation.filter { $0.role == .assistant }.count
                let etape = try await model.assistant.nextStep(model.brouillon.conversation, maxQuestions: forcer ? posees : model.maxQuestions)
                guard model.brouillon.id == brouillon else { return }
                switch etape {
                case .question(let q):
                    model.brouillon.conversation.append(.init(role: .assistant, text: q))
                    withAnimation { model.brouillon.etape = .questions }
                case .issue(let issue):
                    model.brouillon.issue = issue
                    withAnimation { model.brouillon.etape = .ticket }
                }
            } else {
                let issue = try await model.assistant.reformulate(model.brouillon.texte)
                guard model.brouillon.id == brouillon else { return }
                model.brouillon.issue = issue
                withAnimation { model.brouillon.etape = .ticket }
            }
        } catch {
            if model.brouillon.id == brouillon { self.erreur = error }
        }
    }

    private func envoyer() async {
        guard let projet = model.projet else { return }
        occupe = true
        erreur = nil
        defer { occupe = false }
        let b = model.brouillon
        do {
            var corps = b.issue.body.trimmingCharacters(in: .whitespacesAndNewlines)
            if let imgData = b.imageJointe {
                let nom = "capture-\(Int(Date().timeIntervalSince1970)).jpg"
                if let url = try await model.github.uploadAttachment(projet, filename: nom, data: imgData) {
                    corps += (corps.isEmpty ? "" : "\n\n") + "![Capture jointe](\(url.absoluteString))"
                }
            }
            let issue = try await model.github.createIssue(
                projet,
                title: b.issue.title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: corps,
                labels: b.moteur == .auto ? [] : [b.moteur.rawValue]
            )
            model.surveiller(issue.number, projet: projet)
            envois += 1
            model.brouillon = Brouillon()
            model.annoncer("Demande envoyée : #\(issue.number)")
            model.onglet = .suivi
        } catch {
            self.erreur = error
        }
    }

    private func recommencer() {
        dictee.arreter()
        withAnimation {
            model.brouillon = Brouillon()
        }
        erreur = nil
        reponse = ""
    }
}

/// Feuille de gestion des modèles de demandes personnalisables.
struct ModelesDemandeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var titre = ""
    @State private var amorce = ""
    @State private var icone = "sparkles"

    private let icones = ["sparkles", "ladybug", "paintbrush", "plus.app", "wrench.and.screwdriver", "checkmark.shield", "bolt", "doc.text"]

    var body: some View {
        NavigationStack {
            List {
                Section("Nouveau modèle") {
                    TextField("Nom court (ex. Audit perf)", text: $titre)
                    TextField("Texte pré-rempli…", text: $amorce, axis: .vertical)
                        .lineLimit(2...4)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(icones, id: \.self) { ic in
                                Button {
                                    icone = ic
                                } label: {
                                    Image(systemName: ic)
                                        .font(.subheadline)
                                        .foregroundStyle(icone == ic ? Theme.surAction : Theme.texte)
                                        .frame(width: 36, height: 36)
                                        .background(icone == ic ? Theme.actionFond : Theme.surfaceHaute, in: Circle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Button {
                        let t = titre.trimmingCharacters(in: .whitespacesAndNewlines)
                        let a = amorce.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty, !a.isEmpty else { return }
                        model.modelesDemande.append(ModeleDemande(titre: t, icone: icone, amorce: a + " "))
                        titre = ""
                        amorce = ""
                    } label: {
                        Label("Ajouter le modèle", systemImage: "plus.circle.fill")
                    }
                    .disabled(titre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || amorce.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Mes modèles") {
                    ForEach(model.modelesDemande) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Label(item.titre, systemImage: item.icone)
                                .font(.subheadline.weight(.semibold))
                            Text(item.amorce)
                                .font(.caption)
                                .foregroundStyle(Theme.texteDiscret)
                                .lineLimit(2)
                        }
                        .padding(.vertical, 2)
                    }
                    .onDelete { offsets in
                        model.modelesDemande.remove(atOffsets: offsets)
                    }
                }

                Section {
                    Button("Rétablir les modèles par défaut", role: .destructive) {
                        model.modelesDemande = ModeleDemande.defauts
                    }
                }
            }
            .navigationTitle("Modèles de demandes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
    }
}

/// Le bon de travail : l'issue proposée, modifiable, avec le choix visuel du moteur.
struct TicketView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Binding var occupe: Bool
    @Binding var erreur: Error?
    let retourIdee: () -> Void
    let envoyer: () -> Void

    @ScaledMetric(relativeTo: .footnote) private var hauteurEnTete: CGFloat = 50

    private let colonnes = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Theme.Espace.m) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Label("Bon de travail", systemImage: "doc.text.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.action)
                    Spacer()
                    Text(model.projet?.partiesDepot.nom ?? "")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.texteDiscret)
                        .lineLimit(1)
                }
                .frame(height: hauteurEnTete)
                .accessibilityElement(children: .combine)

                Perforation().padding(.bottom, Theme.Espace.m)

                Text("Titre")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret)
                    .textCase(.uppercase)

                TextField("Titre de l'issue", text: $model.brouillon.issue.title, axis: .vertical)
                    .font(.titre(.title3))
                    .foregroundStyle(Theme.texte)
                    .lineLimit(1...4)
                    .padding(.top, 4)
                    .accessibilityLabel("Titre de l'issue")

                Text("Description")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret)
                    .textCase(.uppercase)
                    .padding(.top, Theme.Espace.m)

                TextEditor(text: $model.brouillon.issue.body)
                    .scrollContentBackground(.hidden)
                    .font(.callout)
                    .frame(minHeight: 190)
                    .padding(8)
                    .background(Theme.fond, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ, style: .continuous).strokeBorder(Theme.trait, lineWidth: 1))
                    .padding(.top, 6)
                    .accessibilityLabel("Description de l'issue")

                if model.brouillon.imageJointe != nil {
                    Label("Une capture d'écran sera jointe à l'issue.", systemImage: "photo.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.action)
                        .padding(.top, 8)
                }

                Text("Moteur")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.texteDiscret)
                    .textCase(.uppercase)
                    .padding(.top, Theme.Espace.m)

                LazyVGrid(columns: colonnes, spacing: 10) {
                    ForEach(ChoixMoteur.allCases) { choix in
                        let actif = model.brouillon.moteur == choix
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                model.brouillon.moteur = choix
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: choix.icone)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(actif ? choix.couleur : Theme.texteDiscret)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(choix.nom)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.texte)
                                        .lineLimit(1)
                                    Text(choix.sousTitre)
                                        .font(.caption2)
                                        .foregroundStyle(Theme.texteDiscret)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 10)
                            .background(
                                actif ? choix.couleur.opacity(0.11) : Theme.fond,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(actif ? choix.couleur : Theme.trait, lineWidth: actif ? 1.5 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)

                Text(model.brouillon.moteur.explication)
                    .font(.footnote)
                    .foregroundStyle(Theme.texteDiscret)
                    .padding(.top, 8)
                    .animation(.easeOut(duration: 0.15), value: model.brouillon.moteur)

                if let projet = model.projet { ModelesActuels(projet: projet).id(projet).padding(.top, 10) }
            }
            .padding(.horizontal, Theme.Espace.m)
            .padding(.bottom, Theme.Espace.m)
            .background(TicketShape(encocheY: hauteurEnTete).fill(Theme.surface))
            .overlay(TicketShape(encocheY: hauteurEnTete).stroke(Theme.trait, lineWidth: 1))
            .shadow(color: colorScheme == .light ? .black.opacity(0.05) : .clear, radius: 12, x: 0, y: 5)

            if let erreur { ErreurView(erreur: erreur) }

            VStack(spacing: 10) {
                Button { envoyer() } label: {
                    if occupe {
                        HStack(spacing: 10) {
                            ProgressView().tint(Theme.surAction)
                            Text("Envoi en cours…")
                        }
                    } else {
                        Label("Envoyer la demande", systemImage: "paperplane.fill")
                    }
                }
                .buttonStyle(BoutonPrincipal())
                .disabled(occupe || model.brouillon.issue.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(occupe ? "Envoi en cours" : "Envoyer la demande")

                Button { retourIdee() } label: {
                    Label("Modifier l'idée de départ", systemImage: "arrow.left")
                }
                .buttonStyle(BoutonSecondaire())
                .disabled(occupe)
            }
        }
    }
}

/// Carte à coins arrondis avec deux encoches de part et d'autre de la perforation.
struct TicketShape: Shape {
    var encocheY: CGFloat
    var rayon: CGFloat = Theme.Rayon.carte
    var encoche: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var encoches = Path()
        encoches.addEllipse(in: CGRect(x: rect.minX - encoche, y: encocheY - encoche, width: encoche * 2, height: encoche * 2))
        encoches.addEllipse(in: CGRect(x: rect.maxX - encoche, y: encocheY - encoche, width: encoche * 2, height: encoche * 2))
        return Path(roundedRect: rect, cornerRadius: rayon).subtracting(encoches)
    }
}

/// Ligne pointillée de la perforation.
struct Perforation: View {
    var body: some View {
        Line()
            .stroke(Theme.trait, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .frame(height: 2)
            .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}
