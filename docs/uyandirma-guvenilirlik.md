# Uyandırma Hizmeti güvenilirlik incelemesi

19 Aralık 2026 · Kurulum rehberi, alarm_plus 0.2.0 kaynakları ve mevcut proje üzerinde statik inceleme. İlk cihaz denemeleri aşağıda yer alıyor.

## 20 Aralık 2026 · 2209116AG · Android 13 (API 33)

Geçici Flutter giriş noktası, uygulamanın gerçek Android kanalını ve müzik indirme işlevini kullandı. İlk deneme doğrudan liste beklediği için durdu. Aktif listeyi menba bağlantısından okuyan ikinci denemede 1.628 adres alındı ve 1.600.520 baytlık yedek indirildi.

| Cihaz saati | Gözlem |
|---|---|
| 00:08:29.133 | 30 saniyelik deneme çağrısı tamamlandı |
| 00:08:59.572 | Alarm servisi başladı |
| 00:08:59.710 | Yedek oynatıcısına başlatma komutu verildi |
| 00:09:01.142 | Rastgele ağ akışı 40 ms konumuna ulaştı ve yedek bırakıldı |
| 00:09:06.765 | Erteleme servisi durdurdu. Android 00:14:06.728 için yeni alarm kaydetti |
| 00:09:18.836 | Test alarmları iptal edildi. Uygulama pasif durum bildirdi, sistemde bekleyen test alarmı kalmadı |

Geçici APK kaldırıldı. Kullanıcı ilk denemede birkaç saniye ses duyduğunu doğruladı. Erteleme sonrası ikinci çalma, elle kurulum ve uzun bekleme ölçülmedi.

### Aynı cihazda kilit ekranı ve erişilemeyen sunucu

20 Aralık 2026 günü 00.15 için tek seferlik alarm kuruldu. Wi-Fi açık kaldı. Test paketi akışı erişilemeyen yerel adrese yönlendirdi. Android kilit ekranını gösterirken ve ekran beklemedeyken servis 00:15:00.489'da başladı. Yedek müzik 00:15:00.595'te başlatıldı. Ağ akışı 00:15:10.581'de zaman aşımına uğradı. Android alarm ses odağı uygulamada kaldı. Testin otomatik durdurma sınırı 00:15:21.339'da devreye girdi. Bekleyen alarm kalmadı ve geçici paket kaldırıldı. Kullanıcı sesi duyduğunu ve ekranın açılmadığını doğruladı. Bu denemeden sonra ayrı bir alarm ekranı ve tam ekran bildirim desteği eklendi. Sonraki canlı testte ekranın açılışı kontrol edildi. Kilit ekranından erteleme ayrıca denenmeli.

### 20 Aralık 2026 · Normal uygulama ile canlı test

İlk denemede MIUI kilit ekranında gösterme iznini reddetti. Kullanıcı bu izni verdikten sonra 30 saniyelik deneme çalıştırıldı. Android hedefi 00:38:12.825, servis başlangıcı 00:38:15.395, kilit açık değilken kontrollerin odaklanması 00:38:16.230, doğrudan ağ akışına geçiş 00:38:17.293 ve durma 00:38:21.159 olarak kaydedildi. Yedek oynatıcı başlamadı. Hedeften ağ oynatımına toplam 4,468 saniye geçti. Bu süre ilk duyulabilir sesin ölçümü değildir. 23 Aralık 00.26 alarmı korundu.

Kullanıcı kilidi açmadan Kapat düğmesine basabildiğini ve yalnızca bir parça duyduğunu doğruladı.

### Android alarmı kaydetmeden önce kilit ekranı doğrulaması

Android 12 ve üzerindeki tüm cihazlarda kurulum ve güncelleme öncesi bildirimleri, kesin alarm iznini, yüksek bildirim önceliğini ve alarm sesini kontrol et. Android 12 ve 12L sürümlerinde bildirimler kapalıysa uygulamanın bildirim ayarlarına git. Android 13 ve üzerinde bildirim iznini iste. Android 14 ve üzerindeki cihazlarda tam ekran iznini de denetle. Üreticinin özel iznini her sürümde okuyacak ortak Android API'si yoktur.

