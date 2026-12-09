# Atelier — piloter Claude Code et Antigravity depuis l'iPhone

Date : 2026-12-09 · Statut : proposé (v2)

## Intention

Une app perso sur l'iPhone pour donner du travail à Claude Code et Antigravity sur n'importe quel
dépôt GitHub, **Mac éteint**. L'IA aide à rédiger la demande, puis un moteur la réalise et livre une
pull request. Moteur choisi à la main ou en **mode automatique** : simple ou design (y compris
création d'images) → Antigravity ; compliqué → Claude, en économisant les tokens.
**Presque tout est réglable**, avec des réglages par défaut et des réglages propres à chaque projet.
Aucun crédit API payant.

## Objectifs

1. App installable sur l'écran d'accueil (page web), sans App Store.
2. Choisir un dépôt ; l'activer en un bouton s'il ne l'est pas.
3. Écrire sa demande librement ; l'assistant (Gemini) en fait une issue claire, selon le mode choisi :
   **Reformuler** (proposition à valider) ou **Poser des questions** (quelques questions, puis l'issue).
4. Choisir le moteur à chaque demande : **Auto** (défaut), **Antigravity**, **Claude**.
5. Suivre l'avancement et ouvrir la pull request résultante.
6. Réglages : valeurs par défaut + surcharge par projet, enregistrée pour ce projet seulement.
7. Lien entre moteurs : même dépôt + `AGENTS.md` (notes communes lues avant, complétées après).

## Non-objectifs (v1)

- Équipe multi-agents ; serveur sur le Mac ; app App Store ; notifications push propres à l'app
  (les notifications GitHub suffisent en v1).

## Anti-objectifs

- Toute dépense API payante.
- Un agent qui pousse sur `main`.
- Un inconnu qui déclenche les agents (dépôt public) ou lit les clés.
- Une clé commitée ou affichée dans les logs.

## Contraintes

- Claude en CI : `CLAUDE_CODE_OAUTH_TOKEN` (abonnement Pro, `claude setup-token` une fois sur un ordinateur).
- Antigravity en CI : `GEMINI_API_KEY` (palier gratuit AI Studio) + `{"modelProvider":"gemini"}`
  dans `~/.gemini/antigravity-cli/settings.json` ; mode non interactif `agy -p`.
- L'app ne peut pas appeler l'abonnement Claude ; l'assistant de rédaction utilise donc Gemini
  (clé gratuite stockée sur le téléphone).
- GitHub Pages gratuit = dépôt public. Le dépôt `atelier` est donc **public** : il ne contient
  aucun secret (les clés sont dans les secrets GitHub), et un dépôt public rend aussi le workflow
  réutilisable accessible sans réglage. *(Décision de Claude.)*
- Chiffrer un secret GitHub depuis le navigateur demande une bibliothèque crypto ; l'app délègue donc
  l'activation au workflow `activer-projet.yml` (déclenché via l'API), qui pose les secrets avec `gh`.
- Quotas : abonnement Claude Pro, palier gratuit Gemini, minutes GitHub Actions.

## Approches considérées

| Approche | Pour | Contre |
|---|---|---|
| **App web + GitHub Actions (retenue)** | Mac éteint, tri auto, 0 €, tout réglable | Antigravity via clé Gemini gratuite, démarrage 1–2 min |
| Cloud natif (app Claude + Remote Agents) | Rien à construire | Pas de tri, pas de lien, pas de réglages |
| Mac + télécommande (CodeVibe, AgentsRoom) | Abonnements pleinement utilisés | Mac allumé obligatoire |

## Conception

### Réglages

- **Réglages de l'app** (sur le téléphone, `localStorage`) : jeton GitHub, clé Gemini, assistant
  (mode, modèle, nombre max de questions).
- **Réglages moteurs** (lus par GitHub Actions) :
  - défauts : `atelier.config.json` à la racine de l'atelier ;
  - surcharge projet : `.atelier.json` à la racine du projet, **partiel** (seules les clés modifiées).
  - Effectif = fusion profonde défauts ← projet. Dans l'app : interrupteur « Par défaut / Ce projet ».

```json
{
  "moteurParDefaut": "auto",
  "tri": {
    "seuil": 3,
    "designVersAntigravity": true,
    "motsGros": ["refonte", "architecture", "nouvelle fonctionnalite", "migration", "authentification",
                 "base de donnees", "securite", "api", "refactor", "plusieurs pages"],
    "motsPetits": ["typo", "faute", "texte", "renomme", "lien", "petit", "ajuste", "marge"],
    "motsDesign": ["design", "couleur", "style", "css", "mise en page", "interface", "ui", "maquette",
                   "animation", "police", "image", "illustration", "logo", "icone", "visuel"]
  },
  "claude": { "modele": "sonnet", "etapesMax": 15 },
  "antigravity": { "modele": "", "repliSurClaude": true },
  "resultat": { "branche": "agent/{issue}-{moteur}-{run}" }
}
```

### Tri (uniquement en mode Auto)

1. Choix manuel (Antigravity/Claude dans l'app → label `agy`/`claude`, ou `#agy`/`#claude` dans le
   texte) → pas de tri, le choix gagne.
2. Si `designVersAntigravity` et un mot design présent → Antigravity, même si la tâche est grosse.
3. Sinon score : +3 par mot gros, −2 par mot petit, +1 par 400 caractères, +2 si plus de 3 chemins
   de fichiers cités ; score ≥ `seuil` → Claude, sinon Antigravity.
4. Raison du choix écrite en français dans le commentaire de l'issue.

### Économie de tokens côté Claude

`claude -p --model <claude.modele> --max-turns <claude.etapesMax>` ; prompt qui demande de commencer
par `AGENTS.md` et de ne lire que les fichiers nécessaires ; résumé final de 5 lignes maximum.

### Dépôt `atelier` (public)

```
atelier/
  atelier.config.json         # réglages par défaut
  lib/config.mjs              # fusion défauts ← projet
  router/route.mjs            # tri
  router/prompt.mjs           # prompt envoyé au moteur
  scripts/run-claude.sh  run-agy.sh  open-pr.sh  activate.sh
  templates/agents-caller.yml AGENTS.md CLAUDE.md
  .github/workflows/agent.yml          # réutilisable : route + exécute + PR
  .github/workflows/activer-projet.yml # workflow_dispatch(repo)
  .github/workflows/pages.yml          # publie app/ sur GitHub Pages
  .github/workflows/ci.yml             # tests
  app/                                  # l'app iPhone (HTML/JS sans build)
```

### Déroulé d'une demande

1. App : choix du dépôt → texte libre → assistant (Reformuler ou Questions) → issue proposée →
   choix du moteur → « Envoyer » : l'app crée l'issue (avec label `agy`/`claude` si choix manuel).
2. `agents.yml` du projet → `atelier/.github/workflows/agent.yml@main` (si auteur = propriétaire).
3. Fusion de la config, tri, label du moteur, label `agent:en-cours`.
4. Le moteur travaille ; échec d'Antigravity → repli sur Claude si `repliSurClaude`.
5. Branche + PR « Closes #N » + commentaire de résumé. Suite : commentaire `/agent …`
   (bouton « Continuer » dans l'app).
6. L'app affiche l'état (en cours / PR prête / échec) en interrogeant l'API GitHub.

### Écrans de l'app

```
[Projets]        liste des dépôts · badge « activé » · bouton Activer
[Demande]        texte libre → assistant → issue proposée (modifiable) → Auto|Antigravity|Claude → Envoyer
[Suivi]          demandes du projet : moteur, état, lien PR, bouton Continuer
[Réglages]       App | Par défaut | Ce projet  (formulaire du JSON ci-dessus + assistant)
```

## Laissé au constructeur

- Drapeaux non interactifs et choix du modèle d'`agy` (dans `agy --help`).
- Style visuel de l'app (sobre, lisible sur iPhone, mode sombre).

## Décisions prises par Claude (à vérifier)

- Dépôt `atelier` public (nécessaire pour Pages gratuit ; aucun secret dedans).
- Assistant de rédaction = Gemini avec la clé gratuite, stockée sur le téléphone.
- Réglages de l'assistant au niveau de l'app (pas par projet).
- Suite d'une demande par commentaire `/agent`.
- Valeurs par défaut : seuil 3, Claude Sonnet, 15 étapes max, repli activé.
