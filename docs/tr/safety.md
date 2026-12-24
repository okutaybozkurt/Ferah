[English](../safety.md)

# Ferah dosyalarını nasıl koruyor

**Silme kalıcıdır.** Dosyalar Çöp Sepeti'ne gitmez, çünkü Çöp Sepeti yer açmaz. Aşağıdaki liste bu yüzden var.

1. Silme kodu yol metni kabul etmez. Yalnızca [`Catalog.swift`](../../FerahCore/Sources/FerahCore/Catalog.swift) içindeki sabit listeden üretilen bir hedef kabul eder.
2. Silmeden hemen önce klasör, hiçbir parçasında sembolik bağlantı izlenmeden açılır ve gerçek yeri listeyle yeniden karşılaştırılır. Silinirken taşınırsa durulur.
3. İçerideki bağlantıların kendisi silinir, gösterdikleri yere dokunulmaz. Başka diske geçilmez.
4. Yalnızca aracın kendi açtıkları silinebilir. Bunlar adından ve dosya mı klasör mü olduğundan tanınır. Geri kalanın yalnızca adı görünür, ona dokunulmaz. Tek istisna Spotify, aşağıdaki sınırlara bak.
5. Yalnızca onayladığın şey silinir. Onay ekranı seçtiklerini ölçerken Ferah her dosyayı kaydeder. Boyutlar ekrana geldikten sonra eklenen veya değişen dosya, eklenen, taşınan, adı değişen veya yerine başkası konan klasör yerinde kalır. Bir uygulamanın kapanmasını bekleyen kalemler **Yeniden denetle**'ye basınca yeniden ölçülür, çünkü o uygulama hâlâ yazıyordu.
6. Onaylamak için düğmeyi basılı tutman gerekir, tek tıklama yetmez. VoiceOver basılı tutamadığı için orada tek bir bilinçli hareket onaylar.
7. Geliştirme sürümü, sistemin geçici klasörü dışında silmeyi reddeder.

## Bilinen sınırlar

- Silme başladıktan sonra açtığın bir araç yaklaşık çeyrek saniyede fark edilir. O ana kadar yalnızca onayladığın önbellek dosyaları silinir.
- pip, uv, npm ve Gradle önbelleklerinde yalnızca bu araçların kullandığı adlar silinir, başka her şeyin yalnızca adı görünür ve yerinde kalır. Tam olarak böyle bir adla kendin klasör açtıysan Ferah bunu ayırt edemez. Araçların açtığı klasörlerin içindeki her şey ise gider, kendi dosyaların ve elle yaptığın değişiklikler de. Aynısı Xcode'un derleme klasörlerinin içi ve Spotify önbelleğinin tamamı için de geçerli.
- Finder'ın önbellek içine yazdığı `.DS_Store` görünüm dosyaları, sen onayladıktan sonra yazılmış olsa da silinir.
- macOS, başka bir kullanıcının açtığı programın (sistem hizmetleri veya `sudo` ile başlatılanlar) hangi dosyaları kullandığını söylemez. Ferah bildiği araçları programından tanır, ama tanımadığı birinin önbelleği kullandığını göremez.
- pip'i komutunu çağırmadan kendi içinde çalıştıran bir program, yalnızca önbellekte açık bir dosyası varken fark edilir. Tam o sırada temizlersen o kurulum yarıda kalabilir.
- Aynı dosyanın ayrı ayrı seçtiğin iki klasörde de adı varsa ikincisi kalabilir, çünkü ilkini silmek onu değiştirir.
- uv'yi `UV_LINK_MODE=symlink` ile kullanıyorsan sanal ortamların önbelleği gösterir, temizlikten sonra yeniden kurman gerekir. uv varsayılan olarak böyle çalışmaz.
- macOS bir klasörün yerini denetlemeyi ve içinden silmeyi tek adımda yapamaz, arada mikrosaniyelik bir boşluk kalır. Senin hesabında çalışan kötü niyetli bir program bu boşluğu veya testlerin geçici klasörünü zorlayabilir, ama öyle bir program dosyalarını Ferah olmadan da silebilir. Ferah kazalara karşı korur, virüse karşı değil.
- Ferah yeni bir uygulama. Silme kodunu geliştirme sırasında başka bir firmanın yapay zekâ modeli dokuz kez inceledi ve hiçbirinde onay vermedi. Son incelemede onaysız veri kaybı değil, yalnızca ekranda yanlış bilgi buldu. Haklı bulguları düzeltildi ya da yukarıda yazıyor, son düzeltmeler ise yeniden incelenmedi. Silme kodu kısa ve tek dosyada: [`SafeDeleter.swift`](../../FerahCore/Sources/FerahCore/SafeDeleter.swift). Lütfen oku.

## Sayılar ne anlama geliyor

- 1 GB = 1024³ bayt. Sayılar `du -sh` ve `df -h` ile aynıdır. Finder 1000'lik hesap kullandığı için aynı klasörü yaklaşık yüzde 7 büyük gösterir.
- "Son kullanım" Xcode'un kendi kaydıdır. Diğer araçlar kullanım tarihi tutmaz, onlarda "Son değişiklik" yazar: en yeni dosyanın tarihi.
- Açılan yer, silinen boyuttan küçük çıkabilir: başka bir uygulama o sırada yer kullanmış, Time Machine yedeği alanı tutmuş veya dosyaların bir kopyası başka yerde duruyor olabilir (uv kurduğu paketleri önbellekle ortak tutar).
