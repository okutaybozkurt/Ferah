#!/bin/zsh
# Ferah'ı kaynaktan derler, bu Mac'e özel imzalar ve Uygulamalar klasörüne kurar. sudo istemez.
# Builds Ferah from source, signs it for this Mac and installs it in Applications. Never asks for sudo.
set -euo pipefail
cd "${0:A:h}/.."

# Asıl denetim install.sh'de; bu yalnızca boşuna derlememek için.
if pgrep -xq Ferah; then
  echo "Ferah şu an açık. ⌘Q ile kapat, sonra yeniden dene. / Ferah is open. Quit it with ⌘Q, then try again." >&2
  exit 1
fi

gecici=$(mktemp -d -t ferah-derle)
trap 'rm -rf "$gecici"' EXIT
trap 'exit 130' INT TERM HUP

echo "Derleniyor… / Building…"
if ! xcodebuild -project Ferah.xcodeproj -scheme Ferah -configuration Release \
  -derivedDataPath "$gecici/dd" build > "$gecici/kayit.txt" 2>&1; then
  grep -E "error:" "$gecici/kayit.txt" >&2 || tail -20 "$gecici/kayit.txt" >&2
  exit 1
fi
uygulama="$gecici/dd/Build/Products/Release/Ferah.app"

# Geliştirici sertifikası varsa onunla imzalanır: macOS verdiğin izinleri güncellemelerden sonra da hatırlar.
kimlik=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --options runtime --timestamp=none --sign "${kimlik:--}" "$uygulama"
codesign --verify --strict "$uygulama"
scripts/install.sh "$uygulama"
