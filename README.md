# Atelier

Une app pour l'iPhone qui confie du travail à **Claude Code** ou à **Antigravity** sur n'importe lequel de tes dépôts GitHub, Mac éteint. Tu écris ta demande, l'assistant (Gemini) la met au propre en issue, puis GitHub Actions la fait réaliser et ouvre une pull request.

- **Auto** (par défaut) : le design, les images et les petites tâches partent chez Antigravity, les grosses chez Claude.
- **Antigravity** ou **Claude** : tu choisis toi-même, sans tri.
- Aucun crédit API payant : Claude passe par ton abonnement, Antigravity et l'assistant par la clé Gemini gratuite.

Ce dépôt contient tout : les réglages par défaut, le tri, les workflows et l'app (`app/`, publiée sur GitHub Pages).

## Mise en route (une seule fois)

Le dépôt doit être **public** : c'est nécessaire pour GitHub Pages gratuit et pour que tes autres dépôts puissent appeler son workflow. Il ne contient aucun secret.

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

| | Jeton du téléphone | Jeton de l'atelier (`ATELIER_GH_TOKEN`) |
|---|---|---|
| Sert à | lister les dépôts, créer les issues, suivre les PR, modifier les réglages, lancer l'activation | activer un projet : workflow, secrets, labels |
| Lecture et écriture | Contents, Issues, Actions | Contents, Issues, Secrets, Workflows, Administration |
| Lecture | Metadata, Pull requests | Metadata |

*Administration* sert à cocher pour toi « Allow GitHub Actions to create pull requests » sur chaque projet. Sans elle, l'activation laisse un avertissement dans son journal et une demande échouera avec un message t'invitant à cocher la case à la main (Settings › Actions › General).

> **Attention :** l'app vit sur `https://<ton-compte>.github.io`, une adresse partagée par tous tes sites GitHub Pages. Un script présent sur l'un d'eux pourrait lire le jeton et la clé enregistrés dans l'app. Ne publie pas sur Pages de site qui charge des scripts tiers, ou sers l'app depuis un domaine à part (Settings › Pages › Custom domain).

### 4. Secrets de ce dépôt

Dans Settings › Secrets and variables › Actions de ce dépôt, ajoute :

| Secret | Valeur |
|---|---|
| `CLAUDE_CODE_OAUTH_TOKEN` | le jeton de l'étape 1 |
| `GEMINI_API_KEY` | la clé de l'étape 2 |
| `ATELIER_GH_TOKEN` | le jeton de l'atelier (étape 3) |

L'activation recopie les deux premiers dans chaque projet activé.

### 5. GitHub Pages

Settings › Pages › Source : **GitHub Actions**. Le workflow « Publier l'app » met l'app en ligne à chaque modification de `app/` sur `main`, à l'adresse `https://<ton-compte>.github.io/<ce-dépôt>/`.

### 6. L'app sur l'écran d'accueil

Ouvre cette adresse dans Safari, puis Partager › **Sur l'écran d'accueil**.

### 7. Réglages de l'app

Au premier lancement, l'app s'ouvre sur Réglages : colle le jeton du téléphone (étape 3) et la clé Gemini (étape 2). Ils restent sur le téléphone. Si ce dépôt ne s'appelle pas `maestro`, indique son nom dans Réglages › App › Avancé.

## Utilisation

1. **Projets** : touche **Activer** sur un dépôt. L'activation (une à deux minutes) ajoute `.github/workflows/agents.yml`, `AGENTS.md`, `@AGENTS.md` dans `CLAUDE.md`, les deux clés et les labels `claude`, `agy`, `agent:en-cours`, `agent:echec`. La relancer ne crée ni commit ni doublon.
2. **Demande** : écris librement. L'assistant reformule ta demande, ou te pose quelques questions (Réglages › App). Tu peux aussi rédiger sans lui. Choisis le moteur, puis **Envoyer** : l'app crée l'issue.
3. **Suivi** : l'état de chaque demande (en attente, en cours, PR prête, échec), le moteur, le lien vers la PR. **Continuer** ajoute un commentaire `/agent …` qui relance un agent et ouvre une nouvelle PR.

