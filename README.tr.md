<p align="center">
  <a href="https://lithe.aliakpoyraz.com">
    <img src="docs/assets/icon.png" width="128" height="128" alt="Lithe uygulama simgesi">
  </a>
</p>

<h1 align="center">Lithe</h1>

<p align="center">
  <b>macOS'un eksik bıraktığı her şey, tek bir menü çubuğu uygulamasında.</b>
</p>

<p align="center">
  Her monitörde Retina. Yüzde 100'ün üstünde ve sıfırın altında parlaklık. Gerçek mikrofon kapatma.<br>
  Kapak kapalıyken bile uyanık kalan Mac. Akıcı kaydırma. Hiçbir şeyi silmeyen bir temizleyici.<br>
  Ve ağının engellediği siteler, yeniden açık.
</p>

<p align="center">
  <a href="https://github.com/aliakpoyraz/lithe/releases/latest"><img alt="macOS için indir" src="https://img.shields.io/badge/macOS_i%C3%A7in_indir-111111?style=for-the-badge&logo=apple&logoColor=white"></a>
  <a href="https://lithe.aliakpoyraz.com"><img alt="Web sitesi" src="https://img.shields.io/badge/Web_sitesi-F2F2F2?style=for-the-badge"></a>
</p>

<p align="center">
  <a href="https://github.com/aliakpoyraz/lithe/releases/latest"><img alt="Son sürüm" src="https://img.shields.io/github/v/release/aliakpoyraz/lithe?style=flat-square&color=111111&label=s%C3%BCr%C3%BCm"></a>
  <img alt="macOS 14 ve üstü" src="https://img.shields.io/badge/macOS-14%2B-111111?style=flat-square&logo=apple">
  <img alt="Apple Silicon" src="https://img.shields.io/badge/Apple_Silicon-111111?style=flat-square">
  <a href="LICENSE"><img alt="MIT lisansı" src="https://img.shields.io/badge/lisans-MIT-111111?style=flat-square"></a>
  <a href="https://github.com/aliakpoyraz/lithe/actions/workflows/ci.yml"><img alt="Derleme durumu" src="https://img.shields.io/github/actions/workflow/status/aliakpoyraz/lithe/ci.yml?style=flat-square&label=derleme"></a>
</p>

<p align="center">
  <sub>Ücretsiz ve açık kaynak &nbsp;·&nbsp; Hesap yok &nbsp;·&nbsp; Veri toplama yok &nbsp;·&nbsp; Türkçe &amp; English</sub>
</p>

<p align="center">
  <a href="https://lithe.aliakpoyraz.com">Web sitesi</a> &nbsp;·&nbsp;
  <a href="#kurulum">Kurulum</a> &nbsp;·&nbsp;
  <a href="docs/how-it-works.md">Nasıl çalışır</a> &nbsp;·&nbsp;
  <a href="CHANGELOG.md">Değişiklikler</a> &nbsp;·&nbsp;
  <a href="README.md">English</a>
</p>

<br>

<p align="center">
  <img src="docs/assets/screens/tr/hero.gif" width="860" alt="macOS’un eksik bıraktığı her şey, tek bir menü çubuğu uygulamasında. Ücretsiz ve açık kaynak. macOS 14 ve üstü, Apple Silicon.">
</p>

<br>

## Neden Lithe

Mac'i istediğin gibi kurmak genelde yarım düzine menü çubuğu uygulaması demek.
Harici monitörde Retina'yı geri getirmek için bir tane, gece kısmak için bir tane,
uyumasın diye bir tane, fare tekerleği için bir tane, diski temizlemek için bir tane,
engelli bir siteye girmek için bir tane. Altı simge, altı ayar penceresi, altı izin
sorusu, altı ayrı güncelleme.

Lithe bu işlerin hepsini tek uygulamada yapar: tek simge, tek pencere, bir kez
verilen izinler ve yalnızca gerçekten dokunduğun anahtarları tutan bir panel.

Her şey tek bir hatayla başladı. MacBook'un kapağını kapatıp harici monitörle
çalışınca masaüstü Retina olmaktan çıkıyor: macOS bir saniye önce kullandığı HiDPI
modunu sessizce listeden çekiyor, Sistem Ayarları'nda da geri getirmenin bir yolu yok.
Lithe o modu pencere sunucusunun kendi listesinde bulup geri koyuyor. Gerisi oradan
büyüdü.

### Önce ve sonra

