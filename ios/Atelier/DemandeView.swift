import AtelierCore
import SwiftUI

struct DemandeView: View {
    @Environment(AppModel.self) private var model
    @State private var occupe = false
    @State private var erreur: Error?
    @State private var reponse = ""
    @State private var envois = 0
    @State private var confirmerRecommencer = false
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            Group {
                if !model.hasToken { SansJeton(pour: "envoyer une demande") }
                else if model.projet == nil { SansProjet() }
                else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Espace.m) {
                            switch model.brouillon.etape {
                            case .ecrire: ecrire
                            case .questions: questions
                            case .ticket: TicketView(occupe: $occupe, erreur: $erreur, envoyer: { lancer { await envoyer() } })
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
                if model.brouillon.etape != .ecrire {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Recommencer", role: .destructive) { confirmerRecommencer = true }
                            .disabled(occupe)
                    }
                }
            }
        }
        .confirmationDialog("Effacer cette demande ?", isPresented: $confirmerRecommencer, titleVisibility: .visible) {
            Button("Effacer la demande", role: .destructive) { recommencer() }
        } message: {
            Text("Le texte, les réponses et l'issue proposée seront perdus.")
        }
        .sensoryFeedback(.success, trigger: envois)
        .sensoryFeedback(.error, trigger: erreur != nil) { _, nouveau in nouveau }
    }

    // MARK: Écrire

    private var ecrire: some View {
        @Bindable var model = model
        let vide = model.brouillon.texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: Theme.Espace.m) {
            Text("Pour \(model.projet ?? "")").font(.subheadline).foregroundStyle(Theme.texteDiscret)
            ZStack(alignment: .topLeading) {
                if model.brouillon.texte.isEmpty {
                    Text("Ce que tu veux, en quelques phrases. Par exemple : ajoute un mode sombre à la page d'accueil.")
                        .foregroundStyle(Theme.texteDiscret)
                        .padding(.horizontal, 5).padding(.vertical, 8)
                        .accessibilityHidden(true)
                }
                TextEditor(text: $model.brouillon.texte)
                    .focused($focus)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 180)
                    .accessibilityLabel("Ta demande")
            }
            .padding(Theme.Espace.s)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ))
            .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ).strokeBorder(Theme.trait))

            if let erreur {
                ErreurView(erreur: erreur) {
                    Button("Réessayer") { lancer { await lancerAssistant() } }
                    Button("Rédiger sans assistant") { sansAssistant() }
                }
            }

            if model.hasGeminiKey {
                Button { lancer { await lancerAssistant() } } label: {
                    if occupe { ProgressView().tint(Theme.surAction) } else { Text("Rédiger avec l'assistant") }
                }
                .buttonStyle(BoutonPrincipal())
                .disabled(vide || occupe)
                .accessibilityLabel(occupe ? "Rédaction en cours" : "Rédiger avec l'assistant")
            }
            Button("Rédiger sans assistant") { sansAssistant() }
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(vide || occupe)
            Text(model.hasGeminiKey
                 ? (model.modeAssistant == .questions
                    ? "L'assistant te posera quelques questions, puis rédigera l'issue. Tu pourras tout modifier avant l'envoi."
                    : "L'assistant reformulera ta demande en issue. Tu pourras tout modifier avant l'envoi.")
                 : "Ajoute une clé Gemini dans Réglages pour te faire aider à rédiger.")
                .font(.footnote).foregroundStyle(Theme.texteDiscret)
        }
    }

    // MARK: Questions

    private var questions: some View {
        VStack(alignment: .leading, spacing: Theme.Espace.m) {
            ForEach(model.brouillon.conversation) { message in
                Text(message.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(message.role == .user ? Theme.surfaceHaute : Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
                    .accessibilityLabel("\(message.role == .user ? "Toi" : "Assistant") : \(message.text)")
            }
            if let erreur {
                ErreurView(erreur: erreur) {
                    Button("Réessayer") { lancer { await lancerAssistant() } }
                    Button("Rédiger l'issue maintenant") { lancer { await lancerAssistant(forcer: true) } }
                }
            }
            TextField("Ta réponse", text: $reponse, axis: .vertical)
                .lineLimit(2...5)
                .padding(12)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ))
                .overlay(RoundedRectangle(cornerRadius: Theme.Rayon.champ).strokeBorder(Theme.trait))
            Button {
                let texte = reponse.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !texte.isEmpty else { return }
                model.brouillon.conversation.append(.init(role: .user, text: texte))
                reponse = ""
                lancer { await lancerAssistant() }
            } label: {
                if occupe { ProgressView().tint(Theme.surAction) } else { Text("Répondre") }
            }
            .buttonStyle(BoutonPrincipal())
            .disabled(occupe || reponse.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Rédiger l'issue maintenant") { lancer { await lancerAssistant(forcer: true) } }
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(occupe)
        }
    }

    // MARK: Actions

    /// Marque l'écran occupé avant de lancer, pour qu'un double appui n'envoie rien deux fois.
    private func lancer(_ action: @escaping @MainActor () async -> Void) {
        guard !occupe else { return }
        occupe = true
        Task { await action() }
    }

    private func sansAssistant() {
        model.brouillon.issue = draftWithoutAssistant(model.brouillon.texte)
        model.brouillon.etape = .ticket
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
                    // Toujours le texte actuel, même s'il a été modifié après un échec.
                    model.brouillon.conversation = [.init(role: .user, text: model.brouillon.texte.trimmingCharacters(in: .whitespacesAndNewlines))]
                }
                let posees = model.brouillon.conversation.filter { $0.role == .assistant }.count
                let etape = try await model.assistant.nextStep(model.brouillon.conversation, maxQuestions: forcer ? posees : model.maxQuestions)
                guard model.brouillon.id == brouillon else { return }
                switch etape {
                case .question(let q):
                    model.brouillon.conversation.append(.init(role: .assistant, text: q))
                    model.brouillon.etape = .questions
                case .issue(let issue):
                    model.brouillon.issue = issue
                    model.brouillon.etape = .ticket
                }
            } else {
                let issue = try await model.assistant.reformulate(model.brouillon.texte)
                guard model.brouillon.id == brouillon else { return }
                model.brouillon.issue = issue
                model.brouillon.etape = .ticket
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
            let issue = try await model.github.createIssue(
                projet, title: b.issue.title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: b.issue.body.trimmingCharacters(in: .whitespacesAndNewlines),
                labels: b.moteur == .auto ? [] : [b.moteur.rawValue])
            envois += 1
            model.brouillon = Brouillon()
            model.annoncer("Demande envoyée : #\(issue.number)")
            model.onglet = .suivi
        } catch {
            self.erreur = error
        }
    }

    private func recommencer() {
        model.brouillon = Brouillon()
        erreur = nil
        reponse = ""
    }
}

