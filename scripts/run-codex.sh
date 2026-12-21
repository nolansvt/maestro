#!/usr/bin/env bash
# Fait réaliser la demande par Codex (abonnement ChatGPT, via CODEX_AUTH_JSON).
# Usage : run-codex.sh <prompt.md> <config.json>  — résumé dans /tmp/agent-summary.md, utilisation dans /tmp/agent-usage-codex.json
# Codes : 2 = secret absent, 3 = connexion ChatGPT expirée, autre = échec de Codex.
set -euo pipefail

prompt_file=${1:?usage : run-codex.sh <prompt.md> <config.json>}
config=${2:?usage : run-codex.sh <prompt.md> <config.json>}

if [ -z "${CODEX_AUTH_JSON:-}" ]; then
  echo "Connexion Codex manquante (secret CODEX_AUTH_JSON)." >&2
  exit 2
fi

if ! command -v codex >/dev/null 2>&1; then
  npm i -g @openai/codex >/dev/null
fi

# auth.json (base64) dans un dossier privé au job, lisible par l'utilisateur seul.
CODEX_HOME=$(mktemp -d)
export CODEX_HOME
trap 'rm -rf "$CODEX_HOME"' EXIT
umask 077
if ! printf '%s' "$CODEX_AUTH_JSON" | base64 -d > "$CODEX_HOME/auth.json" 2>/dev/null || ! jq -e . "$CODEX_HOME/auth.json" >/dev/null 2>&1; then
  echo "Secret CODEX_AUTH_JSON illisible : il doit contenir ~/.codex/auth.json encodé en base64." >&2
  exit 2
fi

model=$(jq -r '.codex.modele // ""' "$config")

# Le moteur ne reçoit que sa propre connexion, et aucun jeton GitHub.
# Le runner est jetable et l'agent n'a aucun jeton : pas de bac à sable en plus.
set +e
env -u CODEX_AUTH_JSON -u CLAUDE_CODE_OAUTH_TOKEN -u GEMINI_API_KEY -u GH_TOKEN -u GITHUB_TOKEN \
  codex exec --sandbox danger-full-access ${model:+--model "$model"} \
  --output-last-message /tmp/agent-summary.md \
  "$(cat "$prompt_file")" 2>&1 | tee /tmp/codex.log
code=${PIPESTATUS[0]}
set -e

here=$(cd "$(dirname "$0")/.." && pwd)
rollout=$(find "$CODEX_HOME/sessions" -name 'rollout-*.jsonl' 2>/dev/null | sort | tail -1 || true)
if [ -n "$rollout" ]; then
  node "$here/lib/usage.mjs" codex "$rollout" /tmp/agent-usage-codex.json || echo "::warning::Utilisation de Codex illisible."
fi

if [ "$code" -ne 0 ] && grep -qiE '401|unauthori[sz]ed|refresh token|log ?in again|codex login' /tmp/codex.log; then
  exit 3
fi
exit "$code"