| Durum | Yalnızca macOS | Lithe ile |
|---|---|---|
| Kapak kapalı, harici monitör artık Retina değil | Mod listeden kaybolmuş | Pencere sunucusunun kendi listesinde bulunup uygulanır |
| Hiç HiDPI sunmayan bir monitör | Ya bulanık ya minicik | Sanal ekran üzerinden 2× çizilir |
| Monitör en düşük ayarda bile fazla parlak | Minimumun altı yok | Görüntü daha da kararır, senin belirlediğin sınıra kadar |
| XDR MacBook'la güneşli bir oda | Tavan %100 | %150'ye kadar |
| Şarkının ortasında AirPods bağlanıyor | Giriş kulaklığa geçer, müzik telefon kalitesine düşer | Giriş dahili mikrofonda kalır |
| Toplantıda sessize almak | Her uygulamanın kendi düğmesi | <kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd>, sistem genelinde, doğrudan cihaz |
| Tekerlek kesik kesik kayıyor | Değiştirecek ayar yok | Akıcı, üstelik yönü ayrı |
| Sesi biraz kısmak | Bir tuş ya da menü çubuğuna gitmek | Trackpad'in kenarında tek parmak |
| Dock laptop ekranına kaçıyor | Bunun için ayar yok | Ana ekrana sabitlenir |
| Pilde kapak kapalı | Uyur, dışa aktarma yarıda kalır | Pil eşiğine kadar uyanık kalır |
| Disk dolu | Neyin yer kapladığını tahmin et | Ev klasörün saniyeler içinde ölçülür, en büyüğü başta |
| Ağın engellediği bir site | Her şeyi yavaşlatan bir VPN | Açılır, yalnızca o alan adına dokunulur |

<br>

## Özellikler

### Ekranlar

- **Her monitörde Retina.** Lithe pencere sunucusunun gizli mod listesini okur. Bu
  liste Sistem Ayarları'nın gösterdiğinden uzundur (27 inç 1440p bir monitörde 139'a
  karşı 304 mod) ve macOS'un kapak kapalıyken sakladığı HiDPI modlarını da içerir.
- **macOS'un HiDPI vermediği yerde HiDPI** *(deneysel)*. macOS'un ölçeklemeyi
  reddettiği monitörler 2× bir sanal ekran üzerinden yansıtılır.
- **Hangi mod keskin, bil.** Her mod *piksel piksel*, *temiz 2×* ya da
  *ölçekli · yumuşak* diye etiketlenir; en keskin seçeneğe tek tıkla geçilir.
- **Kablonun ne taşıdığını gör.** Renk biçimi ve bit derinliği, örneğin
  `10-bit YCbCr 4:2:2`; bağlantı 4:2:2'ye düştüğünde uyarı.
- **Kapak açıkken dahili ekranı kapat.** MacBook yanında açık dururken harici
  monitörde çalış, kendi ekranı karanlıkta kalsın.
- **Her masaya bir profil.** Modlar, ses çıkışı ve DPI, bağlı ekran takımına göre
  kaydedilir; o takım yeniden bağlanınca kendiliğinden uygulanır.
- **Monitörün girişini değiştir.** Panelden ya da
  <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>I</kbd> ile HDMI, DisplayPort ve USB-C
  arasında geç; DDC'ye yanıt veren monitörlerde. Adları ve kodları sen düzenlersin.
- **Ekranlar koyduğun yerde kalır.** Uyku ya da yeniden takılan kablo dizilimi
  karıştırırsa Lithe geri koyar.
- **Monitörü döndür** ya da kablosunu çekmeden kullanımdan çıkar.
- Her mod için yenileme hızı, tek anahtarla yüksek yenileme ve 60 Hz arasında geçiş.

### Parlaklık

- **Her ekrana tek kaydırıcı**, ışık kimdeyse onunla konuşur: dahili ve Apple
  ekranlarında sistem, harici monitörlerde DDC/CI, geri kalanında görüntü karartma.
- **Sıfırın altı.** Arka ışık en düşüğe indikten sonra görüntünün kendisi kararır;
  en düşük ayarı bile gece fazla parlak kalan monitör için.
- **XDR'de %100'ün üstü.** MacBook Pro'nun Liquid Retina XDR'si gibi HDR payı olan
  ekranlarda kaydırıcı güneşli odalar için %150'ye uzanır.
- **Klavyenin kendi tuşları.** Parlaklık tuşları imlecin altındaki harici monitörü
  ayarlar; ses tuşları, ses monitörün hoparlöründen çıkarken onu.
