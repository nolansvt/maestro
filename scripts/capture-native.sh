#!/usr/bin/env bash
# Compile une app Xcode (iOS ou macOS), la lance et la photographie. Runner macOS uniquement.
# Usage : capture-native.sh <dossier de sortie>  — à lancer depuis la racine du projet.
set -euo pipefail

out=${1:?usage : capture-native.sh <dossier de sortie>}
mkdir -p "$out"
out=$(cd "$out" && pwd)
derived=$(mktemp -d)
attente=10

project() { find . -maxdepth 3 -name "$1" -not -path '*/.*' -not -path '*.xcodeproj/*' | sort | head -1; }

container=$(project '*.xcworkspace')
[ -n "$container" ] || container=$(project '*.xcodeproj')
if [ -z "$container" ]; then
  spec=$(project 'project.yml')
  [ -n "$spec" ] || { echo "Aucun projet Xcode trouvé." >&2; exit 1; }
  brew install -q xcodegen
  xcodegen generate -q --spec "$spec"
  container=$(project '*.xcodeproj')
fi
case "$container" in
  *.xcworkspace) target=(-workspace "$container") ;;
  *) target=(-project "$container") ;;
esac

scheme=$(xcodebuild "${target[@]}" -list -json 2>/dev/null \
  | jq -r '[(.project // .workspace).schemes[] | select(test("test|widget|extension"; "i") | not)][0] // empty')
[ -n "$scheme" ] || { echo "Aucun schéma partagé dans $container." >&2; exit 1; }
platforms=$(xcodebuild "${target[@]}" -scheme "$scheme" -showBuildSettings 2>/dev/null | awk -F' = ' '/ SUPPORTED_PLATFORMS/ {print $2; exit}')

build() { xcodebuild "${target[@]}" -scheme "$scheme" -configuration Debug -derivedDataPath "$derived" -quiet "$@" build; }
app() { find "$derived/Build/Products" -maxdepth 2 -name '*.app' | head -1; }

if [[ "$platforms" == *iphonesimulator* ]]; then
  device=$(xcrun simctl list devices available -j | jq -r '[.devices[][] | select(.name | startswith("iPhone"))][-1].udid')
  build -destination "id=$device" CODE_SIGNING_ALLOWED=NO
  bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$(app)/Info.plist")
  xcrun simctl boot "$device" || true
  xcrun simctl bootstatus "$device" >/dev/null
  xcrun simctl install "$device" "$(app)"
  xcrun simctl launch "$device" "$bundle"
  sleep "$attente"
  xcrun simctl io "$device" screenshot --type=jpeg "$out/iphone.jpg"
else
  build -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM=
  open "$(app)"
  sleep "$attente"
  screencapture -x -t jpg "$out/mac.jpg"
fi
