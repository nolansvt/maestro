#!/usr/bin/env bash
# Rassemble ce que le moteur a produit, pour le job qui publie : changements, résumé, étapes, utilisation, code de retour.
# Usage : export-result.sh <dossier>
# Variables : ATELIER_BASE (commit de départ).
# S'exécute sur la machine du moteur : rien de ce qui sort d'ici n'est fiable (voir import-result.sh et apply-changes.sh).
set -euo pipefail

out=${1:?usage : export-result.sh <dossier>}
tmp=${ATELIER_TMP:-/tmp}
mkdir -p "$out"

for name in resultat.json agent-summary.md agent-etapes.json agent-usage-claude.json agent-usage-agy.json agent-usage-codex.json; do
  if [ -f "$tmp/$name" ]; then cp "$tmp/$name" "$out/$name"; fi
done

# Comparé au commit de départ : les commits faits par le moteur malgré la consigne sont compris.
# Les options explicites priment sur la configuration Git de cette machine.
git add -A
git diff --cached --binary --full-index --no-renames --no-ext-diff --no-textconv --no-color \
  --submodule=short --src-prefix=a/ --dst-prefix=b/ "${ATELIER_BASE:?}" > "$out/changements.patch"