- **Güne uyan parlaklık.** Gün doğumunda, gün batımında ve seçtiğin saatlerde birer
  seviye. Şehri listeden seçersin, konum izni istemez.
- Kısayollar odaktaki ekranı değil, imlecin altındaki ekranı ayarlar.

### Ses

- **Gerçek mikrofon kapatma.** Bir uygulamanın düğmesi değil, giriş cihazının
  kendisi; sistem genelinde, kapalıyken menü çubuğunda gösterge.
  <kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd>.
- **İyi mikrofon yerinde kalsın.** AirPods bağlanınca macOS girişi onlara alır,
  müziğin telefon kalitesine düşer. Lithe bu otomatik geçişi geri alır; senin
  yaptığın seçime dokunmaz.
- **Tek tıkla kulaklık.** Eşleşmiş Bluetooth kulaklıklar pil seviyeleriyle panelde
  durur. Tıkla, bağlansın ve ses ona geçsin.
- **Uygulama başına ses** ve cihaz başına ses seviyesi hafızası.

### Fare ve pencereler

- **Akıcı tekerlek kaydırma**, ekranın kendi yenileme hızında oynatılır. Trackpad ve
  Magic Mouse'a hiç dokunulmaz.
- **Farenin yönü ayrı.** Tekerleği dikeyde ya da yatayda ters çevir, trackpad doğal
  kaydırmada kalsın.
- **Fare tuşları.** Orta, geri ve ileri tuşları Geri, İleri, Mission Control,
  Uygulama Exposé, Launchpad ya da Masaüstünü Göster yapabilir.
- **Trackpad'in kenarları.** Tek parmakla kenar boyunca kaydır: üstte parlaklık, solda ses,
  sağda klavye ışığı, altta geri ve ileri sarma. Her adımı parmağında hissedersin, imleç
  yerinde kalır. Bir kenar parça da değiştirebilir, tarayıcının sekmeleri arasında da gezebilir.
- **Pencere döşeme.** Yarımlar, orta ve tam ekran, klavyeden.
- **Yerinde duran bir Dock.** Laptop ekranına atlamasın, ya da kenara dokunarak onu
  istediğin ekrana çağır.
- Gizli Finder ve ekran görüntüsü ayarları, Dock gecikmesi, tüm harici diskleri çıkar.

### Güç

- **Uyanık tut**, bir süreliğine, sen kapatana dek ya da seçtiğin uygulamalar
  çalışırken.
- **Kapak kapalıyken bile, pilde bile.** Çantada bitmesi gereken dışa aktarma için.
- **Sunum modu.** Dock'u ve masaüstü simgelerini gizler, diğer ekranları karartır,
  uykuyu erteler; işin bitince hepsini geri koyar.
- **Zamanlayıcı** ile sonra uyut, ekranı kapat ya da bilgisayarı kapat.

### Bakım

- **Disk analizi.** Bir milyon dosya ve 180 GB, 13 saniyede ölçülür; en büyüğü
  başta, `du`'nun saydığı gibi sayılır.
- **Temizlik.** Önbellekler, günlükler, derleme çıktıları, çökme raporları ve eski
  kurulum dosyaları. Yalnızca sistemin kendiliğinden yeniden ürettikleri önceden
  seçili gelir.
- **Kaldırıcı.** Artıklar ada göre değil, paket kimliğine göre bulunur.
- **Beş onarım**, her biri gerçek bir belirti için: DNS önbelleği, Birlikte Aç
  listesi, Hızlı Bakış, Finder ve Dock, Spotlight dizini.
- "RAM boşalt" düğmesi yok. macOS belleği zaten yönetir; zorla boşaltmak yalnızca bir
  sonraki açılışı yavaşlatır.

### Ağ

- **DPI ile engellenen siteleri aç.** Bazı ağlar bir siteyi bağlantının ilk
  paketindeki adını okuyarak engeller. Listelediğin alan adları için, yalnızca
  onlar için, Lithe'nin yerel vekil sunucusu o paketi böler ve süzgeç adı
  kaçırır; sunucuya giden baytlar aynı kalır.
- **VPN değil.** Uzak sunucu yok, hiçbir şey yavaşlamaz; listelemediğin her şey
  olduğu gibi geçer, bu yüzden gün boyu açık kalabilir.
- **Kurallar** onu uygulamaya, Wi-Fi ağına ya da günün saatine göre açar; **Test**
  bir sitenin açılıp açılmadığını ve nedenini tek cümleyle söyler.
