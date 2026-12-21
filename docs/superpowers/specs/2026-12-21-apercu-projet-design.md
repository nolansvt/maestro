# Aperçu du projet dans le Suivi

**But** : voir le résultat d'un projet depuis l'iPhone, sans ouvrir un commit ni une PR.

## Comportement

- Une carte « Aperçu du projet » en haut du Suivi, **repliée par défaut**. Rien n'est chargé tant qu'elle est fermée.
- Ouverte, elle montre la version actuelle (branche par défaut). Des pastilles passent à chaque PR ouverte.
- Changer de projet la referme. Un nouveau commit ou une actualisation la recharge.

## Ce qui est affiché, dans l'ordre

1. Le site en ligne : adresse « Website » du dépôt (https), sinon GitHub Pages.
2. La page statique (`index.html`, ou dans `docs/`, `public/`, `dist/`), avec ses styles, scripts et images intégrés.
   Les pages à compiler (React, Vite…) sont ignorées : elles s'afficheraient vides.
3. Les captures d'écran du dépôt, sinon l'icône de l'app. Pour une app native, cette étape passe avant la 2.
4. Sinon, un message qui dit quoi ajouter.

Pour une PR : l'URL de déploiement citée dans la PR, sinon la page statique lue sur sa branche.

## Contraintes

- Dépôts privés : tout passe par l'API GitHub avec le jeton (droit `Contents` déjà demandé), jamais par une URL publique.
- Aucune permission ni dépendance en plus.

## Approches

| Approche | Compromis |
|---|---|
| **Carte en haut du Suivi (choisie, repliée par défaut)** | Un toucher, pas de réseau inutile |
| Onglet dédié | Plus grand, mais un cinquième onglet |
| Dans chaque carte de PR | Lourd à charger, ne montre pas la branche principale |

## Hors périmètre

Compiler une app Swift ou un projet Vite pour en produire une image.
