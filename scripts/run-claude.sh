#!/usr/bin/env bash
# Fait réaliser la demande par Claude Code (abonnement, via CLAUDE_CODE_OAUTH_TOKEN).
# Usage : run-claude.sh <prompt.md> <config.json>  — résumé dans /tmp/agent-summary.md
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

# Le moteur ne reçoit que sa propre clé, et aucun jeton GitHub.
env -u GEMINI_API_KEY -u GH_TOKEN -u GITHUB_TOKEN \
  claude -p "$(cat "$prompt_file")" \
  --model "$model" \
  --max-turns "$max_turns" \
  --dangerously-skip-permissions > /tmp/agent-summary.md