- **DNS seçici**, tüm ağ servislerine tek seferde uygulanır.

### Her şey elinin altında

- **Sağlık.** "Bu neden çalışmıyor?" sorusunun tek sayfalık cevabı: eksik bir izin,
  4:2:2'de çalışan bir bağlantı, başka bir uygulamanın kaptığı bir kısayol. Her
  satırda onu düzelten düğme var.
- **Komut paleti.** Her yerden <kbd>⌥</kbd><kbd>⌘</kbd><kbd>K</kbd>, sonra
  istediğin ayarın adını yaz.
- **Senin panelin, senin sıran.** Menü çubuğu panelindeki denetimleri ekle, çıkar,
  sürükle; yalnızca kullandıkların kalsın.
- **Ekranda yanıt.** Klavyeden değiştirdiğin şey ekranın altında kısa süre görünür.
- **Ayarların tek dosyada.** Tercihleri, kısayolları ve profilleri dışa aktar, başka
  bir Mac'te içe aktar.
- macOS Tahoe'nun Liquid Glass tasarımı için yapıldı.

<br>

<table>
  <tr>
    <td><img src="docs/assets/screens/tr/brightness.webp" width="420" alt="%100’ün üstünde, sıfırın altında parlaklık. XDR ekranlarda %150’ye kadar, her ekranda daha derin karartma."></td>
    <td><img src="docs/assets/screens/tr/mic-mute.webp" width="420" alt="Gerçek mikrofon kapatma, sistem genelinde. ⌥⌘M girişin kendisini kapatır, tüm uygulamalarda aynı anda."></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screens/tr/keep-awake.webp" width="420" alt="Kapak kapalıyken de uyanık. Kapak kapalıyken, pilde bile çalışmaya devam eder."></td>
    <td><img src="docs/assets/screens/tr/scrolling.webp" width="420" alt="Her farede akıcı kaydırma. Fare tekerleği zıplamak yerine kayar."></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screens/tr/dock.webp" width="420" alt="Yerinde duran bir Dock. Seçtiğin ekranda kalır."></td>
    <td><img src="docs/assets/screens/tr/blocked-sites.webp" width="420" alt="Ağının engellediği siteler yeniden açık. Yalnızca listene eklediğin alan adlarına dokunan yerel bir proxy."></td>
  </tr>
  <tr>
    <td><img src="docs/assets/screens/tr/presentation.webp" width="420" alt="Tek tıkla sunum modu. Dock’u ve masaüstü simgelerini gizler, diğer ekranları karartır."></td>
    <td><img src="docs/assets/screens/tr/command-palette.webp" width="420" alt="⌥⌘K her ayarı bulur. Her yerden bir ayarın adını yaz, doğrudan ona git."></td>
  </tr>
</table>

<br>

## Geri alınabilsin diye yapıldı

Lithe, macOS'un yanlış dokunulunca Mac'i kötü durumda bırakabilecek köşelerine
uzanıyor. Bu yüzden her birinin bir dönüş yolu var.

- macOS'un doğrulamadığı **ekran modları**, tutmayı seçmezsen 15 saniye sonra geri döner.
  Yeni bir döndürme de öyle.
- **Karartma** seçtiğin sınırın altına inmez,
  <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd> ile kalkar, Lithe kapanır ya da
  çökerse kendiliğinden gider.
- **XDR parlaklığı** pil azaldığında ya da Mac ısındığında %100'e iner ve diske hiç
  yazılmaz.
- **Yanan son ekran** asla kapatılmaz. Kapatılan ekran, Lithe kapanınca da çöktükten
  sonra da geri açılır.
- **Kapak kapalıyken uyanık tutma**, küçük bir root bekçisiyle korunur: Lithe
  giderse ya da pil eşiğin altına inerse normal uyku geri gelir.
- **Temizlik** dosyaları silmez, Çöp Sepeti'ne taşır. Finder'daki *Geri Koy* işi
  geri alır.
- **Sistem vekil ayarı** Lithe kapanınca eski hâline döner.
- **Sanal HiDPI ekranı**, açılışta <kbd>⇧</kbd> basılı tutularak atlanabilir.

<br>

## Kurulum

### Homebrew

```bash
brew install --cask aliakpoyraz/tap/lithe
```

### İndirme

