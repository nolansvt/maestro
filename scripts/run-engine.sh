#!/usr/bin/env bash
# Lance le moteur choisi, avec repli sur Claude si le projet l'autorise.
# Usage : run-engine.sh <engine> <prompt.md> <config.json>
# Variables : ATELIER_BASE (commit de départ, repris avant un repli).
# Écrit $ATELIER_TMP/resultat.json : { moteur, code, premierCode } (premierCode : code du moteur choisi au départ).
set -uo pipefail

engine=${1:?usage : run-engine.sh <engine> <prompt.md> <config.json>}
prompt=${2:?}
config=${3:?}
tmp=${ATELIER_TMP:-/tmp}
here=$(cd "$(dirname "$0")" && pwd)

case "$engine" in
  claude) section=claude ;;
  agy) section=antigravity ;;
  codex) section=codex ;;
  *) echo "Moteur inconnu : $engine" >&2; exit 1 ;;
esac

"$here/run-$engine.sh" "$prompt" "$config"
code=$?
first_code=$code

if [ "$code" -ne 0 ] && [ "$engine" != claude ] && [ "$(jq -r ".$section.repliSurClaude" "$config")" = true ]; then
  echo "::warning::$engine a échoué (code $code), repli sur Claude."
  git reset -q --hard "${ATELIER_BASE:?}" && git clean -fdq
  engine=claude
  "$here/run-claude.sh" "$prompt" "$config"
  code=$?
fi

jq -nc --arg moteur "$engine" --argjson code "$code" --argjson premierCode "$first_code" \
  '{moteur: $moteur, code: $code, premierCode: $premierCode}' > "$tmp/resultat.json"
exit "$code"
