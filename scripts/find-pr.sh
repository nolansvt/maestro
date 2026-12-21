#!/usr/bin/env bash
# Cherche la PR ouverte d'une demande, pour que la suite s'y ajoute.
# Usage : find-pr.sh <issue>  — écrit number= et branch= dans $GITHUB_OUTPUT (vides si aucune).
set -euo pipefail

issue=${1:?usage : find-pr.sh <issue>}

# Jamais une PR de fork (on ne peut pas y pousser) ni une branche qui serait la branche cible.
found=$(gh pr list --repo "${GITHUB_REPOSITORY:?}" --state open --limit 100 \
  --json number,headRefName,baseRefName,body,isCrossRepository \
  | jq -r --arg issue "$issue" '
      [.[] | select(.isCrossRepository | not)
           | select(.headRefName != .baseRefName)
           | select((.body // "") | test("\\b(closes|fixes|resolves)\\s+#" + $issue + "\\b"; "i"))]
      | max_by(.number) // empty | "\(.number) \(.headRefName)"')

{
  echo "number=${found%% *}"
  echo "branch=${found#* }"
} >> "$GITHUB_OUTPUT"
