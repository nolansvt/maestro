#!/usr/bin/env bash
# Fait réaliser la demande par Claude Code (abonnement, via CLAUDE_CODE_OAUTH_TOKEN).
# Usage : run-claude.sh <prompt.md> <config.json>  — résumé dans /tmp/agent-summary.md, utilisation dans /tmp/agent-usage-claude.json
set -euo pipefail

prompt_file=${1:?usage : run-claude.sh <prompt.md> <config.json>}
config=${2:?usage : run-claude.sh <prompt.md> <config.json>}

if [ -z "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]; then
  echo "Clé Claude manquante (secret CLAUDE_CODE_OAUTH_TOKEN)." >&2
  exit 2
fi

if ! command -v claude >/dev/null 2>&1; then
  npm i -g @anthropic-ai/claude-code >/dev/null
fi

model=$(jq -r '.claude.modele // "sonnet"' "$config")
max_turns=$(jq -r '.claude.etapesMax // 15' "$config")

# Le flux JSON donne aussi l'utilisation réelle de l'abonnement.
# Le moteur ne reçoit que sa propre clé, et aucun jeton GitHub.
set +e
env -u GEMINI_API_KEY -u GH_TOKEN -u GITHUB_TOKEN \
  claude -p "$(cat "$prompt_file")" \
  --model "$model" \
  --max-turns "$max_turns" \
  --output-format stream-json --verbose \
  --dangerously-skip-permissions > /tmp/claude-stream.jsonl
code=$?
set -e

here=$(cd "$(dirname "$0")/.." && pwd)
node "$here/lib/usage.mjs" claude /tmp/claude-stream.jsonl /tmp/agent-usage-claude.json /tmp/agent-summary.md \
  || echo "::warning::Utilisation de Claude illisible."
node "$here/lib/etapes.mjs" claude /tmp/claude-stream.jsonl /tmp/agent-etapes.json \
  || echo "::warning::Étapes de Claude illisibles."
exit "$code"
