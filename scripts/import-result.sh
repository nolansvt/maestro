#!/usr/bin/env bash
# Lit le résultat du moteur sur la machine qui publie. L'artefact n'est pas fiable : seules des valeurs connues passent.
# Usage : import-result.sh <artefact> <moteur prévu> <raison du tri>
# Variables : AGENT_RESULT (résultat du job du moteur).
# Écrit engine=, reason= et pret=oui|non dans $GITHUB_OUTPUT ; copie résumé, étapes et utilisation dans $ATELIER_TMP.
# Si le moteur a échoué, l'explication est écrite dans $ATELIER_TMP/agent-echec.md (reprise par le workflow).
set -euo pipefail

artefact=${1:?usage : import-result.sh <artefact> <moteur prévu> <raison du tri>}
planned=${2:?}
reason=${3:?}
tmp=${ATELIER_TMP:-/tmp}

nom() { case "$1" in claude) echo Claude ;; agy) echo Antigravity ;; codex) echo Codex ;; esac; }
fichier() { [ -f "$1" ] && [ ! -L "$1" ]; }

for name in agent-summary.md agent-etapes.json agent-usage-claude.json agent-usage-agy.json agent-usage-codex.json; do
  if fichier "$artefact/$name"; then cp "$artefact/$name" "$tmp/$name"; fi
done

# Une valeur inattendue devient vide : le moteur prévu est gardé, et rien n'est publié.
lire() {
  if fichier "$artefact/resultat.json"; then
    jq -rs --arg champ "$1" --arg forme "$2" \
      'if length == 1 and (.[0] | type) == "object" then .[0][$champ] | tostring | select(test($forme)) else empty end' \
      "$artefact/resultat.json" 2>/dev/null || true
  fi
}
engine=$(lire moteur "\\A($planned|claude)\\z")
code=$(lire code '\A[0-9]{1,3}\z')
first_code=$(lire premierCode '\A[0-9]{1,3}\z')
if [ -z "$engine" ]; then engine=$planned; code=""; fi

gemini_epuise() { [ "$planned" = agy ] && jq -e '.epuise == true' "$tmp/agent-usage-agy.json" >/dev/null 2>&1; }

expired="connexion ChatGPT de Codex expirée"
if [ "$engine" != "$planned" ]; then
  if [ "$planned" = codex ] && [ "$first_code" = 3 ]; then
    reason="$reason (repli : $expired, refais codex login et mets à jour CODEX_AUTH_JSON)"
  elif gemini_epuise; then
    reason="$reason (repli : quota gratuit de Gemini épuisé)"
  else
    reason="$reason (repli : $(nom "$planned") a échoué)"
  fi
fi

ready=non
if [ "${AGENT_RESULT:-}" = success ] && [ "$code" = 0 ]; then
  ready=oui
elif [ -n "$code" ] && [ "$code" != 0 ]; then
  if [ "$engine" = codex ] && [ "$code" = 3 ]; then
    message="Connexion ChatGPT de Codex expirée : refais codex login sur ton ordinateur, puis mets à jour le secret CODEX_AUTH_JSON (voir le guide)."
  elif [ "$engine" = agy ] && gemini_epuise; then
    message="Quota gratuit de Gemini épuisé : réessaie plus tard, ou choisis Claude pour cette demande."
  elif [ "$code" = 2 ]; then
    message="Clé manquante pour $(nom "$engine") — relance l'activation du projet depuis l'app Maestro."
  else
    message="$(nom "$engine") a échoué (code $code)."
  fi
  printf '%s\n' "$message" > "$tmp/agent-echec.md"
fi

printf 'engine=%s\nreason=%s\npret=%s\n' "$engine" "$reason" "$ready" >> "$GITHUB_OUTPUT"
