#!/bin/zsh
# Installs or updates Ferah in Applications. Never asks for sudo.
#   curl -fsSL https://raw.githubusercontent.com/okutaybozkurt/Ferah/main/scripts/install.sh | zsh
# Ferah'ı indirip Uygulamalar klasörüne kurar. Yol verilirse indirmez, o uygulamayı kurar (kur.sh böyle kullanır).
set -euo pipefail

# Süslü ayraç: betik yarım inerse hiçbir satırı çalışmaz.
{
depo="https://github.com/okutaybozkurt/Ferah"
hedef="/Applications/Ferah.app"
imza='identifier "yerel.ferah" and anchor apple generic and certificate leaf[subject.OU] = "759DZXL6FW"'
gecici=$(mktemp -d -t ferah-kur)
eski="$gecici/eski.app"
kopyalaniyor=0

# Mesajlar Mac'in diline göre Türkçe ya da İngilizce yazılır.
diller=$(defaults read -g AppleLanguages 2>/dev/null || true)
yaz() { if [[ "$diller" =~ '^[^a-z]*tr' ]]; then echo "$1"; else echo "$2"; fi; }
vazgec() { yaz "$1" "$2" >&2; exit 1; }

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

# Hem başta hem değiştirmeden hemen önce sorulur: indirme sürerken Ferah açılmış olabilir.
denetle() {
  local durum=0
  pgrep -xq Ferah || durum=$?
  (( durum != 0 )) || vazgec "Ferah şu an açık. ⌘Q ile kapat, sonra yeniden dene." "Ferah is open. Quit it with ⌘Q, then try again."
  (( durum == 1 )) || vazgec "Ferah'ın açık olup olmadığı anlaşılamadı, hiçbir şey değiştirilmedi." "Couldn't tell whether Ferah is open. Nothing was changed."
  if [[ -L "$hedef" ]] || { [[ -e "$hedef" ]] && [[ "$(kimligi "$hedef")" != "yerel.ferah" ]]; }; then
    vazgec "$hedef başka bir uygulamaya ait, üzerine yazılmadı." "$hedef belongs to another app, so it was not replaced."
  fi
}
denetle

uygulama="${1:-}"
if [[ -z "$uygulama" ]]; then
  surum=$(sw_vers -productVersion)
  (( ${surum%%.*} >= 26 )) || vazgec "Ferah için macOS 26 gerekiyor, bu Mac'te $surum var." "Ferah needs macOS 26. This Mac has $surum."
  yaz "İndiriliyor…" "Downloading…"
  curl -fsSL --retry 2 -o "$gecici/Ferah.zip" "$depo/releases/latest/download/Ferah.zip" \
    || vazgec "İndirilemedi, hiçbir şey değiştirilmedi." "The download failed. Nothing was changed."
  ditto -xk "$gecici/Ferah.zip" "$gecici/yeni"
  uygulama="$gecici/yeni/Ferah.app"
  # İnen dosya gerçekten Ferah'ın geliştiricisinden mi ve yolda değişmiş mi?
  codesign --verify --strict -R="$imza" "$uygulama" 2>/dev/null \
    || vazgec "İnen uygulamanın imzası doğrulanamadı, kurulmadı." "The downloaded app's signature could not be verified, so it was not installed."
fi

denetle
# Eski sürüm silinmez, kenara alınır.
if [[ -e "$hedef" ]]; then
  mv "$hedef" "$eski"
  [[ "$(kimligi "$eski")" == "yerel.ferah" ]] \
    || vazgec "$hedef kurulum sırasında değişti, dokunulmadı." "$hedef changed during installation, so it was left alone."
fi
kopyalaniyor=1
ditto "$uygulama" "$hedef"
codesign --verify --strict "$hedef"
kopyalaniyor=0
rm -rf "$eski"
yaz "Kuruldu: $hedef" "Installed: $hedef"
exit
}
