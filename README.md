# Maestro

Une app iPhone (SwiftUI) qui confie du travail à **Claude Code**, **Antigravity** ou **Codex** sur n'importe lequel de tes dépôts GitHub, Mac éteint. Tu écris ta demande, l'assistant (Gemini) la met au propre en issue, puis GitHub Actions la fait réaliser et ouvre une pull request.

- **Auto** (par défaut) : le design, les images et les petites tâches partent chez Antigravity, les grosses chez Claude.
- **Antigravity**, **Claude** ou **Codex** : tu choisis toi-même, sans tri. Le tri automatique ne choisit jamais Codex.
- Aucun crédit API payant : Claude passe par ton abonnement, Codex par ton abonnement ChatGPT, Antigravity et l'assistant par la clé Gemini gratuite.

Ce dépôt contient tout : les réglages par défaut, le tri, les workflows et l'app (`ios/`).

## Mise en route (une seule fois)

Le dépôt doit être **public** : chaque projet appelle son workflow et le récupère depuis Actions avec son propre jeton, qui ne peut pas lire un dépôt privé d'un autre. Il ne contient aucun secret.

### 1. Jeton Claude

Sur un ordinateur où Claude Code est installé et connecté à ton abonnement :

```bash
claude setup-token
```

Garde le jeton affiché : c'est `CLAUDE_CODE_OAUTH_TOKEN`.

### 2. Clé Gemini