1. İlk kurulumda Başla düğmesine dokun. İstenen izinleri sırayla aç. Denemeyi başlat düğmesine dokun ve 10 saniye içinde telefonu kilitle.
2. Deneme ekranında kilidi açmadan Eyvallah düğmesine bas. Ses başladığında 60 saniyelik sayaç başlar. Yan ses tuşları alarm düzeyini değiştirir. Alarm düzeyi yarının altındaysa kurulumda düşük ses uyarısı gösterilir. Süre dolması, kilidi açıp kapatma veya bildirimden durdurma doğrulama sağlamaz.
3. Günler, saat, yedek parça ve ses düzeyini seç. Son ekranda tarih ve saati kontrol ederek kaydet. Başarılı deneme cihazda saklanır. Sistem sürümü değişirse veya gerekli izinlerin kaybı algılanırsa yeniden doğrulama istenir. Önceki sürümde yapılan denemeler kalıcı olarak kaydedilmedi. Kayıtlı alarmlar korunur. İsteğe bağlı denemeler Alarmı test et menüsündedir.

Bu deneme o andaki kilit ekranı davranışını doğrular. Sonradan üretici izninin değiştirilmesini tüm cihazlarda algılama garantisi yoktur. Yayın öncesinde her üreticide izin kapalıyken kaydın reddedildiğini ve izin açıkken denemenin geçildiğini ayrıca kontrol et.

20 Aralık günü Android 13 cihazında güncelleme sonrası doğrulama denemesi 00:46:14.758'de başladı. Kontroller 00:46:15.566'da telefon kilitliyken odaklandı, deneme 00:46:18.238'de durdu. 23 Aralık alarmı korundu. Bu ölçüm izin kapalıyken yapılacak olumsuz senaryo testini kapsamıyor.

## Redmi Note 9 Pro · Android 12 (API 31)

### 20 Aralık 2026 sabahı · İlk gece denemesi

Kullanıcı ilk alarmda yedeği, iki ertelemede farklı parçalar duydu. Android AlarmManager, olay günlüğü, pil geçmişi, ses ve medya kayıtları aşağıdaki akışı gösteriyor. Saatler cihazın yerel saatidir.

| Saat | Olay |
|---|---|
| 09:00:00.994 | Sistem 09.00 alarmını tetikledi. |
| 09:00:01.057 | Android alarm alıcısı için uygulama sürecini başlattı. |
| 09:00:41.741 | Uygulama alarm için ses odağı istedi. Pil geçmişinde bundan önce işlemci 39,166 saniye boyunca çalışmıyor göründü. |
| 09:00:41.918 | İlk ağ oynatıcısı oluşturuldu. |
| 09:00:44.262 | Ağ oynatıcısı başladı. Ses çıkışı sıfırda kaldı. |
| 09:00:44.623 | Yedek oynatıcı oluşturuldu. İlk ağ oynatıcısının medya süresi 385 ms olarak kaydedildi. |
| 09:00:44.803 | Yerel ses çıkışı tam uygulama düzeyinde başladı. |
| 09:07:07.098 ve 09:21:50.733 | Ertelemelerde iki ayrı ağ parçası başladı. Süreleri 237,427 ve 170,266 saniyeydi. |

İlk ağ kaynağına ulaşıldı. Sessiz hazırlık sırasında oynatma ilerlemesi doğrulanmadan 2,5 saniye sınırına ulaşılması en olası açıklamadır. Uygulamanın ayrıntılı gece günlüğü kalmadığı için kesin hata kodu bilinmiyor. Ses çıkışının başlama ölçümü hoparlörden ilk duyulan anı vermez.

### İlk geceden sonra yapılan Android güncellemesi

