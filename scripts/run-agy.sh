#!/usr/bin/env bash
# Fait réaliser la demande par Antigravity CLI (agy), avec la clé Gemini gratuite.
# Usage : run-agy.sh <prompt.md> <config.json>  — résumé dans /tmp/agent-summary.md, utilisation dans /tmp/agent-usage-agy.json
set -euo pipefail

prompt_file=${1:?usage : run-agy.sh <prompt.md> <config.json>}
config=${2:?usage : run-agy.sh <prompt.md> <config.json>}

if [ -z "${GEMINI_API_KEY:-}" ]; then
  echo "Clé Gemini manquante (secret GEMINI_API_KEY)." >&2
  exit 2
fi

export PATH="$HOME/.local/bin:$PATH"
if ! command -v agy >/dev/null 2>&1; then
  curl -fsSL https://antigravity.google/cli/install.sh | bash >/dev/null
fi

mkdir -p "$HOME/.gemini/antigravity-cli"
printf '{"modelProvider":"gemini"}\n' > "$HOME/.gemini/antigravity-cli/settings.json"

AGY_PROMPT=$(cat "$prompt_file")
AGY_MODEL=$(jq -r '.antigravity.modele // ""' "$config")
export AGY_PROMPT AGY_MODEL

# agy -p perd sa sortie (ou se bloque) sans terminal : `script` lui en fournit un.
# Le texte entre apostrophes est évalué par le shell lancé par `script`, pas ici.
# shellcheck disable=SC2016
cmd='agy -p "$AGY_PROMPT" --dangerously-skip-permissions ${AGY_MODEL:+--model "$AGY_MODEL"} </dev/null'
# Le moteur ne reçoit que sa propre clé, et aucun jeton GitHub.
set +e
env -u CLAUDE_CODE_OAUTH_TOKEN -u GH_TOKEN -u GITHUB_TOKEN SHELL=/bin/bash \
  timeout 30m script -qec "$cmd" /dev/null > /tmp/agent-raw.txt
code=$?
set -e
# Retire les codes de terminal et les retours chariot.
sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g' /tmp/agent-raw.txt > /tmp/agent-summary.md

# Un repli sur Claude remplace ce texte : sans ceci, la cause de l'échec serait perdue.
# Le préfixe empêche une ligne du moteur d'être prise pour une commande de GitHub Actions (« ::… »).
if [ "$code" -ne 0 ]; then
  tail -n 20 /tmp/agent-summary.md | cut -c1-500 | sed 's/^/agy | /' >&2
fi

here=$(cd "$(dirname "$0")/.." && pwd)
node "$here/lib/usage.mjs" agy /tmp/agent-summary.md /tmp/agent-usage-agy.json "$code" || echo "::warning::Utilisation d'Antigravity illisible."
exit "$code"
