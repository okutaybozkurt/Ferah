#!/bin/zsh
# Ferah'ı derler, bu Mac'e özel imzalar ve Uygulamalar klasörüne kurar. sudo istemez.
# Builds Ferah, signs it for this Mac and installs it in Applications. Never asks for sudo.
set -euo pipefail
cd "${0:A:h}/.."

hedef="/Applications/Ferah.app"
gecici=$(mktemp -d -t ferah-kur)
eski="$gecici/eski.app"
kopyalaniyor=0

# Mesajlar Mac'in diline göre Türkçe ya da İngilizce yazılır.
diller=$(defaults read -g AppleLanguages 2>/dev/null || true)
yaz() { if [[ "$diller" =~ '^[^a-z]*tr' ]]; then echo "$1"; else echo "$2"; fi; }

# Kurulum nerede kesilirse kesilsin önceki sürüm geri konur; konamazsa silinmez, yeri söylenir.
bitir() {
  (( kopyalaniyor )) && rm -rf "$hedef"   # yalnızca kendi yarım kopyamız
  if [[ -e "$eski" ]]; then
    if [[ -e "$hedef" ]] || ! mv "$eski" "$hedef"; then
      yaz "Önceki sürüm geri konamadı, burada duruyor: $eski" "Couldn't put the previous version back. It is here: $eski" >&2
      return
    fi
    yaz "Uygulamalar klasörü eski haline getirildi." "The Applications folder is back to how it was." >&2
  fi
  rm -rf "$gecici"
}
trap bitir EXIT
trap 'exit 130' INT TERM HUP

kimligi() { defaults read "$1/Contents/Info" CFBundleIdentifier 2>/dev/null || true; }

# Hem başta hem değiştirmeden hemen önce sorulur: derleme sürerken Ferah açılmış olabilir.
denetle() {
  local durum=0
  pgrep -xq Ferah || durum=$?
  if (( durum == 0 )); then
    yaz "Ferah şu an açık. ⌘Q ile kapat, sonra yeniden dene." "Ferah is open. Quit it with ⌘Q, then try again." >&2
    exit 1
  elif (( durum != 1 )); then
    yaz "Ferah'ın açık olup olmadığı anlaşılamadı, hiçbir şey değiştirilmedi." \
      "Couldn't tell whether Ferah is open. Nothing was changed." >&2
    exit 1
  fi
  if [[ -L "$hedef" ]] || { [[ -e "$hedef" ]] && [[ "$(kimligi "$hedef")" != "yerel.ferah" ]]; }; then
    yaz "$hedef başka bir uygulamaya ait, üzerine yazılmadı." "$hedef belongs to another app, so it was not replaced." >&2
    exit 1
  fi
}
denetle

yaz "Derleniyor…" "Building…"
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

denetle
# Eski sürüm silinmez, kenara alınır.
if [[ -e "$hedef" ]]; then
  mv "$hedef" "$eski"
  if [[ "$(kimligi "$eski")" != "yerel.ferah" ]]; then
    yaz "$hedef kurulum sırasında değişti, dokunulmadı." "$hedef changed during installation, so it was left alone." >&2
    exit 1
  fi
fi
kopyalaniyor=1
ditto "$uygulama" "$hedef"
codesign --verify --strict "$hedef"
kopyalaniyor=0
rm -rf "$eski"
yaz "Kuruldu: $hedef" "Installed: $hedef"