20 Aralık 2026'da Redmi Note 9 Pro'ya yüklenen sürümde Android alarm kayıtları 21 Aralık 08.57 için sessiz hazırlığı ve 09.00 için asıl alarmı ayrı ayrı gösterdi. Alıcı, servis kendi işlemci kilidini alana kadar en fazla 15 saniye işlemciyi uyanık tutuyor. Uzun bekleme sonrası ilk ses gecikmesi yeni bir gece denemesinde ölçülmeli.

30 saniyelik denemede indirme 09:56:00.723'te sıraya girdi ve 09:56:02.624'te hazırdı. Hedef 09:56:30.700 iken oynatıcı 09:56:30.853'te hazır parçayı başlattı. Bu 153 ms fark yazılım kaydıdır. Kontroller 09:56:31.570'te kilit açılmadan odaklandı. Bu kısa deneme, gece boyunca bekleme ve geç gelen internet senaryolarını kapsamıyor.

Önceki sürümlerin deneme sonuçları aşağıda korunmuştur.

20 Aralık 2026 tarihinde normal uygulamanın 1.1.28 debug sürümü kablosuz bağlantı üzerinden kuruldu ve açıldı. Kesin alarm ve tam ekran izinleri açıktı. MIUI kilit ekranı izni kurulumda kapalıydı. Aşağıdaki ilk deneme sonuçları ayrı pakete aittir.

Kablosuz ADB üzerinden ayrı bir debug paketinde WakeAlarm ve WakeService kodları çalıştırıldı. Pakette sürüm kontrolü API 31'e çekildi, Flutter çağrıları test girdileriyle oluşturuldu ve servis 4 saniye sonra durduruldu. Bu ilk denemede ana uygulama yalnız Android 13 ve üzerini destekliyordu. Cihazın ses ayarları değiştirilmedi.

| Durum | Servisin başlama zamanı | Oynatıcı gözlemi |
|---|---|---|
| Yanıt vermeyen yerel adres | Sistem hedefine göre +46 ms | Yedek MP3 konumu 0,5 saniyede 14 ms, 3,5 saniyede 3001 ms |
| Yerel HTTP sunucusu | Testte kaydedilen hedefe göre +48 ms | Yedek bırakıldı, HTTP oynatıcı konumu 2 saniyede 1488 ms, 3,5 saniyede 2988 ms |
| Bozuk yedek ve erişilemeyen adres | Testte kaydedilen hedefe göre +32 ms | Gömülü tonun konumu 0,5 saniyede 187 ms, 2 saniyede 1688 ms, ardından döngü başladı |
| Arka plan süreci sonlandırıldı | Testte kaydedilen hedefe göre +419 ms | Android yeni süreç başlattı, yedek çalma konumu 3,5 saniyede 3143 ms oldu |

Son denemede yalnızca test paketinin arka plan süreci adb shell am kill ile sonlandırıldı. Ayarlardaki Zorla durdur işlemi farklıdır. Test paketi sonrasında kaldırıldı ve bekleyen deneme alarmı kalmadığı kontrol edildi.

Servis zamanı ilk duyulur ses zamanı değildir. Gerçek müzik arşivi, hoparlör çıkışı, kilit ekranı, üretim paketi, uzun bekleme ve iOS bu denemelerle doğrulanmadı.

## Kullanıcının duyacağı ses

Kurulumda kullanıcı bir yedek parça seçer. Dosyayı geçici konuma indir, indirme bütünlüğünü ve hedef oynatıcıyla çözülebildiğini kontrol et, kalıcı konuma taşı. Önbellek temizliği, oturum kapanması veya arşivden silme etkin alarmın kopyasını kaldırmamalı. Dosyayı benzersiz sürüm adıyla sakla. Son alarm referansı kalkınca temizle.