Seuls tes propres commentaires, sur tes propres issues, déclenchent un agent ; le Suivi ne montre que tes issues. Un agent ne peut pas pousser sur `main` : il travaille sans aucun jeton GitHub, et c'est le workflow qui publie ensuite son travail sur une branche `agent/<issue>-<moteur>-<run>` avec une PR « Closes #N ». Chaque moteur ne reçoit que sa propre clé.

Dans le texte d'une demande, `#claude` ou `#agy` impose le moteur.

## Réglages des moteurs

- **Par défaut** : `atelier.config.json` dans ce dépôt, valable pour tous les projets.
- **Ce projet** : `.atelier.json` à la racine du projet. Il ne contient que les valeurs qui diffèrent des défauts.

Les deux se modifient dans l'app (Réglages › Par défaut / Ce projet). Un `.atelier.json` illisible n'empêche pas le travail : les réglages par défaut s'appliquent et un avertissement apparaît dans le commentaire de l'issue.

| Réglage | Rôle | Défaut |
|---|---|---|
| `moteurParDefaut` | `auto`, `claude` ou `agy` | `auto` |
| `tri.seuil` | Score à partir duquel Claude prend la tâche | `3` |
| `tri.designVersAntigravity` | Le design et les images vont chez Antigravity, même s'ils sont gros | `true` |
| `tri.motsGros` / `motsPetits` / `motsDesign` | Mots qui orientent le tri (sans accents ni majuscules) | voir le fichier |
| `claude.modele` | Modèle Claude | `sonnet` |
| `claude.etapesMax` | Nombre d'étapes maximum : moins d'étapes, moins de tokens | `15` |
| `antigravity.modele` | Modèle Antigravity (vide : celui par défaut) | vide |
| `antigravity.repliSurClaude` | Claude reprend si Antigravity échoue | `true` |
| `resultat.branche` | Nom des branches (`{issue}`, `{moteur}`, `{run}`) | `agent/{issue}-{moteur}-{run}` |

Le score du tri : +3 par mot de grosse tâche, −2 par mot de petite tâche, +1 tous les 400 caractères, +2 si la demande cite plus de 3 fichiers. La raison du choix est écrite dans le commentaire de l'issue.

## Notes partagées entre moteurs

Chaque projet activé a un `AGENTS.md`. Les agents le lisent avant de commencer (conventions du projet) et y ajoutent une ligne au « Journal » après chaque intervention. C'est ce qui relie Claude et Antigravity d'une demande à l'autre.

## En cas de problème

- **« Jeton GitHub refusé »** dans l'app : le jeton du téléphone a expiré ou n'a pas les bons droits (étape 3).
- **Une activation ne donne rien** : regarde le dernier passage de « Activer un projet » dans l'onglet Actions de ce dépôt.
- **« Clé manquante — relance l'activation du projet »** sur une issue : un secret manque dans le projet ; vérifie les secrets de ce dépôt (étape 4) puis réactive le projet.
- **Quota Gemini épuisé** : l'assistant le signale ; utilise « Rédiger sans assistant ». Côté Actions, Antigravity échoue et Claude prend le relais si `repliSurClaude` est activé.
- **La PR n'est pas créée** : le commentaire ❌ de l'issue dit pourquoi (réglage « Allow GitHub Actions to create pull requests », ou fichiers de `.github/workflows` que GitHub interdit de publier depuis Actions).

## Développement

```bash
npm test
```

Node 20 ou plus, aucune dépendance. La CI lance aussi `shellcheck` et `actionlint`.

| Dossier | Contenu |
|---|---|
| `lib/`, `router/` | Fusion des réglages, tri, prompt (utilisés par Actions) |
| `scripts/` | Exécution de Claude et d'Antigravity, PR, activation |
| `templates/` | Fichiers installés dans chaque projet |
| `app/` | L'app iPhone (HTML/JS sans build) |
| `docs/superpowers/` | Spec et plan d'origine |