1. Son `Lithe-<sürüm>.zip` dosyasını
   [Releases](https://github.com/aliakpoyraz/lithe/releases/latest) sayfasından indir.
2. **Lithe.app**'i Uygulamalar klasörüne taşı ve aç. Lithe menü çubuğunda yaşar;
   panel için simgesine tıkla, tam pencere için **Lithe'yi Aç**'ı seç.

Her sürüm Developer ID ile imzalanır, Apple'ın noter onayından geçer ve yanında bir
`.sha256` sağlama dosyası gelir.

### Gereksinimler

- macOS 14 Sonoma ya da üstü, Apple Silicon işlemcili bir Mac
- Harici monitörde DDC parlaklık: Apple Silicon
- %100'ün üstünde parlaklık: HDR payı olan bir ekran
- Uygulama başına ses: macOS 14.2 ya da üstü

### Kaynaktan derleme

```bash
brew install xcodegen
git clone https://github.com/aliakpoyraz/lithe.git
cd lithe
./build.sh          # → dist/Lithe.app
```

Xcode gerekir; yalnızca Command Line Tools ile uygulama paketi derlenemez. Testler
ve sürüm çıkarma için [Nasıl çalışır](docs/how-it-works.md#development) belgesine bak.

<br>

## Gizlilik ve izinler

Lithe'de hesap ve analitik yok. Kendiliğinden yaptığı iki istek var: günde bir kez
yeni sürüm var mı diye GitHub'daki sürüm listesine bakar (Ayarlar'dan kapatılır) ve
Cloudflare (1.1.1.1) ya da Google (8.8.8.8) üzerinden DNS-over-HTTPS; o da yalnızca
kuralı bunu isteyen engelli alan adları için. İkisi de bu Mac hakkında hiçbir şey
göndermez. Güncellemeler kurulmadan önce EdDSA imzası ve Developer ID ile doğrulanır.

İzinler, ihtiyaç duyan özelliği ilk kullandığında istenir; açılışta asla.

| İzin | Ne için |
|---|---|
| **Erişilebilirlik** ¹ | Akıcı kaydırma, fare tuşları ve yönü, pencere döşeme, Dock konumu, klavye tuşlarının monitörde çalışması, trackpad kenarından tarayıcı sekmeleri |
| **Bluetooth** | Kulaklıkları listelemek ve bağlamak; Ses sayfasındaki bir düğmeden istenir |
| **Ses kaydı** | Uygulama başına ses mikseri |
| **Konum** | Wi-Fi adını okumak, yalnızca bir ağ kuralı onu kullanıyorsa |
| **Yönetici** | Kapak kapalıyken uyanık tutma ve iki onarım; macOS'un kendi parola kutusuyla |

¹ macOS 27'de adı **Aygıt Denetimi ve Veri Erişimi**, 27.3'te **Sistem ve Uygulama
Korumasını Geçersiz Kılma**. Lithe, kullandığın sürümün adımlarını gösterir.

<br>

## Klavye kısayolları

Sistem genelinde çalışır, **Ayarlar → Klavye Kısayolları**'ndan değiştirilebilir.

| Kısayol | İşlem |
|---|---|
| <kbd>⌥</kbd><kbd>⌘</kbd><kbd>K</kbd> | Komut paleti |
| <kbd>⌥</kbd><kbd>⌘</kbd><kbd>M</kbd> | Mikrofonu kapat ya da aç |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>H</kbd> | Son kulaklığı bağla ya da ayır |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>↑</kbd> / <kbd>↓</kbd> | İmlecin altındaki ekranın parlaklığı |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd> | Ek karartmayı ve XDR artışını kaldır |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>I</kbd> | Monitörün sonraki girişi |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>←</kbd> / <kbd>→</kbd> | Pencereyi sola ya da sağa yerleştir |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↑</kbd> / <kbd>↓</kbd> | Üst ya da alt yarı |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>C</kbd> | Ortala |
| <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↩</kbd> | Ekranı doldur |

<br>

## Sık sorulanlar

<details>
<summary><b>Lithe gerçekten ücretsiz mi?</b></summary>
<br>

Evet. MIT lisanslı; Pro sürümü, deneme süresi ya da hesap yok. Sana birkaç uygulama
satın alımı kazandırdıysa GitHub'da bir yıldız en güzel teşekkür.

</details>

<details>
<summary><b>Neden Mac App Store'da yok?</b></summary>
<br>

App Store kum havuzu (sandbox) şartı koyuyor ve Lithe'nin yaptığı işlerin çoğu orada
yasak: pencere sunucusunun gizli mod listesi, olay dinleyicileri, sistem vekil
ayarı, DDC, ev klasörü genelinde temizlik, yönetici yetkili betikler.

</details>

<details>
<summary><b>DPI özelliği bir VPN mi?</b></summary>
<br>

Hayır. Hiçbir şey Mac'inden üçüncü taraf bir sunucu üzerinden çıkmaz. Lithe yalnızca
listelenen bir siteye giden ilk paketin nasıl bölündüğünü değiştirir. IP adresiyle
engellenen siteler bu yolla açılmaz; onlar için VPN gerekir.

</details>

<details>
<summary><b>Ekran fazla karanlık kaldı.</b></summary>
<br>

<kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>0</kbd>'a bas ya da Lithe'den çık.
Görüntü ayarlarda seçtiğin sınırın altına hiç inmez.

</details>

<details>
<summary><b>Harici monitörde yazılar yumuşak görünüyor.</b></summary>
<br>

İki nedeni de Ekranlar sayfası gösterir. Ya mod kesirli bir ölçek (*ölçekli ·
yumuşak* etiketli; bir *temiz 2×* seç), ya da kablo bağlantısı YCbCr 4:2:2'ye düşmüş;
bunu hiçbir yazılım değiştiremez, monitörün kendi menüsünü, başka bir kabloyu ya da
başka bir girişi dene. [İkisi hakkında daha fazlası](docs/how-it-works.md#the-pixel-grid-check).

</details>

<details>
<summary><b>Güncellemeden sonra kaydırma ya da döşeme çalışmıyor.</b></summary>
<br>

macOS'u güncellediysen iznin adı değişmiş ve yeniden verilmesi gerekiyor olabilir:
27.3'ten itibaren adı **Sistem ve Uygulama Korumasını Geçersiz Kılma** ve yalnız seçili
uygulamalara verilmesi yetmez. Sağlık sayfası kendi sürümünün adımlarını gösterir.

Lithe'yi kendin derlediysen: macOS izni uygulamanın imzasına bağlar. Her sürüm aynı
imzayı taşıdığı için izin güncellemeden sonra da korunur; kendi derlediğin sürüm farklı
imzalanır ve izni yeniden ister. Lithe'yi **Sistem Ayarları → Gizlilik ve Güvenlik**
altındaki o listeden kaldırıp yeniden ekle.

</details>

<details>
<summary><b>Nasıl kaldırırım?</b></summary>
<br>

Lithe'den çık ve Çöp Sepeti'ne taşı. Lithe kapanırken sistem vekil ayarını geri
koyar, geride çalışan bir şey kalmaz. Tertemiz bir başlangıç için
`~/Library/Application Support` altındaki klasörünü de sil.

</details>

<br>

## Nasıl çalışır

Lithe yerel Swift ve SwiftUI ile yazıldı; Electron yok, paketlenmiş ikili dosya yok,
yukarıdaki bekçi dışında arka plan servisi yok. Mühendislik notları
[docs/how-it-works.md](docs/how-it-works.md) belgesinde (İngilizce):

- [Neden pencere sunucusunun gizli mod listesi](docs/how-it-works.md#the-private-mode-list)
  ve arkasındaki 212 baytlık yapı
- [Piksel ızgarası denetimi](docs/how-it-works.md#the-pixel-grid-check) ve
  [kablo sinyali göstergesi](docs/how-it-works.md#the-cable-signal-readout)
- [%100'ün üstünde ve sıfırın altında parlaklık](docs/how-it-works.md#brightness-beyond-the-panel)
- [Akıcı kaydırma](docs/how-it-works.md#smooth-scrolling),
  [trackpad'in kenarları](docs/how-it-works.md#the-trackpads-edges) ve
  [Dock kilidi](docs/how-it-works.md#dock-position)
- [Tanılama](docs/how-it-works.md#diagnostics), [mimari](docs/how-it-works.md#architecture)
  ve [geliştirme](docs/how-it-works.md#development)

<br>

## Lisans

[MIT](LICENSE) © 2026 Ali Akpoyraz

<br>

<p align="center">
  <a href="https://lithe.aliakpoyraz.com">
    <img src="docs/assets/icon.png" width="40" height="40" alt="Lithe">
  </a>
  <br>
  <sub><i>lithe</i> (İng.) — hafif, esnek, çevik.</sub>
  <br>
  <sub><a href="https://lithe.aliakpoyraz.com">lithe.aliakpoyraz.com</a></sub>
</p>
