# Değişiklikler

Biçim: [Keep a Changelog](https://keepachangelog.com/tr/1.1.0/),
sürümleme [SemVer](https://semver.org/lang/tr/).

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
