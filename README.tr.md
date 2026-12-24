<img src="docs/icon.png" width="112" alt="Ferah uygulama simgesi">

# Ferah

[English](README.md) · **Türkçe**

Yedi geliştirici önbelleğini temizleyip Mac'inde yer açan, başka hiçbir şeye dokunmayan küçük bir uygulama. Silmeden önce her birinin ne olduğunu açıklar. Önbelleği kullanan araç açıkken silmeyi reddeder.

<p align="center">
  <a href="docs/tr/launch.mp4?raw=true">
    <picture>
      <source media="(prefers-reduced-motion: reduce)" srcset="docs/tr/launch-poster.png">
      <img src="docs/tr/launch.webp" width="100%" alt="Tanıtım videosu: önbellekler bir halkada birikir, halka Ferah simgesine dönüşür, ardından uygulama diskin neyle dolduğunu gösterir, seçtirir, ne silinip ne kalacağını açıklar ve kazanılan yeri gösterir">
    </picture>
  </a>
  <br><sub>Uygulamanın kendisi, uydurma verilerle. 1080p halini indirmek için tıkla (23 saniye, sessiz).</sub>
</p>

![Ferah'ın panosu: solda temizlenebilir alana yakınlaşmış halka, sağda önbellek listesi](docs/tr/list.png)

- **Pano:** Uygulamayı açınca gelen pencere. Soldaki halka diskin tamamıdır ve sen seçtikçe ne kadar yer açılacağını gösterir. Halkanın bir bölümüne ya da altındaki satıra basınca o bölüm büyür ve içindekiler görünür. Oradan bir önbelleğe basınca sağdaki liste ona kayar.
- **Menü çubuğu:** Aynı halkanın küçüğü ve boş alan. İstemezsen Ayarlar'dan kapat, Ferah'a Dock'tan ulaşırsın.
- **Dil:** Arayüz Türkçe ve İngilizce. Mac'inin diline uyar.

Pencereyi kapatınca Ferah arka planda çalışmayı sürdürür ve yer azalınca haber verir. Tamamen kapatmak için `⌘Q`.

## Neden bir temizleyici daha?

Bundan çok daha fazlasını yapan iyi temizleyiciler var. Uygulama kaldırma, kopya dosya bulma veya onlarca önbellek türü istiyorsan [Mole](https://github.com/tw93/Mole), [ClearDisk](https://github.com/bysiber/cleardisk), [PureMac](https://github.com/momenbasel/PureMac) veya [Fresher](https://github.com/AlexSergey/fresher) sana daha uygun.

Ferah ters yönde gidiyor: tek ve dar bir iş yapıyor, emeği yanlış şeyi silmemeye harcıyor. Kuralları, temizleyicilerde sık bildirilen sorunlara karşılık geliyor: aracı çalışırken silinen önbellek, silinenle uyuşmayan önizleme, önbellek sanılan uygulama verisi ve bir türlü görünmeyen "açılan" yer.

- **Kapalı liste.** Yedi konum tek bir kaynak dosyada yazılıdır. Hiçbir ayar, dosya veya indirme yenisini ekleyemez. Simülatörler, Docker ve Android emülatörü gerçek veri tutabildiği için yalnızca boyutları görünür, silme düğmeleri yoktur.
- **Uyarmaz, reddeder.** Xcode, npm, Gradle ya da başka bir program önbelleği kullanıyorsa o önbellek silinemez. Ferah hem çalışan araçlara hem açık dosyalara bakar, silmeden hemen önce yeniden denetler ve silerken saniyede dört kez denetlemeyi sürdürür. Öğrenemezse silmez.
- **Yalnızca onayladığın.** Onay ekranı her şeyi yeniden ölçer. Bu ölçümden sonra eklenen, değişen veya içeri taşınan her şey, önbelleğin içinde olsa bile kalır.
- **Onaydan önce üç yanıt.** Ne silinir, ne kalır, sonra ne olur. Geri gelmeyecek bir şey varsa açıkça yazar.
- **Gerçek sonuç.** Temizlikten sonra, önce ve sonra ölçülen boş alanı görürsün (`df` ile aynı sayı). Alan artmadıysa Ferah bunu söyler.
- **Okunamayan sıfır değildir.** Ferah'ın okuyamadığı klasörde "0 GB" değil "Erişim yok" yazar.
- **Sessiz.** Ağ kodu, izleme, yönetici parolası ve üçüncü taraf paket yoktur. Hiçbir şey önceden seçili gelmez, hiçbir şey kendiliğinden silinmez.

| Onaydan önce | Sonuç | Menü çubuğu |
| :---: | :---: | :---: |
| ![Ne silinir, ne kalır, sonra ne olur yazan onay ekranı](docs/tr/confirm.png) | ![Önce ve sonra ölçülen boş alanı gösteren sonuç ekranı](docs/tr/result.png) | ![Aynı liste menü çubuğu panelinde, koyu görünümde](docs/tr/menu-bar.png) |

## Neyi temizler

| Önbellek | Yol |
|---|---|
| Xcode derlemeleri (proje proje) | `~/Library/Developer/Xcode/DerivedData` |
| iPhone destek dosyaları (sürüm sürüm) | `~/Library/Developer/Xcode/iOS DeviceSupport` |
| Spotify | `~/Library/Caches/com.spotify.client` |
| npm | `~/.npm/_cacache` |
| Gradle | `~/.gradle/caches` |
| pip | `~/Library/Caches/pip` |
| uv | `~/.cache/uv` |

Xcode için her projeyi en son ne zaman kullandığını da gösterir, projesi artık olmayan derlemeleri işaretler.

Ferah, boş alan azaldığında ve temizlenecek yeterince şey olduğunda haber verebilir. Varsayılan: 50 GB'tan az boş yer ve en az 5 GB temizlenebilir önbellek, en çok haftada bir.

## Silme nasıl korunuyor

**Silme kalıcıdır.** Dosyalar Çöp Sepeti'ne gitmez, çünkü Çöp Sepeti yer açmaz. Aşağıdaki liste bu yüzden var.

1. Silme kodu yol metni kabul etmez. Yalnızca [`Catalog.swift`](FerahCore/Sources/FerahCore/Catalog.swift) içindeki sabit listeden üretilen bir hedef kabul eder.
2. Silmeden hemen önce klasör, hiçbir parçasında sembolik bağlantı izlenmeden açılır ve gerçek yeri listeyle yeniden karşılaştırılır. Silinirken taşınırsa durulur.
3. İçerideki bağlantıların kendisi silinir, gösterdikleri yere dokunulmaz. Başka diske geçilmez.
4. Yalnızca aracın kendi açtıkları silinebilir, bunlar adından tanınır. Oraya senin koyduğun bir klasörün yalnızca adı görünür, ona dokunulmaz. Tek istisna Spotify, aşağıdaki sınırlara bak.
5. Onaylamak için düğmeyi basılı tutman gerekir, tek tıklama yetmez.
6. Geliştirme sürümü, sistemin geçici klasörü dışında silmeyi reddeder.

### Bilinen sınırlar

- Silme başladıktan sonra açtığın bir araç yaklaşık çeyrek saniyede fark edilir. O ana kadar yalnızca onayladığın önbellek dosyaları silinir.
- pip, uv, npm ve Gradle önbelleklerinde yalnızca bu araçların kendi açtıkları silinir. Oraya senin koyduğun başka bir şeyin yalnızca adı görünür ve yerinde kalır. Araçların açtığı klasörlerin içindeki her şey ise gider, kendi dosyaların ve elle yaptığın değişiklikler de. Aynısı Xcode'un derleme klasörlerinin içi ve Spotify önbelleğinin tamamı için de geçerli.
- Finder'ın önbellek içine yazdığı `.DS_Store` görünüm dosyaları, sen onayladıktan sonra yazılmış olsa da silinir.
- macOS, başka bir kullanıcının açtığı programın (sistem hizmetleri veya `sudo` ile başlatılanlar) hangi dosyaları kullandığını söylemez. Ferah bildiği araçları programından tanır, ama tanımadığı birinin önbelleği kullandığını göremez.
- uv'yi `UV_LINK_MODE=symlink` ile kullanıyorsan sanal ortamların önbelleği gösterir, temizlikten sonra yeniden kurman gerekir. uv varsayılan olarak böyle çalışmaz.
- macOS bir klasörün yerini denetlemeyi ve içinden silmeyi tek adımda yapamaz, arada mikrosaniyelik bir boşluk kalır. Senin hesabında çalışan kötü niyetli bir program bu boşluğu veya testlerin geçici klasörünü zorlayabilir, ama öyle bir program dosyalarını Ferah olmadan da silebilir. Ferah kazalara karşı korur, virüse karşı değil.
- Ferah yeni bir uygulama. Silme kodunu geliştirme sırasında başka bir firmanın yapay zekâ modeli beş kez inceledi ve hiçbirinde onay vermedi. Haklı bulguları düzeltildi ya da yukarıda yazıyor, son düzeltmeler ise yeniden incelenmedi. Silme kodu kısa ve tek dosyada: [`SafeDeleter.swift`](FerahCore/Sources/FerahCore/SafeDeleter.swift). Lütfen oku.

## Kurulum

macOS 26 ve Xcode 26 gerekir.

```bash
git clone https://github.com/okutaybozkurt/Ferah.git
cd Ferah
./scripts/kur.sh
```

Betik uygulamayı derler, bu Mac için imzalar ve `/Applications/Ferah.app` olarak kurar. Parola istemez. Güncellemek için Ferah'tan çık, `git pull` yap ve betiği yeniden çalıştır.

- **Dock'ta tutmak:** Ferah açıkken Dock simgesine sağ tıkla, Seçenekler > Dock'ta Tut.
- **Mac açılınca başlatmak:** Ayarlar'dan aç. Başlangıçta kapalıdır.
- **Kaldırmak:** "Mac açılınca başlat"ı kapat, uygulamadan çık, `Ferah.app`'i Çöp Sepeti'ne at.

### Risksiz denemek

```bash
./scripts/dene.sh
```

Ferah'ı sahte dosyalarla dolu geçici bir klasörde açar. Seçmeyi, onaylamayı ve silmeyi gerçek önbelleklerine dokunmadan deneyebilirsin.

## Sayılar ne anlama geliyor

- 1 GB = 1024³ bayt. Sayılar `du -sh` ve `df -h` ile aynıdır. Finder 1000'lik hesap kullandığı için aynı klasörü yaklaşık yüzde 7 büyük gösterir.
- "Son kullanım" Xcode'un kendi kaydıdır. Diğer araçlar kullanım tarihi tutmaz, onlarda "Son değişiklik" yazar: en yeni dosyanın tarihi.
- O sırada başka bir uygulama yer kullanırsa ya da Time Machine yedeği alanı tutuyorsa açılan yer, silinen boyuttan küçük çıkabilir.

## Geliştirme

```bash
swift test --package-path FerahCore
```

Testler, sistemin geçici klasöründeki sahte bir evde çalışır.

```
FerahCore/   Arayüz dışındaki her şey ve testleri
App/         Pano, menü çubuğu, ekranlar, bildirimler
scripts/     kur.sh (kurulum), dene.sh (sahte dosyalarla deneme), metinler.sh (çevirileri eşitler), ikon.swift (simgeyi çizer)
```

### Yeni önbellek eklemek

1. `Catalog.swift` içinde `CacheKind`'a bir `case` ekle ve derleyicinin istediği tanımı doldur: yol, ne silinir, ne kalır, sonra ne olur ve hangi araçlar kapalı olmalı.
2. Araç tanınmıyorsa `ProcessInspector.swift` içindeki `ToolMatcher`'a ekle.
3. Yolu `catalogIsExactlyTheAgreedList` testine yaz. Bu test, listenin yanlışlıkla büyümesini önler.

Yalnızca içeriği yeniden indirilebilen veya yeniden üretilebilen klasörleri ekle.

### Çeviriler

Koddaki metinler İngilizce, çevirileri `App/Localizable.xcstrings` içinde. Yeni dil eklemek için bu dosyayı Xcode'da açıp +'ya bas. Metin değiştirdikten sonra `./scripts/metinler.sh` çalıştır ve eksikleri doldur; Türkçesi eksik metin varken testler geçmez.

Ferah silmemesi gereken bir şeyi silerse ya da silmeyi önerirse lütfen [bildir](https://github.com/okutaybozkurt/Ferah/issues). Burada en önemli hata türü budur.

## Lisans

[MIT](LICENSE)
