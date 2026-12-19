# Değişiklikler

Biçim: [Keep a Changelog](https://keepachangelog.com/tr/1.1.0/),
sürümleme [SemVer](https://semver.org/lang/tr/).

## [1.0.1]

### Eklendi
- **Güncellemeler:** Lithe yeni sürümleri kendisi bulur ve kurar (Sparkle). Günde bir
  kez GitHub'daki sürüm listesine bakar; bu Mac hakkında hiçbir şey göndermez. Yeni
  sürüm bulununca panelde bir satır ve menü çubuğunda küçük bir ok çıkar; indirilen
  sürüm kurulmadan önce EdDSA imzası ve Developer ID ile doğrulanır. Ayarlar'dan
  kapatılır.
- **Panelde ses ayrıntıları:** ses kaydırıcısına tıklayınca altında açılır (sürüklemek
  sesi ayarlamaya devam eder, sağ uçtaki ok durumu gösterir): çıkış cihazları ve ses
  çalan her uygulamanın seviyesi, ölçeri ve susturması. Sağ tıkla bir uygulamanın
  hangi hoparlörden çalacağı seçilir.

### Düzeltildi
- Uygulama başına ses yönlendirmesi kurulamadığında Lithe çöküyordu (aynı bellek iki
  kez bırakılıyordu).
- Lithe çöker ya da zorla kapatılırsa DPI proxy'si ölü bir porta bakar ve internet
  bir sonraki açılışa kadar kesik kalırdı. Artık ayrı bir bekçi süreç bir saniye
  içinde proxy'yi kapatıyor ve ortam değişkenlerini temizliyor.
- Uygulama karıştırıcısında sistem sesleri ve komut satırı oynatıcıları ayrı satır
  olarak görünüyordu; onları ana ses kaydırıcısı zaten yönetiyor.
- Lithe'nin kendi iç ses aygıtı ("Lithe Mixer") çıkış listelerinde görünüyordu.
- Yerel (ad-hoc) derlemeler sertleştirilmiş çalışma zamanı olmadan derleniyor;
  Sparkle'la birlikte açılışta çökmesinler diye.

## [1.0.0]

İlk sürüm. Developer ID ile imzalı ve Apple'ın noter onayından geçmiş; macOS 14
Sonoma ya da üstü, Apple Silicon işlemcili Mac (yalnız arm64).

### Eklendi
- **Ekran:** pencere sunucusunun kendi listesinden HiDPI modları (kapak kapanınca
  kaybolan Retina modu dahil), HiDPI sunmayan monitörde sanal ekranla 2× (deneysel),
  her modda keskinlik etiketi, kablodaki renk biçimi ve bit derinliği, 15 saniyelik
  onaylı mod geçişi, kapak açıkken dahili ekranı kapatma, bağlı ekranlara göre
  profiller.
- **Parlaklık:** her ekrana tek kaydırıcı (sistem, DDC/CI ya da görüntü karartma),
  ışığın en düşüğünün altına inen karartma, XDR ekranlarda %150'ye kadar, imlecin
  olduğu ekranı ayarlayan kısayollar.
- **Ses:** sistem genelinde gerçek mikrofon susturma (⌥⌘M), AirPods bağlanınca
  girişin yerinde kalması, eşleşmiş kulaklıklara tek tıkla bağlanma, uygulama başına
  ses, cihaz başına seviye hafızası.
- **Fare ve pencereler:** kesintisiz tekerlek kaydırması, trackpad'den ayrı fare
  yönü, fare tuşlarına eylem, klavyeden pencere yerleştirme, ana ekranda kalan Dock,
  gizli Finder ve ekran görüntüsü ayarları, harici diskleri çıkarma.
- **Güç:** uyanık tut (kapak kapalıyken ve pilde de), sunum modu, uyutma ve kapatma
  zamanlayıcısı.
- **Bakım:** disk analizi, hiçbir şeyi silmeyen temizlik, paket kimliğine göre
  kaldırma, beş onarım.
- **Ağ:** DPI ile engellenen siteler için yerel proxy (yalnız listedeki alan
  adlarına dokunur), uygulama, Wi-Fi ve saate göre kurallar, site testi, DNS seçimi.
  Seçilen DPI modu kalıcıdır. DPI kapanınca, ortam değişkeni seçeneği açıksa port
  Lithe açık kaldıkça doğrudan iletir; DPI açıkken başlatılan terminaller bağlantı
  hatasına düşmez.
- Sağlık sayfası, komut paleti (⌥⌘K), düzenlenebilir menü çubuğu paneli.
- `lithe://` adresleri: pencereyi istenen sayfada açma, parlaklık ve DPI modu.
- Türkçe ve İngilizce arayüz, dil uygulamanın içinden seçilir.

### Bilinen sınırlar
- Mac App Store'a giremez (özel API ve sandbox dışı işler).
- Root gerektiren DPI teknikleri (sahte TTL, sıra dışı segment) kapsam dışı.
- Erişilebilirlik izni imzaya bağlıdır. Sürümler aynı imzayı taşıdığı için izin
  güncellemelerde korunur; ad-hoc imzalı yerel derlemede her yeniden derlemede
  tekrar istenir.
