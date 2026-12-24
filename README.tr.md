<img src="docs/icon.png" width="96" alt="Ferah uygulama simgesi">

# Ferah

[English](README.md) · **Türkçe**

Mac'indeki yedi geliştirici önbelleğini temizler. Başka hiçbir şeye dokunmaz.

![Ferah'ın panosu: solda halka olarak disk, sağda önbellek listesi](docs/tr/list.png)

**[▶ Tanıtımı izle](https://okutaybozkurt.github.io/Ferah/tr/)** (23 saniye, sesli)

## Kurulum

macOS 26 ve Xcode 26 gerekir.

```bash
git clone https://github.com/okutaybozkurt/Ferah.git
cd Ferah
./scripts/kur.sh
```

Önce denemek istersen `./scripts/dene.sh` çalıştır. Ferah'ı sahte dosyalarla açar, seninkilere dokunmaz.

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
- **Sen karar verirsin.** Hiçbir şey önceden seçili gelmez, kendiliğinden silinmez.
- **Önce söyler.** Ne silinir, ne kalır, ne geri gelmez, görürsün.
- **Sonucu ölçer.** Tahmin değil, önceki ve sonraki boş alanı gösterir.
- **Gizlidir.** İnternete bağlanmaz, parola istemez.

| Onay | Sonuç | Menü çubuğu |
| :---: | :---: | :---: |
| ![Onay ekranı](docs/tr/confirm.png) | ![Sonuç ekranı](docs/tr/result.png) | ![Menü çubuğu paneli](docs/tr/menu-bar.png) |

## Bilmen gerekenler

- Silme kalıcıdır. Dosyalar Çöp Sepeti'ne gitmez.
- Araçların önbellek klasörlerinin içindeki kendi dosyaların ve değişikliklerin de birlikte silinir.
- Ferah yeni bir uygulama. Silme kodunu başka bir firmanın yapay zekâ modeli beş kez inceledi, hiçbirinde onay vermedi. Haklı bulguları düzeltildi ya da yazıldı, son düzeltmeler ise incelenmedi. [Silme nasıl çalışır, sınırları neler](docs/tr/safety.md)

[Katkı (İngilizce)](CONTRIBUTING.md) · [Sorun bildir](https://github.com/okutaybozkurt/Ferah/issues) · [MIT lisansı](LICENSE)
