#!/usr/bin/env bash
# Range les captures sur la branche « atelier-captures » et les annonce sur la demande.
# Usage : publish-captures.sh <dossier> <pr> <issue>
# Variables : GITHUB_REPOSITORY, GITHUB_RUN_ID ; ATELIER_REMOTE (facultatif : adresse du dépôt).
set -euo pipefail

dir=${1:?usage : publish-captures.sh <dossier> <pr> <issue>}
pr=${2:?}
issue=${3:?}
repo=${GITHUB_REPOSITORY:?}
branch=atelier-captures
remote=${ATELIER_REMOTE:-https://github.com/$repo.git}
folder="pr-$pr/${GITHUB_RUN_ID:-0}"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git init -q "$work"
cd "$work"
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git remote add origin "$remote"

# Deux demandes peuvent publier en même temps : on repart alors de la dernière version.
for essai in 1 2 3; do
  if git fetch -q --depth 1 origin "$branch" 2>/dev/null; then
    git checkout -q -B "$branch" FETCH_HEAD
  else
    git checkout -q --orphan "$branch"
  fi
  mkdir -p "$folder"
  # Les noms viennent d'un job qui a lancé le code du projet : seuls les noms simples passent.
  for file in "$dir"/*.jpg; do
    [[ "$(basename "$file")" =~ ^[a-z0-9-]+\.jpg$ ]] && [ ! -L "$file" ] && cp "$file" "$folder/"
  done
  git add -A
  git commit -q -m "captures: PR #$pr"
  git push -q origin "$branch" && break
  [ "$essai" -lt 3 ] || { echo "Impossible de publier les captures." >&2; exit 1; }
done

files=()
images=""
for file in "$folder"/*.jpg; do
  files+=("$file")
  images+="![$(basename "$file" .jpg)](https://github.com/$repo/blob/$branch/$file?raw=true)"$'\n'
done
list=$(printf '%s\n' "${files[@]}" | jq -R . | jq -sc .)

gh issue comment "$issue" --repo "$repo" --body "Captures de la PR #$pr

$images
<!-- atelier-captures {\"pr\":$pr,\"fichiers\":$list} -->"