/// Le bon de travail : l'issue proposée, modifiable, avec le choix du moteur.
struct TicketView: View {
    @Environment(AppModel.self) private var model
    @Binding var occupe: Bool
    @Binding var erreur: Error?
    let envoyer: () -> Void

    /// Suit la taille du texte : l'en-tête ne se coupe pas en grands caractères.
    @ScaledMetric(relativeTo: .footnote) private var hauteurEnTete: CGFloat = 48

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: Theme.Espace.m) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Bon de travail")
                    Spacer()
                    Text(model.projet ?? "").lineLimit(1).truncationMode(.middle)
                }
                .font(.footnote)
                .foregroundStyle(Theme.texteDiscret)
                .frame(height: hauteurEnTete)
                .accessibilityElement(children: .combine)

                Perforation().padding(.bottom, Theme.Espace.m)

                TextField("Titre", text: $model.brouillon.issue.title, axis: .vertical)
                    .font(.titre(.title2))
                    .lineLimit(1...4)
                    .accessibilityLabel("Titre de l'issue")

                Text("Description").font(.subheadline.weight(.semibold)).padding(.top, Theme.Espace.m)
                TextEditor(text: $model.brouillon.issue.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 200)
                    .padding(6)
                    .background(Theme.fond, in: RoundedRectangle(cornerRadius: Theme.Rayon.champ))
                    .padding(.top, 6)
                    .accessibilityLabel("Description de l'issue")

                Text("Moteur").font(.subheadline.weight(.semibold)).padding(.top, Theme.Espace.m)
                Picker("Moteur", selection: $model.brouillon.moteur) {
                    ForEach(ChoixMoteur.allCases) { Text($0.nom).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.top, 6)
                Text(model.brouillon.moteur.explication)
                    .font(.footnote).foregroundStyle(Theme.texteDiscret)
                    .padding(.top, 6)
                    .animation(.easeOut(duration: 0.15), value: model.brouillon.moteur)
            }
            .padding(.horizontal, Theme.Espace.m)
            .padding(.bottom, Theme.Espace.m)
            .background(TicketShape(encocheY: hauteurEnTete).fill(Theme.surface))

            if let erreur { ErreurView(erreur: erreur) }

            Button { envoyer() } label: {
                if occupe { ProgressView().tint(Theme.surAction) } else { Text("Envoyer la demande") }
            }
            .buttonStyle(BoutonPrincipal())
            .disabled(occupe || model.brouillon.issue.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel(occupe ? "Envoi en cours" : "Envoyer la demande")
        }
    }
}

/// Carte à coins arrondis avec deux encoches de part et d'autre de la perforation.
struct TicketShape: Shape {
    var encocheY: CGFloat
    var rayon: CGFloat = Theme.Rayon.carte
    var encoche: CGFloat = 11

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
            .stroke(Theme.trait, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            .frame(height: 2)
            .accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}
