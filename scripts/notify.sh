#!/usr/bin/env bash
# Prévient le téléphone de la fin d'une demande par ntfy.sh, si l'app a déposé un sujet dans les secrets.
# Usage : notify.sh
# Variables : NTFY_TOPIC, ISSUE, ENGINE, PRET (oui|non), PR (numéro, facultatif), JOB_STATUS.
# Le message passe par un service extérieur : il ne contient ni titre, ni texte de la demande.
# Une panne de ntfy ne doit jamais faire échouer la demande.
set -euo pipefail

if [ -z "${NTFY_TOPIC:-}" ]; then exit 0; fi
if ! [[ "$NTFY_TOPIC" =~ ^[A-Za-z0-9_-]{16,64}$ ]]; then
  echo "::warning::Sujet ntfy invalide : réactive les notifications immédiates dans l'app."
  exit 0
fi

case "${ENGINE:-}" in claude) name=Claude ;; agy) name=Antigravity ;; codex) name=Codex ;; *) name="" ;; esac
home="${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY"

if [ "${PRET:-}" != oui ] || [ "${JOB_STATUS:-success}" != success ]; then
  title="Échec" click="$home/actions/runs/$GITHUB_RUN_ID" tag=x
elif [ -n "${PR:-}" ]; then
  title="PR prête" click="$home/pull/$PR" tag=white_check_mark
else
  title="Aucun changement" click="$home/issues/$ISSUE" tag=zzz
fi

# Le sujet reste dans le corps : ni dans l'adresse, ni dans les arguments visibles des processus.
topic=$NTFY_TOPIC jq -n --arg title "$title" --arg click "$click" --arg tag "$tag" \
  --arg message "${GITHUB_REPOSITORY#*/} #$ISSUE${name:+ · $name}" \
  '{topic: env.topic, title: $title, message: $message, click: $click, tags: [$tag]}' \
  | curl -fsS --max-time 10 -o /dev/null -H 'Content-Type: application/json' --data-binary @- https://ntfy.sh \
  || echo "::warning::Notification ntfy non envoyée."
