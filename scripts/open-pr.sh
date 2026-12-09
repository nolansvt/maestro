#!/usr/bin/env bash
# Crée la branche, le commit et la pull request à partir des changements du moteur.
# Usage : open-pr.sh <engine> <issue> <reason> <config.json>
# Variables facultatives : ISSUE_TITLE, ATELIER_WARNING, GITHUB_RUN_ID.
set -euo pipefail

engine=${1:?usage : open-pr.sh <engine> <issue> <reason> <config.json>}
issue=${2:?}
reason=${3:?}
config=${4:?}

case "$engine" in
  claude) name="Claude" ;;
  agy) name="Antigravity" ;;
  *) echo "Moteur inconnu : $engine" >&2; exit 1 ;;
esac

warning=""
if [ -n "${ATELIER_WARNING:-}" ]; then
  warning=$'\n\n> ⚠️ '"$ATELIER_WARNING"
fi

if [ -z "$(git status --porcelain -- . ':(exclude).atelier')" ]; then
  gh issue comment "$issue" --body "Aucun changement produit par $name ($reason).$warning"
  exit 0
fi

default_branch=$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name)
pattern=$(jq -r '.resultat.branche // "agent/{issue}-{moteur}-{run}"' "$config")
branch=${pattern//\{issue\}/$issue}
branch=${branch//\{moteur\}/$engine}
branch=${branch//\{run\}/${GITHUB_RUN_ID:-0}}
# Jamais la branche principale, jamais un nom invalide.
if [ "$branch" = "$default_branch" ] || [ "$branch" = main ] || [ "$branch" = master ] \
  || ! git check-ref-format --branch "$branch" >/dev/null 2>&1; then
  branch="agent/$issue-$engine-${GITHUB_RUN_ID:-0}"
fi

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git checkout -b "$branch"
git add -A -- . ':(exclude).atelier'
git commit -q -m "agent($engine): #$issue"
git push -q origin "$branch"

summary=$(head -c 20000 /tmp/agent-summary.md 2>/dev/null || true)
body_file=$(mktemp)
{
  printf 'Closes #%s\n\n' "$issue"
  printf '**Moteur :** %s — %s\n\n' "$name" "$reason"
  printf '### Résumé\n\n%s\n' "${summary:-(aucun résumé)}"
} > "$body_file"

pr_url=$(gh pr create --base "$default_branch" --head "$branch" \
  --title "agent($engine): ${ISSUE_TITLE:-demande #$issue}" --body-file "$body_file")

gh issue comment "$issue" --body "Pull request prête : $pr_url
Moteur : $name — $reason$warning"