**Android 12+** üzerinde hazırlık alarmdan üç dakika önce, daha az süre kaldıysa hemen planlanır. Erteleme ve kayıtlı alarm denemesi ayrı birer parça hazırlar. Android ağ bağlantısını bekler. Pil kısıtları veya indirme süresi nedeniyle hazırlık yetişmeyebilir. Yalnızca tam indirilen, oynatıcıyla kontrol edilen ve ilgili alarm saatinden önce kaydedilen dosya kullanılır.

Alarm saati geldiğinde ses servisi ağ yanıtı beklemez. Hazırlanan parça yoksa veya oynatılamazsa seçilen yerel yedek, o da açılamazsa gömülü ses çalar. Sonradan gelen indirme sesi değiştiremez. Kilit ekranı doğrulaması yalnızca gömülü sesi kullanır.

**iOS 26+** için AlarmKit sesi planlama sırasında belirtilir. Uygulama kapalıyken tam tetik anında ağ sorgusu yapacak Flutter kodunun çalışacağına güvenilemez. Sistem alarmına kullanıcının seçtiği parçadan hazırlanmış uyumlu yerel sesi ata. Tam parçanın biçimini, süresini ve döngü davranışını cihazda doğrulamadan vaat etme. Uygulama açıldığında rastgele müziğe geçiş sunulabilir. Bu davranış çevrimiçiyken otomatik rastgele çalma isteğinden farklıdır ve ürün kararı gerektirir. Sonradan bozulan ses için özel üçüncü yedek de garanti edilemez. Sistem davranışını dosya silme ve bozma testleriyle ölç.

## Rehberde değiştirilmesi gerekenler

| Bulgu | Öneri |
|---|---|
| Android AlarmRingingService, soundAsset değerini Flutter varlıklarından açıyor. Seçilen indirme buraya dosya yolu verilerek çalınamaz. | Kalıcı dosya ve akış destekleyen yerel oynatıcı kullan. Alarm sesi ile medya sesini ayrı test et. |
| Paket AlarmScheduler içinde setExactAndAllowWhileIdle kullanıyor. AlarmBootReceiver için ilk kilit açılmadan çalışan Direct Boot kurulumu yok. | Kullanıcı alarmı için setAlarmClock değerlendir. LOCKED_BOOT_COMPLETED, directBootAware bileşenler ve cihaz şifreli depoda asgari plan verisi kullan. İlk kilit açılmadan müzik erişilemiyorsa gömülü sesi çal. Normal açılışta çift planlamayı önle. |
| Google Play USE_EXACT_ALARM iznini temel işlevle sınırlar. Bu projenin ana işlevi müzik. | SCHEDULE_EXACT_ALARM ve canScheduleExactAlarms() kullan. İzin geri alınınca gelecek kesin alarmlar silinir. Yetki tekrar verildiğinde planı yeniden kur. Tam ekran yetkisini ayrı değerlendir. |
| MainActivity zaten AudioServiceActivity kullanıyor. Uyku zamanlayıcısı AppAudioService.pause() çağırıyor. | Mevcut sınıfı ve iOS arka plan sesini koru. Kilitte yalnız alarm kontrollerini göster. Uyku zamanlayıcısı, medya duraklatması ve önceki ses ayarları alarmı susturmasın. |
| AlarmKitIntegration sabit tarih kullanıyor. AssetResolver aynı adlı mevcut dosyayı tekrar kullanıyor. | Haftalık tekrar için AlarmKit relative/weekly kullan. Library/Sounds altındaki sürümlü dosyayı planla. Ana uygulamanın iOS 15 desteğini koru. |
| upcoming içinde günler boş ve onceAt eksikse tek seferlik alarm her güne ekleniyor. Günlük plan yenilenmezse örnekte iOS'ta 14, Android'de 30 tetikten sonra tükeniyor. | Tek seferlik kayıtta tarihi zorunlu tut. Android'de bir sonraki tekrarı tetikte yerel olarak kur. Saat ve bölge değişiminde yeniden hesapla. |
| reconcile yalnız saati karşılaştırıyor, eski planı önce siliyor ve ertelenenleri koşulsuz koruyor. | Yedek sürümü dahil tüm ayarları karşılaştır. Değişikliği doğrula, hata halinde eski planı geri yükle ve sonucu göster. Silinen alarmın ertelemesini de iptal et. |
| Geçmiş kayıtlar incelemeden önce silinebilir. triggered olayı sesin duyulduğunu kanıtlamaz. | Temizlik öncesi geçmişi kontrol et. Plan, tetik, ses başlangıcı, kaynak değişimi ve durdurmayı ayrı kaydet. Kanıt yetersizse sonucu belirsiz göster. |

