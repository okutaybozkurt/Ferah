#!/bin/zsh
# Ferah'ı sahte dosyalarla dolu geçici bir evde açar. Gerçek önbelleklerine dokunmaz.
# Opens Ferah in a temporary home full of fake files. Your real caches are not touched.
set -euo pipefail
cd "${0:A:h}/.."

gecici=$(mktemp -d -t ferah-dene)
trap 'rm -rf "$gecici"' EXIT

# Mesajlar Mac'in diline göre Türkçe ya da İngilizce yazılır.
diller=$(defaults read -g AppleLanguages 2>/dev/null || true)
yaz() { if [[ "$diller" =~ '^[^a-z]*tr' ]]; then echo "$1"; else echo "$2"; fi; }

ev="$gecici/ev"
derived="$ev/Library/Developer/Xcode/DerivedData"

doldur() { mkdir -p "${1:h}"; dd if=/dev/urandom of="$1" bs=1m count="$2" 2>/dev/null; }
doldur "$ev/Library/Caches/pip/http/paket" 300
doldur "$ev/.cache/uv/archive-v0/paket" 150
doldur "$ev/Library/Caches/com.spotify.client/Data/sarki" 80
doldur "$derived/Sayac-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/Build/urun" 200
doldur "$derived/Sayac-aaaaaaaaaaaaaaaaaaaaaaaaaaaa/Logs/Test/rapor" 10
doldur "$derived/Eski-bbbbbbbbbbbbbbbbbbbbbbbbbbbb/Build/urun" 120
plutil -create xml1 "$derived/Eski-bbbbbbbbbbbbbbbbbbbbbbbbbbbb/info.plist"
plutil -insert WorkspacePath -string "$ev/silinmis/Eski.xcodeproj" "$derived/Eski-bbbbbbbbbbbbbbbbbbbbbbbbbbbb/info.plist"

xcodebuild -project Ferah.xcodeproj -scheme Ferah -configuration Debug -derivedDataPath "$gecici/dd" -quiet build
yaz "Deneme sürümü menü çubuğunda açıldı. Bitince Ayarlar'dan çık; sahte dosyalar kendiliğinden silinir." \
  "The test version is open in the menu bar. Quit it from Settings when you are done; the fake files are removed."
FERAH_HOME="$ev" "$gecici/dd/Build/Products/Debug/Ferah.app/Contents/MacOS/Ferah"
