#!/usr/bin/env bash
# Crée la branche, le commit et la pull request à partir des changements du moteur.
# Usage : open-pr.sh <engine> <issue> <reason> <config.json>
# Variables facultatives : ISSUE_TITLE, ATELIER_WARNING, ATELIER_BASE (commit de départ),
#                          GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT.
# En cas d'échec expliqué, le message est écrit dans /tmp/agent-echec.md (repris par le workflow).
set -euo pipefail

engine=${1:?usage : open-pr.sh <engine> <issue> <reason> <config.json>}
issue=${2:?}
reason=${3:?}
config=${4:?}

case "$engine" in
  claude) name="Claude" ;;
  agy) name="Antigravity" ;;
  codex) name="Codex" ;;
  *) echo "Moteur inconnu : $engine" >&2; exit 1 ;;
esac

fail() {
  printf '%s\n' "$1" > /tmp/agent-echec.md
  echo "$1" >&2
  exit 1
}

warning=""
if [ -n "${ATELIER_WARNING:-}" ]; then
  warning=$'\n\n> ⚠️ '"$ATELIER_WARNING"
fi

# Si le moteur a commité malgré la consigne, ses commits redeviennent des changements à publier.
if [ -n "${ATELIER_BASE:-}" ] && [ "$(git rev-parse HEAD)" != "$ATELIER_BASE" ]; then
  git reset -q --soft "$ATELIER_BASE"
fi

git add -A
if git diff --cached --quiet; then
  gh issue comment "$issue" --body "Aucun changement produit par $name ($reason).$warning"
  exit 0
fi

if git diff --cached --name-only | grep -q '^\.github/workflows/'; then
  fail "$name a modifié des fichiers de .github/workflows : GitHub interdit de les publier depuis Actions. Fais cette partie à la main, ou reformule la demande sans toucher aux workflows."
fi

default_branch=$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name)
run="${GITHUB_RUN_ID:-0}-${GITHUB_RUN_ATTEMPT:-1}"
pattern=$(jq -r '.resultat.branche // "agent/{issue}-{moteur}-{run}"' "$config")
branch=${pattern//\{issue\}/$issue}
branch=${branch//\{moteur\}/$engine}
branch=${branch//\{run\}/$run}
# Jamais la branche principale, jamais un nom invalide.
if [ "$branch" = "$default_branch" ] || [ "$branch" = main ] || [ "$branch" = master ] \
  || ! git check-ref-format --branch "$branch" >/dev/null 2>&1; then
  branch="agent/$issue-$engine-$run"
fi

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git checkout -q -b "$branch"
git commit -q -m "agent($engine): #$issue"
git push -q origin "$branch" || fail "Impossible de pousser la branche $branch (existe-t-elle déjà ?)."

summary=$(head -c 20000 /tmp/agent-summary.md 2>/dev/null || true)
body_file=$(mktemp)
{
  printf 'Closes #%s\n\n' "$issue"
  printf '**Moteur :** %s — %s\n\n' "$name" "$reason"
  printf '### Résumé\n\n%s\n' "${summary:-(aucun résumé)}"
} > "$body_file"

if ! pr_url=$(gh pr create --base "$default_branch" --head "$branch" \
  --title "agent($engine): ${ISSUE_TITLE:-demande #$issue}" --body-file "$body_file"); then
  fail "La branche $branch est publiée, mais GitHub a refusé la pull request. Coche « Allow GitHub Actions to create and approve pull requests » (Settings › Actions › General du projet), puis ouvre la PR à la main."
fi

gh issue comment "$issue" --body "Pull request prête : $pr_url
Moteur : $name — $reason$warning"
