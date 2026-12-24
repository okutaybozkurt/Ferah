[English](../safety.md)

# Ferah dosyalarını nasıl koruyor

**Silme kalıcıdır.** Dosyalar Çöp Sepeti'ne gitmez, çünkü Çöp Sepeti yer açmaz. Aşağıdaki liste bu yüzden var.

1. Silme kodu yol metni kabul etmez. Yalnızca [`Catalog.swift`](../../FerahCore/Sources/FerahCore/Catalog.swift) içindeki sabit listeden üretilen bir hedef kabul eder.
2. Silmeden hemen önce klasör, hiçbir parçasında sembolik bağlantı izlenmeden açılır ve gerçek yeri listeyle yeniden karşılaştırılır. Silinirken taşınırsa durulur.
3. İçerideki bağlantıların kendisi silinir, gösterdikleri yere dokunulmaz. Başka diske geçilmez.
4. Yalnızca aracın kendi açtıkları silinebilir, bunlar adından tanınır. Oraya senin koyduğun bir klasörün yalnızca adı görünür, ona dokunulmaz. Tek istisna Spotify, aşağıdaki sınırlara bak.
5. Onaylamak için düğmeyi basılı tutman gerekir, tek tıklama yetmez.
6. Geliştirme sürümü, sistemin geçici klasörü dışında silmeyi reddeder.

## Bilinen sınırlar

- Silme başladıktan sonra açtığın bir araç yaklaşık çeyrek saniyede fark edilir. O ana kadar yalnızca onayladığın önbellek dosyaları silinir.
- pip, uv, npm ve Gradle önbelleklerinde yalnızca bu araçların kendi açtıkları silinir. Oraya senin koyduğun başka bir şeyin yalnızca adı görünür ve yerinde kalır. Araçların açtığı klasörlerin içindeki her şey ise gider, kendi dosyaların ve elle yaptığın değişiklikler de. Aynısı Xcode'un derleme klasörlerinin içi ve Spotify önbelleğinin tamamı için de geçerli.
- Finder'ın önbellek içine yazdığı `.DS_Store` görünüm dosyaları, sen onayladıktan sonra yazılmış olsa da silinir.
- macOS, başka bir kullanıcının açtığı programın (sistem hizmetleri veya `sudo` ile başlatılanlar) hangi dosyaları kullandığını söylemez. Ferah bildiği araçları programından tanır, ama tanımadığı birinin önbelleği kullandığını göremez.
- uv'yi `UV_LINK_MODE=symlink` ile kullanıyorsan sanal ortamların önbelleği gösterir, temizlikten sonra yeniden kurman gerekir. uv varsayılan olarak böyle çalışmaz.
- macOS bir klasörün yerini denetlemeyi ve içinden silmeyi tek adımda yapamaz, arada mikrosaniyelik bir boşluk kalır. Senin hesabında çalışan kötü niyetli bir program bu boşluğu veya testlerin geçici klasörünü zorlayabilir, ama öyle bir program dosyalarını Ferah olmadan da silebilir. Ferah kazalara karşı korur, virüse karşı değil.
- Ferah yeni bir uygulama. Silme kodunu geliştirme sırasında başka bir firmanın yapay zekâ modeli beş kez inceledi ve hiçbirinde onay vermedi. Haklı bulguları düzeltildi ya da yukarıda yazıyor, son düzeltmeler ise yeniden incelenmedi. Silme kodu kısa ve tek dosyada: [`SafeDeleter.swift`](../../FerahCore/Sources/FerahCore/SafeDeleter.swift). Lütfen oku.

## Sayılar ne anlama geliyor

- 1 GB = 1024³ bayt. Sayılar `du -sh` ve `df -h` ile aynıdır. Finder 1000'lik hesap kullandığı için aynı klasörü yaklaşık yüzde 7 büyük gösterir.
- "Son kullanım" Xcode'un kendi kaydıdır. Diğer araçlar kullanım tarihi tutmaz, onlarda "Son değişiklik" yazar: en yeni dosyanın tarihi.
- O sırada başka bir uygulama yer kullanırsa ya da Time Machine yedeği alanı tutuyorsa açılan yer, silinen boyuttan küçük çıkabilir.
