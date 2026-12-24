<img src="docs/icon.png" width="96" alt="Ferah uygulama simgesi">

# Ferah

[English](README.md) · **Türkçe**

Mac'indeki yedi geliştirici önbelleğini temizler. Başka hiçbir şeye dokunmaz.

![Ferah'ın panosu: solda halka olarak disk, sağda önbellek listesi](docs/tr/list.png)

**[▶ Tanıtımı izle](https://okutaybozkurt.github.io/Ferah/tr/)** (23 saniye, sesli)

## Kurulum

**İndir:** [Ferah.dmg](https://github.com/okutaybozkurt/Ferah/releases/latest/download/Ferah.dmg) dosyasını aç, Ferah'ı Uygulamalar'a sürükle.

**Terminal:** Ferah'ı kurar ya da günceller.

```bash
curl -fsSL https://raw.githubusercontent.com/okutaybozkurt/Ferah/main/scripts/install.sh | zsh
```

macOS 26 gerekir. Uygulama imzalı ve Apple'ın zararlı yazılım taramasından geçti (notarization).

[Kendin derleyebilir ya da sahte dosyalarla deneyebilirsin](CONTRIBUTING.md) (İngilizce).

## Neyi temizler

| Önbellek | Yol |
|---|---|
| Xcode derlemeleri | `~/Library/Developer/Xcode/DerivedData` |
| iPhone destek dosyaları | `~/Library/Developer/Xcode/iOS DeviceSupport` |
| Spotify | `~/Library/Caches/com.spotify.client` |
| npm | `~/.npm/_cacache` |
| Gradle | `~/.gradle/caches` |
| pip | `~/Library/Caches/pip` |
| uv | `~/.cache/uv` |

## Neden Ferah

- **Liste kapalı.** Hiçbir ayar veya indirme yeni bir yer ekleyemez.
- **Araçlarını bekler.** npm, Gradle veya Xcode önbelleğini kullanırken o önbellek silinemez.
- **Sayıyı şişirmez.** Artık ihtiyacın olmayanı gösterir, hangi yerin yeniden dolacağını da söyler.
- **Önce söyler.** Her projede ne silinir, ne kalır, ne geri gelmez, görürsün.
- **Sen karar verirsin.** Hiçbir şey önceden seçili gelmez, kendiliğinden silinmez.
- **Sonucu ölçer.** Tahmin değil, önceki ve sonraki boş alanı gösterir.
- **Gizlidir.** İnternete bağlanmaz, parola istemez.

| Onay | Sonuç | Menü çubuğu |
| :---: | :---: | :---: |
| ![Onay ekranı](docs/tr/confirm.png) | ![Sonuç ekranı](docs/tr/result.png) | ![Menü çubuğu paneli](docs/tr/menu-bar.png) |

## Bilmen gerekenler

- Silme kalıcıdır. Dosyalar Çöp Sepeti'ne gitmez.
- Araçların önbellek klasörlerinin içindeki kendi dosyaların ve değişikliklerin de birlikte silinir.
- Ferah yeni bir uygulama. Silme kodunu başka bir firmanın yapay zekâ modeli dokuz kez inceledi, hiçbirinde onay vermedi. Son incelemede onaysız veri kaybı değil, yalnızca ekranda yanlış bilgi buldu. Haklı bulguları düzeltildi ya da yazıldı, son düzeltmeler ise incelenmedi. [Silme nasıl çalışır, sınırları neler](docs/tr/safety.md)

[Katkı (İngilizce)](CONTRIBUTING.md) · [Sorun bildir](https://github.com/okutaybozkurt/Ferah/issues) · [MIT lisansı](LICENSE)