Crée une clé gratuite sur [aistudio.google.com](https://aistudio.google.com/apikey). C'est `GEMINI_API_KEY` : elle sert à Antigravity dans GitHub Actions et à l'assistant de rédaction dans l'app.

### 3. Deux jetons GitHub

Crée deux jetons *fine-grained* sur [github.com/settings/personal-access-tokens](https://github.com/settings/personal-access-tokens/new), tous deux avec **Repository access** : *All repositories*. Ils n'ont pas les mêmes droits, pour que le jeton gardé sur le téléphone ne puisse ni lire ni poser de secrets.

| | Jeton du téléphone | Jeton de Maestro (`ATELIER_GH_TOKEN`) |
|---|---|---|
| Sert à | lister les dépôts, créer les issues, suivre les PR, modifier les réglages, lancer l'activation | activer un projet : workflow, secrets, labels |
| Lecture et écriture | Contents, Issues, Actions | Contents, Issues, Secrets, Workflows, Administration |
| Lecture | Metadata, Pull requests | Metadata |

*Administration* sert à cocher pour toi « Allow GitHub Actions to create pull requests » sur chaque projet. Sans elle, l'activation laisse un avertissement dans son journal et une demande échouera avec un message t'invitant à cocher la case à la main (Settings › Actions › General).

### 4. Secrets de ce dépôt

Dans Settings › Secrets and variables › Actions de ce dépôt, ajoute :

| Secret | Valeur |
|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | le jeton de l'étape 1 |
| `GEMINI_API_KEY` | la clé de l'étape 2 |
| `ATELIER_GH_TOKEN` | le jeton de Maestro (étape 3) |
| `CODEX_AUTH_JSON` | facultatif, pour Codex : voir ci-dessous |

L'activation recopie `CLAUDE_CODE_OAUTH_TOKEN`, `GEMINI_API_KEY` et, s'il existe, `CODEX_AUTH_JSON` dans chaque projet activé.

#### Codex (facultatif)

Codex utilise ton abonnement ChatGPT, sans clé API. Sur ton Mac :

```bash
npm i -g @openai/codex
```

```bash
codex login
```

```bash
base64 -i ~/.codex/auth.json | pbcopy
```

Colle le résultat dans le secret `CODEX_AUTH_JSON`, puis réactive les projets. Ce fichier donne accès à ton compte ChatGPT : ne le mets que dans tes propres dépôts privés. Quand la connexion expire (environ une semaine sans usage), l'issue le signale et Claude prend le relais : refais `codex login` puis mets le secret à jour.

### 5. Installer l'app sur l'iPhone

Il faut un Mac avec Xcode et [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
cd ios && xcodegen generate && open Atelier.xcodeproj
```

Dans Xcode : cible **Atelier** › Signing & Capabilities › **Team** : ton identifiant Apple. Si Xcode refuse l'identifiant `com.nolansvt.atelier`, remplace-le par un nom à toi. Branche l'iPhone, active le mode développeur (Réglages › Confidentialité et sécurité), choisis-le comme destination, puis **Run**.

Avec un identifiant Apple gratuit, l'app cesse de s'ouvrir au bout de 7 jours : rebranche l'iPhone et relance **Run**. Avec un compte développeur payant, elle tient un an.

### 6. Réglages de l'app

Au premier lancement, l'app s'ouvre sur Réglages : colle le jeton du téléphone (étape 3) et la clé Gemini (étape 2). Ils sont rangés dans le trousseau de l'iPhone, jamais dans un fichier ni sur GitHub. Si ce dépôt ne s'appelle pas `maestro`, indique son nom dans Réglages › Comptes et clés.

L'app s'appelait Atelier : son identifiant, la cible Xcode et les fichiers `atelier.config.json` et `.atelier.json` gardent ce nom, pour ne perdre ni tes données ni les projets déjà activés.

À la première ouverture dans Xcode, accepte le module de compilation de SwiftTerm (« Trust & Enable »).

## Utilisation

1. **Projets** : touche **Activer** sur un dépôt. L'activation (environ une minute, puis le projet passe seul dans les projets actifs) ajoute `.github/workflows/agents.yml`, `AGENTS.md`, `@AGENTS.md` dans `CLAUDE.md`, les clés et les labels `claude`, `agy`, `codex`, `agent:en-cours`, `agent:echec`. La relancer ne crée ni commit ni doublon.
2. **Demande** : écris librement. L'assistant reformule ta demande, ou te pose quelques questions (Réglages › Rédaction des demandes). Tu peux aussi rédiger sans lui. Choisis le moteur, puis **Envoyer** : l'app crée l'issue.
3. **Suivi** : l'état de chaque demande (en attente, en cours, PR prête, échec), le moteur, le lien vers la PR. **Continuer** ajoute un commentaire `/agent …` qui relance un agent et ouvre une nouvelle PR.

Seuls tes propres commentaires, sur tes propres issues, déclenchent un agent ; le Suivi ne montre que tes issues. Un agent ne peut pas pousser sur `main` : il travaille sans aucun jeton GitHub, et c'est le workflow qui publie ensuite son travail sur une branche `agent/<issue>-<moteur>-<run>` avec une PR « Closes #N ». Chaque moteur ne reçoit que sa propre clé.

Dans le texte d'une demande, `#claude`, `#agy` ou `#codex` impose le moteur.

## Réglages des moteurs

- **Par défaut** : `atelier.config.json` dans ce dépôt, valable pour tous les projets.
- **Ce projet** : `.atelier.json` à la racine du projet. Il ne contient que les valeurs qui diffèrent des défauts.

Les deux se modifient dans l'app : les modèles communs en haut de Réglages, ceux d'un projet en touchant son nom juste en dessous. Un changement de modèle est enregistré aussitôt. Un `.atelier.json` illisible n'empêche pas le travail : les réglages par défaut s'appliquent et un avertissement apparaît dans le commentaire de l'issue.

| Réglage | Rôle | Défaut |
|---|---|---|
| `moteurParDefaut` | `auto`, `claude`, `agy` ou `codex` | `auto` |
| `tri.seuil` | Score à partir duquel Claude prend la tâche | `3` |
| `tri.designVersAntigravity` | Le design et les images vont chez Antigravity, même s'ils sont gros | `true` |
| `tri.motsGros` / `motsPetits` / `motsDesign` | Mots qui orientent le tri (sans accents ni majuscules) | voir le fichier |
| `claude.modele` | Modèle Claude | `sonnet` |
| `claude.etapesMax` | Nombre d'étapes maximum : moins d'étapes, moins de tokens | `15` |
| `antigravity.modele` | Modèle Antigravity (vide : celui par défaut) | vide |
| `antigravity.repliSurClaude` | Claude reprend si Antigravity échoue | `true` |
| `codex.modele` | Modèle Codex (vide : celui du compte ChatGPT) | vide |
| `codex.repliSurClaude` | Claude reprend si Codex échoue | `true` |
| `resultat.branche` | Nom des branches (`{issue}`, `{moteur}`, `{run}`) | `agent/{issue}-{moteur}-{run}` |

Les modèles se choisissent dans un menu ; « Autre… » permet de saisir un identifiant absent de la liste. Ceux qu'Antigravity et Codex acceptent dépendent de ton abonnement : `agy models` et `codex debug models` les listent.

Le score du tri : +3 par mot de grosse tâche, −2 par mot de petite tâche, +1 tous les 400 caractères, +2 si la demande cite plus de 3 fichiers. La raison du choix est écrite dans le commentaire de l'issue.

## Aperçu, utilisation et serveurs

- **Ce que Claude a fait** (Suivi → une demande) : son résumé, puis chaque étape à déplier (fichiers lus et changés, recherches, commandes). Pour Antigravity et Codex, le résumé seulement. Sur un dépôt public, ces étapes sont publiques.
- **Aperçu** (Suivi) : le site en ligne, une page statique ou des captures du dépôt. Pour un site qui tourne sur un serveur, donne son adresse en https sous l'aperçu ou dans les réglages du projet ; tu peux t'y connecter, la session est gardée. Une app native sans capture montre le site du dépôt `<projet>-site` s'il existe.
- **Utilisation des IA** : la part utilisée de chaque limite, relevée toutes les 30 minutes tant que l'app est ouverte (Réglages › Relevé automatique). Chaque relevé envoie un tout petit message à Claude, ce qui démarre sa fenêtre de 5 h si aucune n'est en cours.
- **Serveurs (VPS)** : un terminal SSH avec des raccourcis de commandes, par mot de passe ou avec la clé de l'iPhone. Mots de passe et clé restent dans le trousseau de l'iPhone. L'identité du serveur est à confirmer à la première connexion, puis vérifiée à chaque fois. Face ID (ou le code de l'iPhone) est demandé avant chaque accès.
- **Commandes par projet** (Réglages → le projet → *Commandes sur le VPS*) : choisis le serveur, le dossier et les commandes, par exemple la mise à jour du site. *Proposer d'après le dépôt* reprend la section « Mise à jour » de `deploy/README.md` ou du `README.md`. Elles se lancent depuis le Suivi ou juste après un merge, après confirmation ; la première erreur arrête tout et le résultat s'affiche. Garde l'app ouverte jusqu'à la fin : une connexion coupée interrompt la commande.
- **Notifications immédiates** (Réglages → *Notifications immédiates*) : GitHub prévient l'iPhone dès la fin d'une demande, par l'app gratuite [ntfy](https://ntfy.sh). Active l'option, installe ntfy, colle ton sujet, puis envoie un essai. Le message ne contient que le projet, le numéro de la demande et l'IA. Le sujet est gardé dans le secret `NTFY_TOPIC` de chaque projet.

## Notes partagées entre moteurs

Chaque projet activé a un `AGENTS.md`. Les agents le lisent avant de commencer (conventions du projet) et y ajoutent une ligne au « Journal » après chaque intervention. C'est ce qui relie Claude, Antigravity et Codex d'une demande à l'autre.

## En cas de problème

- **« Jeton GitHub refusé »** dans l'app : le jeton du téléphone a expiré ou n'a pas les bons droits (étape 3).
- **Une activation ne donne rien** : regarde le dernier passage de « Activer un projet » dans l'onglet Actions de ce dépôt.
- **« Clé manquante — relance l'activation du projet »** sur une issue : un secret manque dans le projet ; vérifie les secrets de ce dépôt (étape 4) puis réactive le projet.
- **Quota Gemini épuisé** : l'assistant le signale ; utilise « Rédiger sans assistant ». Côté Actions, Antigravity échoue et Claude prend le relais si `repliSurClaude` est activé.
- **La PR n'est pas créée** : le commentaire ❌ de l'issue dit pourquoi (réglage « Allow GitHub Actions to create pull requests », ou fichiers de `.github/workflows` que GitHub interdit de publier depuis Actions).

## Développement

```bash
npm test                                  # tri, prompt, fusion des réglages (Node 22+)
cd ios/AtelierCore && swift test          # cœur de l'app : client GitHub, assistant, réglages
```

La CI lance `npm test`, `shellcheck`, `actionlint` et les tests Swift (ces derniers seulement si le dépôt est public : un runner macOS coûte dix fois plus de minutes sur un dépôt privé).

Pour essayer l'app sans compte, active l'argument `-demo` du schéma (Product › Scheme › Edit Scheme › Run › Arguments) : les réponses de GitHub et de Gemini sont simulées, rien ne part sur le réseau.

| Dossier | Contenu |
|---|---|
| `lib/`, `router/` | Fusion des réglages, tri, prompt (utilisés par Actions) |
| `scripts/` | Exécution de Claude, d'Antigravity et de Codex, PR, activation |
| `templates/` | Fichiers installés dans chaque projet |
| `ios/Atelier/` | L'app SwiftUI (écrans, thème, trousseau, mode démo) |
| `ios/AtelierCore/` | Le cœur testé : API GitHub, assistant Gemini, réglages ; `MaestroSSH` : connexion et terminal SSH |
| `docs/superpowers/` | Spec et plan d'origine |
