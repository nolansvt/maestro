#!/usr/bin/env bash
# Active Maestro sur un projet : workflow appelant, AGENTS.md, CLAUDE.md, secrets et labels.
# Usage : activate.sh <propriétaire/dépôt>
# Variables : GH_TOKEN (jeton de l'atelier), CLAUDE_CODE_OAUTH_TOKEN, GEMINI_API_KEY,
#             CODEX_AUTH_JSON (facultatif : Codex), NTFY_TOPIC (facultatif : notifications immédiates),
#             ATELIER_REPO (défaut : $GITHUB_REPOSITORY).
set -euo pipefail

repo=${1:?usage : activate.sh <propriétaire/dépôt>}
atelier=${ATELIER_REPO:-${GITHUB_REPOSITORY:?ATELIER_REPO ou GITHUB_REPOSITORY requis}}
here=$(cd "$(dirname "$0")/.." && pwd)

for name in CLAUDE_CODE_OAUTH_TOKEN GEMINI_API_KEY; do
  if [ -z "${!name:-}" ]; then
    echo "Secret $name absent de l'atelier : ajoute-le dans les secrets du dépôt $atelier." >&2
    exit 2
  fi
done

gh auth setup-git >/dev/null
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gh repo clone "$repo" "$work/projet" -- -q
cd "$work/projet"

mkdir -p .github/workflows
sed "s#__ATELIER__#$atelier#g" "$here/templates/agents-caller.yml" > .github/workflows/agents.yml
[ -f AGENTS.md ] || cp "$here/templates/AGENTS.md" AGENTS.md
if [ ! -f CLAUDE.md ]; then
  cp "$here/templates/CLAUDE.md" CLAUDE.md
elif ! grep -qxF '@AGENTS.md' CLAUDE.md; then
  printf '\n@AGENTS.md\n' >> CLAUDE.md
fi

git add .github/workflows/agents.yml AGENTS.md CLAUDE.md
if git diff --cached --quiet; then
  echo "Fichiers déjà en place, aucun commit."
else
  git config user.name "github-actions[bot]"
  git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
  git commit -q -m "chore: activer Maestro"
  git push -q origin HEAD
  echo "Fichiers d'activation poussés."
fi

printf '%s' "$CLAUDE_CODE_OAUTH_TOKEN" | gh secret set CLAUDE_CODE_OAUTH_TOKEN --repo "$repo"
printf '%s' "$GEMINI_API_KEY" | gh secret set GEMINI_API_KEY --repo "$repo"
if [ -n "${CODEX_AUTH_JSON:-}" ]; then
  printf '%s' "$CODEX_AUTH_JSON" | gh secret set CODEX_AUTH_JSON --repo "$repo"
fi
if [ -n "${NTFY_TOPIC:-}" ]; then
  printf '%s' "$NTFY_TOPIC" | gh secret set NTFY_TOPIC --repo "$repo"
fi

gh label create claude --repo "$repo" --color D97757 --description "Confié à Claude Code" --force
gh label create agy --repo "$repo" --color 4285F4 --description "Confié à Antigravity" --force
gh label create codex --repo "$repo" --color 7C5CC4 --description "Confié à Codex" --force
gh label create "agent:en-cours" --repo "$repo" --color FBCA04 --description "Un agent travaille" --force
gh label create "agent:echec" --repo "$repo" --color B60205 --description "L'agent a échoué" --force

# Autorise GITHUB_TOKEN à ouvrir des pull requests (réglage désactivé par défaut),
# sans toucher aux permissions par défaut des workflows existants du projet.
current=$(gh api "repos/$repo/actions/permissions/workflow" --jq .default_workflow_permissions 2>/dev/null || true)
if [ -z "$current" ] || ! gh api -X PUT "repos/$repo/actions/permissions/workflow" \
  -f default_workflow_permissions="$current" -F can_approve_pull_request_reviews=true >/dev/null 2>&1; then
  echo "::warning::Impossible d'autoriser les pull requests par GitHub Actions sur $repo (droit Administration du jeton). À cocher à la main : Settings → Actions → General."
fi

echo "Projet $repo activé."
