#!/bin/zsh
# Yayın paketlerini hazırlar: dist/Ferah.zip ve dist/Ferah.dmg. Yalnızca geliştiricinin sertifikasıyla çalışır.
# Builds the release packages. Needs the maintainer's Developer ID certificate.
#
# NOTARY verilirse Apple onayı da alınır:  NOTARY=ferah scripts/paketle.sh
# Bir kez kurulur:  xcrun notarytool store-credentials ferah --team-id 759DZXL6FW
set -euo pipefail
cd "${0:A:h}/.."

gecici=$(mktemp -d -t ferah-paket)
trap 'rm -rf "$gecici"' EXIT
trap 'exit 130' INT TERM HUP

xcodebuild -project Ferah.xcodeproj -scheme Ferah -configuration Release -derivedDataPath "$gecici/dd" -quiet \
  build ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO
mkdir "$gecici/icerik"
uygulama="$gecici/icerik/Ferah.app"
ditto "$gecici/dd/Build/Products/Release/Ferah.app" "$uygulama"
kimlik=$(security find-identity -v -p codesigning | awk '/Developer ID Application.*759DZXL6FW/ {print $2; exit}')
[[ -n "$kimlik" ]] || { echo "Developer ID sertifikası bulunamadı. / Developer ID certificate not found." >&2; exit 1; }
# Hata ayıklama kayıtları geliştiricinin klasör yolunu taşır; pakete girmesin.
# Debug records carry the maintainer's folder paths; keep them out of the package.
strip -S "$uygulama/Contents/MacOS/Ferah"
if grep -rqaF -e "$HOME" -e "$PWD" -e "$USER" "$uygulama"; then
  echo "Pakette kişisel klasör yolu var, durdum. / The package contains a personal path, stopped." >&2; exit 1
fi
codesign --force --options runtime --timestamp --sign "$kimlik" "$uygulama"
codesign --verify --strict "$uygulama"

onayla() { xcrun notarytool submit "$1" --keychain-profile "$NOTARY" --wait; }
mkdir -p dist
if [[ -n "${NOTARY:-}" ]]; then
  ditto -ck --keepParent "$uygulama" "$gecici/onay.zip"
  onayla "$gecici/onay.zip"
  xcrun stapler staple "$uygulama"
fi
ditto -ck --keepParent "$uygulama" dist/Ferah.zip
ln -s /Applications "$gecici/icerik/Applications"
hdiutil create -volname Ferah -srcfolder "$gecici/icerik" -ov -format UDZO -quiet dist/Ferah.dmg
codesign --force --timestamp --sign "$kimlik" dist/Ferah.dmg
if [[ -n "${NOTARY:-}" ]]; then
  onayla dist/Ferah.dmg
  xcrun stapler staple dist/Ferah.dmg
fi
ls -lh dist
