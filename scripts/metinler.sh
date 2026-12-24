#!/bin/zsh
# Arayüz metinlerini koddan toplayıp App/Localizable.xcstrings ile eşitler: yeni metni ekler, kullanılmayanı işaretler.
# Collects interface text from the code and syncs it into the string catalog.
set -euo pipefail
cd "${0:A:h}/.."

gecici=$(mktemp -d -t ferah-metin)
trap 'rm -rf "$gecici"' EXIT
xcodebuild -project Ferah.xcodeproj -scheme Ferah -configuration Release -derivedDataPath "$gecici" -quiet \
  build CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES SWIFT_EMIT_LOC_STRINGS=YES
secenekler=()
for dosya in "$gecici"/**/*.stringsdata(N); do secenekler+=(--stringsdata "$dosya"); done
(( ${#secenekler} )) || { echo "Metinler toplanamadı. / No strings were collected." >&2; exit 1; }
xcrun xcstringstool sync App/Localizable.xcstrings "${secenekler[@]}"
