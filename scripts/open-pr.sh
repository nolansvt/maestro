#!/usr/bin/env bash
# Publie les changements du moteur : nouvelle pull request, ou commit ajouté à celle de la demande.
# Usage : open-pr.sh <engine> <issue> <reason> <config.json>
# Variables facultatives : ISSUE_TITLE, ATELIER_WARNING, ATELIER_BASE (commit de départ),
#                          ATELIER_PR et ATELIER_PR_BRANCH (PR ouverte à compléter),
#                          GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT.
# Écrit pr= et branch= dans $GITHUB_OUTPUT quand quelque chose a été publié.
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
  printf '%s\n' "$1" > "${ATELIER_TMP:-/tmp}/agent-echec.md"
  echo "$1" >&2
  exit 1
}

tmp=${ATELIER_TMP:-/tmp}
here=$(cd "$(dirname "$0")/.." && pwd)
usage=$(node "$here/lib/usage.mjs" marker "$tmp"/agent-usage-*.json || true)

publie() {
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    printf 'pr=%s\nbranch=%s\n' "$1" "$2" >> "$GITHUB_OUTPUT"
  fi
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
  gh issue comment "$issue" --body "Aucun changement produit par $name ($reason).$warning
$usage"
  exit 0
fi

if git diff --cached --name-only | grep -q '^\.github/workflows/'; then
  fail "$name a modifié des fichiers de .github/workflows : GitHub interdit de les publier depuis Actions. Fais cette partie à la main, ou reformule la demande sans toucher aux workflows."
fi

git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
# L'app fait confiance aux commentaires HTML du robot : le texte du moteur ne doit pas pouvoir en contenir.
summary=$(head -c 20000 "$tmp/agent-summary.md" 2>/dev/null | sed 's/<!--/<! --/g' || true)

if [ -n "${ATELIER_PR:-}" ]; then
  git commit -q -m "agent($engine): #$issue (suite)"
  git push -q origin "HEAD:refs/heads/$ATELIER_PR_BRANCH" \
    || fail "La branche $ATELIER_PR_BRANCH a changé pendant le travail de $name. Relance « Continuer »."
  publie "$ATELIER_PR" "$ATELIER_PR_BRANCH"
  gh issue comment "$issue" --body "Pull request mise à jour : ${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/pull/$ATELIER_PR
Moteur : $name — $reason$warning

${summary:-(aucun résumé)}
$usage"
  exit 0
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

git checkout -q -b "$branch"
git commit -q -m "agent($engine): #$issue"
git push -q origin "$branch" || fail "Impossible de pousser la branche $branch (existe-t-elle déjà ?)."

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

publie "${pr_url##*/}" "$branch"
gh issue comment "$issue" --body "Pull request prête : $pr_url
Moteur : $name — $reason$warning
$usage"