## Yayın öncesi kabul testleri

Her satır gerçek cihazda release sürümüyle sınanmalı. Cihaz, işletim sistemi, izinler, beklenen saat, tetik saati, dışarıdan gözlenen ilk duyulur ses zamanı, kaynak ve sonuç kaydedilmeli. Önerilen ilk hedef desteklenen koşullarda en geç 5 saniyede duyulur ses. Bu bir test hedefidir, platform garantisi değildir.

- [ ] Yarım indirme, dolu disk, geçersiz ses, yetki reddi veya işletim sistemi planlama hatasında yeni alarm etkin görünmüyor. Düzenleme başarısızsa önceki alarm hâlâ çalışıyor.
- [ ] Hazırlık sırasında internet sonradan geldiğinde indirilen parça, indirme yarıda kaldığında veya hiç bağlantı kurulamadığında yedek çalıyor. İndirme tamamlandıktan sonra uçak moduna geçilirse hazır parça duyuluyor.
- [ ] Ekran kilitli, uygulama son uygulamalardan kaldırılmış, pil tasarrufu açık ve 8 saat beklemiş cihazda test tekrarlanıyor. Yeniden başlatma sonrası ilk kilit açılmadan ve açıldıktan sonra ayrı ölçülüyor.
- [ ] Sessiz mod, Rahatsız Etme, sıfır alarm sesi, Bluetooth, kulaklık, görüşme ve eşzamanlı uyku zamanlayıcısında ses çıkışı gözleniyor. Engellenen koşullar kullanıcıya bildiriliyor.
- [ ] Eyvallah, ertele, erteleme sırasında silme, çakışan alarm ve geç ağ yanıtı çift ses veya beklenmeyen tekrar üretmiyor.
- [ ] Alarm çalarken ana ekrana dönüp uygulama simgesinden veya son uygulamalardan tekrar girildiğinde alarm kontrolleri öne geliyor. Müzik baştan başlamıyor. Eyvallah veya başarılı erteleme sonrasında uygulama normal kullanılabiliyor.
- [ ] Tek seferlik, haftalık, yaz saati geçişi, bölge değişimi ve uygulamayı haftalarca açmama senaryolarında sonraki tarih doğrulanıyor.
- [ ] Android 12, 12L, 13 ve 14+ sürümlerinde Pixel, Samsung ve Xiaomi ile iOS 26+ gerçek cihazda sonuçlar kaydediliyor. Android zorla durdurma ve yetki iptali sonrası uygulama tekrar açıldığında durum kontrol ediliyor.

30 saniyelik deneme kurulumu kontrol eder. Gece testinin yerini tutmaz. Desteklenen durumda sessiz kalan veya kurulmadığı halde etkin gösterilen tek bir alarm bile yayın engeli sayılmalı.

## İncelenen kaynaklar

- [alarm_plus 0.2.0 kaynak arşivi](https://pub.dev/api/archives/alarm_plus-0.2.0.tar.gz)
- [Apple AlarmKit, haftalık tekrar ve özel ses](https://developer.apple.com/videos/play/wwdc2025/230/)
- [Android kesin zamanlama ve izin iptali](https://developer.android.com/develop/background-work/services/alarms/schedule)
- [Android Direct Boot](https://developer.android.com/privacy-and-security/direct-boot)
- [Google Play izin politikası](https://support.google.com/googleplay/android-developer/answer/9888170)
