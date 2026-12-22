#!/usr/bin/env bash
# Applique le patch du moteur à l'index d'un dépôt propre, après contrôle. Le patch n'est pas fiable.
# Usage : apply-changes.sh <changements.patch>
# Rien n'est écrit dans le dossier de travail : ni lien symbolique, ni hook, ni script du moteur n'existe sur cette machine.
# Un refus est expliqué dans $ATELIER_TMP/agent-echec.md (repris par le workflow).
set -euo pipefail
export LC_ALL=C

patch=${1:?usage : apply-changes.sh <changements.patch>}
tmp=${ATELIER_TMP:-/tmp}

fail() {
  printf '%s\n' "$1" > "$tmp/agent-echec.md"
  echo "$1" >&2
  exit 1
}

# Un nom choisi par le moteur ne doit pas pouvoir mettre en forme le commentaire qui le cite.
lisible() { printf '%s' "$1" | tr -c 'A-Za-z0-9._/-' '_' | head -c 120; }

# Vrai si la cible d'un lien reste dans le projet. « .. » n'est permis qu'au début : ailleurs, il
# pourrait remonter depuis un autre lien.
lien_interne() {
  local path=$1 rest=$2 depth
  case "$rest" in ''|/*) return 1 ;; esac
  depth=$(printf '%s' "$path" | tr -cd / | wc -c)
  while :; do
    case "$rest" in
      ..|../*) depth=$((depth - 1)); [ "$depth" -ge 0 ] || return 1 ;;
      .|./*) ;;
      *) break ;;
    esac
    case "$rest" in */*) rest=${rest#*/} ;; *) rest="" ;; esac
  done
  case "/$rest/" in */../*) return 1 ;; esac
}

if [ ! -f "$patch" ] || [ -L "$patch" ]; then
  fail "Les changements du moteur sont illisibles : rien n'a été publié. Relance la demande."
fi
[ -s "$patch" ] || exit 0

# Git refuse lui-même les chemins qui sortent du dépôt ou visent .git (variantes macOS et Windows comprises).
git -c core.protectHFS=true -c core.protectNTFS=true apply --cached --whitespace=nowarn "$patch" \
  || fail "Les changements du moteur sont illisibles ou visent un chemin interdit : rien n'a été publié. Relance la demande."

changes=$(mktemp)
trap 'rm -f "$changes"' EXIT
git diff --cached --raw -z --no-abbrev --no-renames HEAD > "$changes"

while IFS= read -r -d '' meta && IFS= read -r -d '' path; do
  read -r _ mode _ sha _ <<<"$meta"
  case "$path" in *[[:cntrl:]]*) fail "Un nom de fichier contient un caractère interdit ($(lisible "$path")) : rien n'a été publié." ;; esac
  case "$path" in
    .github|.github/workflows|.github/workflows/*)
      fail "Le moteur a modifié des fichiers de .github/workflows : GitHub interdit de les publier depuis Actions. Fais cette partie à la main, ou reformule la demande sans toucher aux workflows." ;;
  esac
  case "$mode" in
    160000) fail "Le moteur a ajouté un dépôt Git imbriqué ($(lisible "$path")) : rien n'a été publié." ;;
    120000)
      target=$(git cat-file blob "$sha" | tr -d '\0')
      # Une taille différente trahit un caractère nul ou un saut de ligne final, invisibles ici.
      if [ "$(git cat-file -s "$sha")" -ne "${#target}" ] || ! lien_interne "$path" "$target"; then
        fail "Le moteur a créé un lien symbolique qui sort du projet ($(lisible "$path")) : rien n'a été publié."
      fi ;;
  esac
done < "$changes"
