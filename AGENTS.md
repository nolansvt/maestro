# Maestro (ex-Atelier) — Document de relais partagé (`AGENTS.md`)

> Fichier de référence commun à **Antigravity**, **Claude Code** (via `@AGENTS.md` dans `CLAUDE.md`) et **Codex**.
> **Règle de relais** : avant de terminer une session, mets à jour la section **Journal de relais** (date, résumé court, état des tests, points ouverts) pour que le prochain agent puisse reprendre immédiatement.

---

## 1. Vue d'ensemble

- **Dépôt** : `nolansvt/maestro` (public depuis le 2026-12-22, branche principale `main`).
- **But** : App iOS native SwiftUI (**Maestro**, appelée Atelier avant le 2026-12-22 ; les identifiants techniques gardent l'ancien nom) permettant d'envoyer des demandes de code depuis un iPhone (voix, texte, capture d'écran), reformulées par Gemini, exécutées sans Mac par **GitHub Actions** via **Antigravity**, **Claude Code** ou **Codex**, puis revues (diff, preview Web/SVG) et mergées directement dans l'app.
- **Principe coût zéro API payante** :
  - Claude → abonnement via `CLAUDE_CODE_OAUTH_TOKEN` (`claude setup-token`).
  - Codex → abonnement ChatGPT via `CODEX_AUTH_JSON` (base64 de `~/.codex/auth.json`).
  - Antigravity (CI) & assistant → clé Gemini AI Studio palier gratuit (`GEMINI_API_KEY`).

---

## 2. Carte du dépôt

### Backend / GitHub Actions / Node (ESM, zéro dépendance npm)
- `atelier.config.json` : réglages par défaut (routeur, modèles, repli, `amorce` 5 h, format de branche).
- `lib/config.mjs` (+ `config.test.mjs`) : fusion récursive défauts + `.atelier.json` par projet.
- `router/route.mjs`, `router/prompt.mjs` (+ tests) : tri automatique (`agy` / `claude` / choix manuel `codex`) et génération du prompt.
- `lib/usage.mjs`, `lib/codex-limits.mjs` : utilisation réelle donnée par les CLI (Claude `stream-json`, journal et `app-server` de Codex), cachée dans les commentaires du robot : `<!-- atelier-usage {json} -->`.
- `lib/etapes.mjs` : ce que Claude a fait (fichiers lus et changés, recherches, commandes, explications), tiré de son flux `stream-json`, nettoyé puis caché dans le commentaire du robot : `<!-- atelier-etapes {json} -->`.
- `lib/captures.mjs` : détecte le type de projet, compile, sert et photographie un site avec Chrome (sans dépendance, Node 22+).
- `scripts/` :
  - `find-pr.sh` : PR ouverte d'une demande, pour que « Continuer » la complète.
  - `capture-native.sh`, `publish-captures.sh` : capture d'une app Xcode ; publication sur la branche orpheline `atelier-captures` et marqueur `<!-- atelier-captures {json} -->`.
  - `run-engine.sh` : lance le moteur choisi, avec repli sur Claude ; `run-claude.sh`, `run-agy.sh`, `run-codex.sh` : un script par moteur (sans jeton GitHub).
  - `export-result.sh` (machine du moteur) : patch binaire, résumé, utilisation et code de retour dans un dossier, transmis par artefact.
  - `import-result.sh`, `apply-changes.sh` (machine qui publie) : relisent cet artefact comme non fiable. Le patch n'est appliqué qu'à l'index Git, jamais au dossier de travail ; workflows, `.git`, liens sortants, dépôts imbriqués et noms piégés sont refusés.
  - `open-pr.sh` : publie ce qui est dans l'index. Complète la PR de la demande si `ATELIER_PR` est défini ; sinon crée la branche `agent/{issue}-{moteur}-{run}`, commit, push, ouvre la PR `Closes #N`.
  - `activate.sh` : active Atelier sur un dépôt cible (workflow, `AGENTS.md`, `CLAUDE.md`, secrets, labels, autorisation PR).
  - `notify.sh` : prévient le téléphone par ntfy.sh à la fin d'une demande (secret `NTFY_TOPIC`, facultatif ; ni titre ni texte de la demande).
  - `amorce-due.mjs` (+ `amorce-due.test.mjs`) : vérifie en heure locale (`Europe/Paris`, été/hiver) si l'amorce 5 h avant l'heure de pointe est due.
- `.github/workflows/` :
  - `agent.yml` : workflow réutilisable (`workflow_call`) appelé par les projets : job `agent` (appelle `realiser.yml`, une exécution à la fois par demande), puis `captures` (code du projet, sans clé ni jeton d'écriture), puis `publier-captures` (jeton, sans code du projet).
  - `realiser.yml` : `preparer` (étiquettes, tri) → `agent` (le moteur, jeton `contents: read` seulement) → `publier` (jeton d'écriture, dépôt propre, ni moteur ni code du projet).
  - `utilisation.yml` : relevé d'utilisation à la demande de l'app (`workflow_dispatch`).
  - `activer-projet.yml` : activation d'un projet depuis l'app (`workflow_dispatch`).
  - `amorce.yml` : cron toutes les 30 min + `workflow_dispatch` pour amorcer la fenêtre glissante de 5 h Claude (`claude -p "ok" --model haiku --max-turns 1`).
  - `ci.yml` : tests Node, `shellcheck`, `actionlint`.
- `templates/` : modèles copiés dans les projets activés (`agents-caller.yml`, `AGENTS.md`, `CLAUDE.md`).

### App iOS (Swift 6, iOS 18+, SwiftUI ; dépendances externes pour le SSH seulement : swift-nio-ssh, SwiftTerm)
- `ios/AtelierCore/` : package Swift testé (`swift test`).
  - `GitHubClient.swift` : API REST GitHub (repos, activation, issues, PRs, commits, activité complète, détail/fichiers/merge/fermeture PR, runs/jobs/logs Actions, upload pièces jointes, lecture/écriture `AGENTS.md`, `setActionSecret`, `triggerAmorce`, détection de type de projet & preview Web/SVG).
  - `Assistant.swift` : assistant Gemini (reformulation, questions, `testConnection`).
  - `SealedBox.swift` : chiffrement NaCl `crypto_box_seal` (X25519 + Blake2b-24 + XSalsa20-Poly1305) en Swift pur pour pousser les secrets GitHub Actions depuis l'iPhone.
  - `AmorceConfig.swift` : calcul `heurePointe − 5 h` et sérialisation `atelier.config.json`.
  - `Usage.swift` : relevés réels d'utilisation par moteur (limites, tokens consommés, relevé à la demande).
  - `QuotaEstimator.swift` : compte à rebours de la fenêtre 5 h (relevé Claude, sinon planning d'amorce).
  - `SuiviEnrichi.swift` : fin des demandes entre deux passages (`RequestSnapshot`), détail d'un commit, texte visible des commentaires.
  - `TravailIA.swift` : compte rendu de chaque passage d'une IA (`WorkReport` : résumé, raison, étapes), reconstruit depuis les commentaires du robot et le texte de la PR.
  - `ProjectPreview.swift`, `WebAssets.swift` : aperçu du projet sans commit ni PR (site en ligne, page statique avec fichiers intégrés, captures ou icône du dépôt).
  - `Activation.swift` : lancement et suivi d'une activation, adresse de site saisie à la main (`SiteAddress`).
  - `Sources/MaestroSSH/` : serveurs, clé Ed25519, session SSH (hôte vérifié avant tout identifiant ; shell ou commande unique avec son code de fin), `ProjectCommands.swift` (commandes d'un projet) et terminal SwiftTerm. Livré dans le même produit `AtelierCore`.
  - `Ntfy.swift` : sujet et essai des notifications immédiates.
  - `SuggestedCommand.swift` : commandes de serveur trouvées dans la doc de déploiement d'un dépôt.
  - `ConfigCore.swift`, `JSONValue.swift`, `Modeles.swift`, `MoteursForm.swift`, `HTTP.swift`.
- `ios/Atelier/` : vues SwiftUI (mode sombre par défaut, palette ardoise `#0B0F17` + accent Indigo).
  - `AppModel.swift`, `AtelierApp.swift`, `Theme.swift`, `Components.swift`, `Keychain.swift`, `DemoServer.swift`.
  - `AppModel+Suivi.swift` : utilisation, vérification en fond (`BGAppRefreshTask`), notifications.
  - `EnvoyerDemandeIntent.swift` : Siri, Raccourcis et bouton Action.
  - `CommitDetailView.swift`, `FichiersModifies.swift` (diff partagé PR/commit), `SuiteView.swift` (« Continuer »).
  - `ProjetsView.swift` (recherche, projets épinglés, activation).
  - `DemandeView.swift` (3 étapes, dictée vocale `SpeechRecognizer.swift`, pièces jointes photo, modèles rapides personnalisables).
  - `SuiviView.swift` (carte repliée `ApercuProjetCard.swift`, onglets Demandes / Activité Git hors-app, runs actifs + annulation, `FenetreQuotaCard.swift`, `LocalNotifier.swift`, `LiveActivityManager.swift`).
  - `DemandeDetailView.swift` (revue PR, diff coloré, `PreviewCardView.swift` Web/SVG `WKWebView`, diagnostic & logs d'échec, merge/fermeture PR).
  - `TravailIASection.swift` (« Ce que Claude a fait » dans une demande, `TexteMarkdown`).
  - `ReglagesView.swift` (accueil des réglages : modèles, projets, utilisation), `ReglagesProjetView.swift` (un projet), `MoteursView.swift` (modèles et réglages avancés), `ReglagesMoteurs.swift` (lecture et enregistrement partagés), `ComptesView.swift` (4 clés Keychain, test, sync GitHub Secrets), `ServeursView.swift` (VPS), `EcranTerminal.swift` (terminal ou résultat d'une commande), `Verrou.swift` (Face ID avant tout accès à un serveur), `NotificationsImmediatesView.swift`, `CommandesProjetView.swift` (commandes d'un projet, carte du Suivi et d'après merge), `AmorceView.swift`, `AgentsMdView.swift`.
- `ios/AtelierWidget/` & `ios/Shared/` : extension WidgetKit (widgets *Small*/*Medium*) + Live Activity (Dynamic Island & écran verrouillé).
- `ios/project.yml` : spécification XcodeGen.

---

## 3. Commandes utiles

```bash
# Tests Node (101 tests)
npm test

# Vérification syntaxe scripts shell
bash -n scripts/*.sh

# Tests Swift AtelierCore et MaestroSSH (147 tests)
swift test --package-path ios/AtelierCore

# Régénérer le projet Xcode depuis project.yml (voir piège XcodeGen ci-dessous !)
xcodegen generate --spec ios/project.yml

# Build simulateur iOS
xcodebuild -project ios/Atelier.xcodeproj -scheme Atelier \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath ios/DerivedData -skipPackagePluginValidation build

# Installer et lancer en mode démo sur le simulateur booté
xcrun simctl install booted ios/DerivedData/Build/Products/Debug-iphonesimulator/Atelier.app
xcrun simctl launch booted com.nolansvt.atelier -demo

# Ouvrir le simulateur (Xcode 27 utilise DeviceHub.app)
open "/Applications/Xcode.app/Contents/Applications/DeviceHub.app"
```

---

## 4. Pièges connus & règles strictes

1. **Bug XcodeGen + Xcode 27 (`Missing package product 'AtelierCore'`)** :
   - Après `xcodegen generate --spec ios/project.yml`, `XCSwiftPackageProductDependency` dans `ios/Atelier.xcodeproj/project.pbxproj` omet la ligne `package = <ID> /* XCLocalSwiftPackageReference "AtelierCore" */;`.
   - `xcodebuild` passe mais l'IDE Xcode échoue. Toujours remettre cette ligne dans `project.pbxproj` après chaque régénération `xcodegen` !
   - La régénération efface aussi `DEVELOPMENT_TEAM` (signature), et `ios/Atelier.xcodeproj` est ignoré par Git : en faire une copie avant.
2. **Simulateur sous Xcode 27** :
   - `Simulator.app` n'existe plus à l'ancien chemin ; utiliser `/Applications/Xcode.app/Contents/Applications/DeviceHub.app`.
3. **Sécurité & Git** :
   - Aucune clé ou jeton dans les fichiers commités ou les logs.
   - Tout ce qui sort de la machine du moteur, **branche de PR comprise**, est non fiable. Dans `realiser.yml`, garder l'ordre : atelier récupéré et rangé, puis projet (un lien `.atelier` dans une PR détournerait l'outillage).
   - Jamais de push direct sur `main` par un agent automatisé (toujours branche `agent/…` + PR).
   - `.claude/`, `.superpowers/`, `.DS_Store`, `ios/DerivedData/`, `ios/AtelierCore/.build/` sont dans `.gitignore`.
4. **Permissions GitHub** :
   - Jeton du téléphone (fine-grained, *All repositories*) : `Actions`, `Contents`, `Issues`, `Pull requests`, `Secrets` en **Read and write** ; `Metadata` en **Read-only**.
   - Secret `ATELIER_GH_TOKEN` sur `nolansvt/maestro` : doit avoir `Workflows`, `Contents`, `Issues`, `Secrets`, `Administration` en **Read and write**.
   - Sur chaque dépôt activé : vérifier que *« Allow GitHub Actions to create and approve pull requests »* est coché dans *Settings → Actions → General*.
5. **Langue & style** :
   - Tout texte visible par l'utilisateur (UI, erreurs, commentaires GitHub, docs) est en **français**.
   - Swift 6 strict concurrency activé ; privilégier zéro dépendance externe (le SSH est la seule exception).

---

## 5. Journal de relais

### 2026-12-17 — Antigravity
- **Fait & poussé sur `origin/main` (`8474f1a`)** :
  - Refonte complète du design iOS (mode sombre par défaut, palette ardoise + indigo, sélecteur de projet global).
  - Revue de PR dans l'app (`DemandeDetailView`), diff coloré, merge (`squash`/`merge`/`rebase`) & fermeture, et **Preview intelligente** Web/SVG via `WKWebView` (`PreviewCardView`).
  - Suivi enrichi : activité Git hors-app (commits + PRs externes), runs GitHub Actions live + annulation, diagnostic & logs d'échec, notifications locales, carte **Fenêtre 5 h & tokens estimés**.
  - Saisie rapide : dictée vocale (`fr-FR`), pièces jointes photo uploadées sur GitHub, modèles de demandes personnalisables, favoris épinglés.
  - **Amorce fenêtre 5 h** (`amorce.yml`, `scripts/amorce-due.mjs`, `AmorceConfig`, `AmorceView`) : reset pile à l'heure de pointe (amorce 5 h avant).
  - Clés GitHub / Gemini / Claude / Codex dans le Keychain + **Synchronisation vers GitHub Secrets** (chiffrement NaCl `SealedBox.swift` en Swift pur) + test de connexion + éditeur `AGENTS.md`.
  - Extension **WidgetKit** (`AtelierWidget`) + **Live Activity** Dynamic Island.
- **Validé en conditions réelles** :
  - CI verte sur `main` ; `37/37` tests Node, `62/62` tests Swift.
  - Synchro des secrets depuis l'iPhone validée sur `nolansvt/maestro` ; premier projet réel (`nolansvt/boringnotch`) activé avec succès.
- **Reste / Prochaines pistes** :
  - Finaliser un test bout-en-bout complet sur `nolansvt/boringnotch` (créer une issue depuis l'iPhone → vérifier le run → revue + merge de la PR) après avoir coché *Allow GitHub Actions to create and approve pull requests* dans les réglages de `boringnotch`.
  - Bonus éventuel : Raccourcis Siri / App Intents (Action Button) ou auto-patch `postGenCommand` dans `ios/project.yml` pour le bug XcodeGen.

### 2026-12-21 — Antigravity
- Création de ce fichier de relais partagé (`AGENTS.md`) et de `CLAUDE.md` (`@AGENTS.md`) à la racine du dépôt `maestro`.

### 2026-12-21 — Claude Code
- **Fait** : carte « Aperçu du projet » en haut du Suivi, repliée par défaut, avec une pastille par PR ouverte. Conception : `docs/superpowers/specs/2026-12-21-apercu-projet-design.md`.
- L'aperçu d'une PR (aussi dans `DemandeDetailView`) lit maintenant la page complète sur sa branche, même si la PR ne change que le CSS ou le JS.
- `localStorage` fonctionne dans les aperçus HTML (`WebPreviewView` donne une origine à la page).
- **Tests** : `83/83` Swift, `37/37` Node, build simulateur OK. Logique essayée en lecture seule sur de vrais dépôts (todolist, typesong, boringnotch, cutepets…).
- **Reste** : vérifier la carte à l'écran (simulateur `-demo` ou iPhone), accès au simulateur non accordé pendant la session. Projets React/Vite sans site en ligne : pas de rendu.

### 2026-12-21 (soir) — Claude Code
- **Fait** : captures automatiques des PR, « Continuer » sur la même PR, notifications app fermée, commits lisibles dans l'app, Siri / bouton Action, utilisation réelle des IA (l'ancienne estimation ne reconnaissait aucune exécution réelle).
- **Tests** : `53/53` Node, `98/98` Swift, build simulateur OK. Écrans vus en `-demo` sur iPhone 17 : aperçu, captures, utilisation, commit, « Continuer ». Capture web essayée en local avec Chrome.
- **Pas encore essayé en réel** : tout ce qui tourne sur GitHub Actions (rien ne marche avant d'être sur `main`), surtout `capture-native.sh` (désactivé par défaut) et `codex-limits.mjs` ; Siri et le réveil en fond, à essayer sur un iPhone.
- **À savoir** : sur un dépôt public, les pourcentages d'utilisation sont lisibles dans le source des commentaires et les journaux.
- **Bloquant (résolu le 2026-12-22 : dépôt rendu public)** : `maestro` est privé et son accès Actions est à `none`, donc les autres projets ne peuvent ni appeler `agent.yml`, ni récupérer l'atelier avec leur jeton. Aucune exécution n'a encore eu lieu sur `boringnotch`. Remède : rendre le dépôt public, ou ouvrir l'accès Actions et fournir un jeton de lecture au checkout de l'atelier.
- **Sécurité** : le moteur et l'étape « Pull request » partageaient la même machine ; traité le 2026-12-22 (voir ci-dessous).

### 2026-12-22 — Claude Code
- **Fait** (branche `feat/maestro-reglages-vps`) : renommage en Maestro et nouveau logo, réglages refaits (modèles visibles, réglages par projet), activation suivie jusqu'au bout, utilisation en « % utilisés » relevée automatiquement, adresse de site par projet, terminal SSH.
- **Commandes VPS par projet** : réglées dans le projet, lancées depuis le Suivi ou après un merge. Essayées à l'écran contre un OpenSSH local (réussite, échec, relance) ; couper la connexion arrête la commande.
- **Face ID** avant le terminal et les commandes ; **notifications immédiates** par ntfy (essayées en vrai depuis `notify.sh`, réception sur iPhone à vérifier).
- **Première vraie demande réussie** : `nolansvt/boring-notch-site#1` (tri, moteur, PR, captures, merge, site à jour). Antigravity y a répondu 429 (quota gratuit de Gemini), Claude a pris le relais ; la raison est maintenant affichée et le message exact est dans le journal.
- **Causes trouvées** : GitHub autorise 60 s de cache, l'app relisait donc l'ancien modèle et l'ancien état d'activation. Les lectures ignorent maintenant le cache.
- **À savoir** : `npm test` ne vise que `lib/`, `router/` et `scripts/` (sinon il ramasse les tests des paquets de `DerivedData`). SwiftTerm demande Swift 6.2, d'où `macos-26` dans la CI, et `-skipPackagePluginValidation` en ligne de commande.
- **Test facultatif contre un vrai sshd** : variable `MAESTRO_SSHD=port|utilisateur|clé|empreinte`.
- **Reste** : essayer sur un iPhone avec un vrai VPS et une vraie activation. Trouver pourquoi la clé Gemini répond 429 dès le premier appel.

### 2026-12-22 — Claude Code (publication isolée des PR)
- **Fait** : le moteur tourne dans un job dont le jeton ne peut que lire ; la PR est publiée par un autre job, qui repart d'un dépôt propre et contrôle l'artefact du moteur (`realiser.yml`, `run-engine.sh`, `export-result.sh`, `import-result.sh`, `apply-changes.sh`). Rien à réactiver dans les projets.
- **Nouveaux refus**, expliqués dans le commentaire d'échec : lien symbolique qui sort du projet, dépôt Git imbriqué, caractère de contrôle dans un nom de fichier.
- **Tests** : `87/87` Node, `bash -n` OK, étapes de `realiser.yml` rejouées en local avec un faux `gh`. 
- **Pas encore essayé en réel** : `realiser.yml` sur GitHub Actions.
- **Essai avant fusion** : les jobs récupèrent l'atelier avec `ref: main` ; pour essayer une branche depuis un projet, changer aussi ces `ref`, sinon les nouveaux scripts manquent.
- **Coût** : trois machines au lieu d'une par demande, donc environ deux minutes d'Actions en plus sur un dépôt privé.
- **Limite connue** : les clés des trois IA sont sur la machine du moteur, même si chacun ne reçoit que la sienne.

### 2026-12-26 — Claude Code (ce que Claude a fait)
- **Fait** : chaque demande montre « Ce que Claude a fait » : résumé mis en forme, raison du choix, durée et étapes à déplier, avec une carte par passage quand on a « continué ». Le Suivi montre le début du résumé sous chaque demande.
- **Limites** : les étapes n'existent que pour Claude et pour les demandes lancées après la mise sur `main` ; avant, et pour Antigravity ou Codex, seul le résumé s'affiche. Pas de suivi en direct pendant l'exécution.
- **À savoir** : sur un dépôt public, les étapes sont publiques comme le reste du commentaire. Les clés reconnaissables sont masquées et seule la description d'une commande est publiée (sa première ligne si elle n'en a pas).
- **Tests** : `101/101` Node, `147/147` Swift, build simulateur OK, écrans vus en `-demo`.
- **Pas encore essayé en réel** : une demande sur GitHub Actions avec les étapes.
