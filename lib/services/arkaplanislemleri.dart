import 'dart:async';
import 'dart:io' show InternetAddress;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app_links/app_links.dart';
import 'package:bizidealcennetine/services/Degiskenler.dart';
import 'package:bizidealcennetine/services/HttpService.dart';
import 'package:bizidealcennetine/services/JsonHelper.dart';
import 'package:bizidealcennetine/yaveran/ui_support.dart';
import 'package:bizidealcennetine/services/audio/audio_service.dart'
    as app_audio;
import 'package:bizidealcennetine/services/MusicApiService.dart';
import 'package:bizidealcennetine/services/log_service.dart';
import 'package:http/http.dart' as http;

final appLinks = AppLinks();

// AppLink çift tetiklenmeyi engellemek için
String? _lastHandledLink;
DateTime? _lastHandleTime;

/// Cihazın genel internet çıkışını hızlıca (DNS lookup) teşhis eder
Future<bool> _hasGeneralInternetAccess() async {
  try {
    if (!kIsWeb) {
      final result = await InternetAddress.lookup('google.com')
          .timeout(const Duration(seconds: 3));
      if (result.isNotEmpty && result[0].rawAddress.isNotEmpty) {
        return true;
      }
    } else {
      final res = await http
          .get(Uri.parse('https://www.google.com'))
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 200;
    }
  } catch (_) {
    try {
      if (!kIsWeb) {
        final result = await InternetAddress.lookup('cloudflare.com')
            .timeout(const Duration(seconds: 3));
        if (result.isNotEmpty && result[0].rawAddress.isNotEmpty) {
          return true;
        }
      }
    } catch (_) {}
  }
  return false;
}

Future<void> arkaplanIslemleri() async {
  LogService().info("Arkaplan işlemleri başlıyor, link kontrolü bekleniyor...",
      tag: "Logic");

  // Burası 'complete()' komutu gelene kadar akışı durdurur (ama uygulamayı dondurmaz)
  await Degiskenler.linkKontrolCompleter.future;

  // ✅ Splash kapandığında loader'ın gözükmesi için bu notifier'ı aktif et
  app_audio.AppAudioService.playlistLoadingNotifier.value = true;

  try {
    LogService()
        .info("Link kontrolü tamamlandı, veriler çekiliyor...", tag: "Logic");
    Degiskenler.hazirlaniyor = true;

    await Degiskenler.loadTheme();

    try {
      LogService().info("Ses servisi başlatılıyor...", tag: "Logic");
      await app_audio.AppAudioService.init();
      await app_audio.AppAudioService.loadVolume();

      // SoLoud servisini başlatıyoruz
      //await SoLoudAudioService().init();
    } catch (e) {
      print("Error initializing AudioService: $e");
    }

    // Açılış varsayılan kaynak yollarını logla
    LogService().info(
      "Açılış varsayılan kaynak yolları: KaynakYolu=${Degiskenler.kaynakYolu} | MedyaYolu=${Degiskenler.medyaYolu} | Web=${Degiskenler.WEBSITE_URL}",
      tag: "Init",
    );

    // Tek bir istek ile tüm verileri alıyoruz
    try {
      final combinedData = await MusicApiService().fetchAtesiAskSub();

      final dynamic isaretlerRaw = combinedData["isaretler"];
      final Map<String, dynamic>? isaretler =
          (isaretlerRaw is Map<String, dynamic>)
              ? isaretlerRaw
              : (isaretlerRaw is Map ? Map<String, dynamic>.from(isaretlerRaw) : null);

      // ✅ Dinamik Kaynak Yolu (API kökünde veya isaretler içinde)
      String? rawKaynakYolu = combinedData["kaynakYolu"]?.toString() ??
          combinedData["kaynak_yolu"]?.toString() ??
          (isaretler != null
              ? (isaretler["kaynakYolu"]?.toString() ??
                  isaretler["kaynak_yolu"]?.toString())
              : null);

      if (rawKaynakYolu != null && rawKaynakYolu.trim().isNotEmpty) {
        String url = rawKaynakYolu.trim();
        if (!url.endsWith('/')) url += '/';
        Degiskenler.kaynakYolu = url;
        LogService().info("Kaynak yolu API üzerinden dinamik set edildi: $url", tag: "API");
      } else {
        LogService().info(
            "API yanıtında özel kaynak yolu belirtilmemiş, varsayılan HuggingFace yolu kullanılıyor: ${Degiskenler.kaynakYolu}",
            tag: "Init");
      }

      // ✅ Dinamik Medya Yolu (API kökünde veya isaretler içinde)
      String? rawMedyaYolu = combinedData["medyaYolu"]?.toString() ??
          combinedData["medya_yolu"]?.toString() ??
          (isaretler != null
              ? (isaretler["medyaYolu"]?.toString() ??
                  isaretler["medya_yolu"]?.toString())
              : null);

      if (rawMedyaYolu != null && rawMedyaYolu.trim().isNotEmpty) {
        String url = rawMedyaYolu.trim();
        if (!url.endsWith('/')) url += '/';
        Degiskenler.medyaYolu = url;
        LogService().info("Medya yolu API üzerinden dinamik set edildi: $url", tag: "API");
      } else {
        LogService().info(
            "API yanıtında özel medya yolu belirtilmemiş, varsayılan HuggingFace yolu kullanılıyor: ${Degiskenler.medyaYolu}",
            tag: "Init");
      }

      // ✅ Dinamik Dinleme Listesi (isaretler veya combinedData içinde)
      dynamic dinlemeListesiData = isaretler?["dinlemeListesi"] ??
          isaretler?["dinleme_listesi"] ??
          combinedData["dinlemeListesi"] ??
          combinedData["dinleme_listesi"];

      if (isaretler != null) {
        // 1. Menba İşlemleri
        if (isaretler.containsKey("menba") && isaretler["menba"] is Map) {
          LogService().info("Menba verisi API yanıtı içerisinden doğrudan işleniyor", tag: "API");
          await processMenbaData(
            Map<String, dynamic>.from(isaretler["menba"]),
            dinlemeListesiData: dinlemeListesiData,
          );
        } else {
          LogService().info("API menba verisi içermiyor, URL üzerinden çekiliyor: ${Degiskenler.kaynakYolu}menba.json", tag: "Init");
          await fetchData_jsonMenba("${Degiskenler.kaynakYolu}menba.json");
        }

        // 2. Fotoğraf İşlemleri
        if (isaretler.containsKey("resimler") &&
            isaretler["resimler"] is List &&
            (isaretler["resimler"] as List).isNotEmpty) {
          LogService().info("Resimler listesi API yanıtından doğrudan işleniyor (${(isaretler["resimler"] as List).length} resim)", tag: "API");
          processImagesData(isaretler["resimler"]);
        } else {
          LogService().info("API resim listesi içermiyor, URL üzerinden çekiliyor: ${Degiskenler.medyaYolu}medya/images.json", tag: "Init");
          fetchData_jsonFotograflar("${Degiskenler.medyaYolu}medya/images.json");
        }

        // 3. Söz İşlemleri
        if (isaretler.containsKey("sozler") &&
            isaretler["sozler"] is List &&
            (isaretler["sozler"] as List).isNotEmpty) {
          LogService().info("Sözler listesi API yanıtından doğrudan işleniyor (${(isaretler["sozler"] as List).length} söz)", tag: "API");
          processSozlerData(isaretler["sozler"]);
        } else {
          LogService().info("API söz listesi içermiyor, URL üzerinden çekiliyor: ${Degiskenler.medyaYolu}sozler.json", tag: "Init");
          fetchData_jsonSozler("${Degiskenler.medyaYolu}sozler.json");
        }
      } else {
        // Backend API boş döndüyse doğrudan Hugging Face veri setlerinden çek
        LogService().warn("API'den 'isaretler' verisi gelmedi. HuggingFace fallback kaynaklarına geçiliyor...", tag: "API");
        await fetchData_jsonMenba("${Degiskenler.kaynakYolu}menba.json");
        fetchData_jsonFotograflar("${Degiskenler.medyaYolu}medya/images.json");
        fetchData_jsonSozler("${Degiskenler.medyaYolu}sozler.json");
      }
    } catch (e) {
      LogService().error("Kombine veri çekme/işleme hatası ($e). HuggingFace fallback kaynaklarına geçiliyor...", tag: "Logic");
      print("Combined fetch error: $e");
      // Hata durumunda eski usul devam etsin (yedek plan)
      await fetchData_jsonMenba("${Degiskenler.kaynakYolu}menba.json");
      fetchData_jsonFotograflar("${Degiskenler.medyaYolu}medya/images.json");
      fetchData_jsonSozler("${Degiskenler.medyaYolu}sozler.json");
    }
  } finally {
    Degiskenler.hazirlaniyor = false;
    app_audio.AppAudioService.playlistLoadingNotifier.value = false;
    MusicApiService().syncInitialStatus();

    // ✅ Akıllı Teşhis: Yalnızca hiçbir kaynaktan (ne API ne de HF) çalma listesi yüklenemezse çalışır
    final degiskenler = Degiskenler();
    if (!Degiskenler.listeYuklendi && degiskenler.listDinle.isEmpty) {
      LogService().warn(
          "Hiçbir kaynaktan çalma listesi yüklenemedi. Bağlantı teşhisi yapılıyor...",
          tag: "Logic");

      final bool hasInternet = await _hasGeneralInternetAccess();
      if (!hasInternet) {
        // Cihazın genel internet bağlantısı yok (uçak modu, hücresel kapalı vb.)
        Degiskenler.currentNoticeNotifier.value =
            "Lütfen internet bağlantınızı kontrol edin.";
      } else {
        // Cihazın interneti var ama içerik sunucularına ulaşılamıyor
        Degiskenler.currentNoticeNotifier.value =
            "Sunucuya bağlanılamadı. Lütfen biraz sonra tekrar deneyin.";
      }
      Degiskenler.showDialogNotifier.value = true;
    } else {
      // Veriler başarıyla geldiyse eski kalıntı internet/sunucu uyarısını kapat
      if (Degiskenler.showDialogNotifier.value &&
          (Degiskenler.currentNoticeNotifier.value ==
                  "Lütfen internet bağlantınızı kontrol edin." ||
              Degiskenler.currentNoticeNotifier.value ==
                  "Sunucuya bağlanılamadı. Lütfen biraz sonra tekrar deneyin.")) {
        Degiskenler.showDialogNotifier.value = false;
      }
    }
  }
}

Future<void> processMenbaData(Map<String, dynamic> jsonData,
    {dynamic dinlemeListesiData}) async {
  int dinlemeListesiID = jsonData["aktifliste"]?["dinlemeListesiID"] ?? 1;
  List<dynamic> dinlemeListeleri = jsonData["dinlemeListeleri"] ?? [];
  bool listeYuklendi = false;

  for (var item in dinlemeListeleri) {
    int id = item["id"];
    String link = item["link"];
    String caption = item["caption"];
    if (id == dinlemeListesiID) {
      Degiskenler.liste_adi = caption;
      Degiskenler.liste_link = link;

      List<dynamic>? gelenSesler;
      if (dinlemeListesiData != null) {
        if (dinlemeListesiData is Map &&
            dinlemeListesiData.containsKey("sesler") &&
            dinlemeListesiData["sesler"] is List) {
          gelenSesler = dinlemeListesiData["sesler"];
        } else if (dinlemeListesiData is List) {
          gelenSesler = dinlemeListesiData;
        }
      }

      if (gelenSesler != null && gelenSesler.isNotEmpty) {
        LogService().info(
            "Dinleme listesi API yanıtından doğrudan yüklendi (${gelenSesler.length} parça)",
            tag: "API");
        bool playNow = false;
        if (Degiskenler.bekleyenHediyeLink != null ||
            Degiskenler.bekleyenHediyeId != null) {
          playNow = true;
          LogService().info(
            "Hediye link bekleniyor, liste playNow=true ile yüklenecek",
            tag: "Logic",
          );
        }
        await setPlaylist(gelenSesler, playNow: playNow);
        listeYuklendi = true;
      } else {
        await fetchData_jsonDinlemeListesi(
            "${Degiskenler.kaynakYolu}$link.json", link,
            playNow: false);
        listeYuklendi = true;
      }
    }
  }

  // Eğer dinlemeListeleri içinde eşleşen bulunamadıysa ama dinlemeListesiData geldiyse:
  if (!listeYuklendi && dinlemeListesiData != null) {
    List<dynamic>? gelenSesler;
    if (dinlemeListesiData is Map &&
        dinlemeListesiData.containsKey("sesler") &&
        dinlemeListesiData["sesler"] is List) {
      gelenSesler = dinlemeListesiData["sesler"];
    } else if (dinlemeListesiData is List) {
      gelenSesler = dinlemeListesiData;
    }
    if (gelenSesler != null && gelenSesler.isNotEmpty) {
      LogService().info(
          "Dinleme listesi API yanıtından doğrudan yüklendi (aktif ID eşleşmesi olmadan, ${gelenSesler.length} parça)",
          tag: "API");
      bool playNow = (Degiskenler.bekleyenHediyeLink != null ||
          Degiskenler.bekleyenHediyeId != null);
      await setPlaylist(gelenSesler, playNow: playNow);
    }
  }

  if (jsonData.containsKey("bildirim") && jsonData["bildirim"] is Map) {
    Map<String, dynamic> bildirim =
        Map<String, dynamic>.from(jsonData["bildirim"]);
    bildirimKontrol(bildirim);
  }

  final degiskenler = Degiskenler();
  degiskenler.versionMenba = jsonData["versiyon"] ?? 0;
  Degiskenler.dinlemeListeleriNotifier.value = dinlemeListeleri;
}

void processImagesData(List<dynamic> fotograflarListesi) {
  if (fotograflarListesi.isNotEmpty) {
    final degiskenler = Degiskenler();
    degiskenler.listFotograflar = fotograflarListesi;
    UI_support.changeImage();
  }
}

void processSozlerData(List<dynamic> sozlerListesi) {
  if (sozlerListesi.isNotEmpty) {
    final degiskenler = Degiskenler();
    degiskenler.listSozler = sozlerListesi;
    UI_support.changeEpigram();
  }
}

Future<void> setPlaylist(data, {bool playNow = true}) async {
  print("setPlaylist called with ${data.length} items");

  // Veri dönüşümünü (tersine çevirme + filtreleme) izolatta yap — main thread serbest kalır
  final List<dynamic> reversedData =
      await compute(_preparePlaylistData, List<dynamic>.from(data));

  final degiskenler = Degiskenler();
  degiskenler.listDinle = reversedData;
  Degiskenler.songListNotifier.value = reversedData;

  try {
    await app_audio.AppAudioService.setMainList(reversedData, playNow: playNow);
    LogService()
        .info("Playlist set edildi ${reversedData.length} parça", tag: "Logic");
  } catch (e) {
    LogService().error("Playlist set edilirken hata: $e", tag: "Logic");
  }
}

/// Compute izolat'ında çalışır — tersine çevirir ve URL'siz öğeleri filtreler.
/// Top-level (veya static) olmak zorunda.
List<dynamic> _preparePlaylistData(List<dynamic> data) {
  return data.reversed.where((item) {
    final url = item['url'];
    return url != null && (url as String).isNotEmpty;
  }).toList();
}

Future<void> initUniLinks(Function(String) handleLinkCallback) async {
  try {
    // iOS için senin eklediğin o kritik bekleme
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await Future.delayed(const Duration(milliseconds: 500));
    }

    // 1. Önce yeni gelen linkleri dinlemeye başla ki hiçbir intent kaybolmasın (özellikle onNewIntent ile gelenler)
    appLinks.uriLinkStream.listen((Uri? uri) {
      if (uri != null) {
        LogService().info("Yeni link alındı (Stream): $uri", tag: "Link");
        handleLinkCallback(uri.toString());
      }
    });

    // 2. Ardından başlangıç/en son linki kontrol et.
    // getLatestLink kullanıyoruz çünkü Android'de uygulama Recents'ten başlatıldığında
    // getInitialLink eski (cached) intent'i getirebiliyor.
    final latestLink =
        await appLinks.getLatestLink() ?? await appLinks.getInitialLink();
    LogService().info("Açılış (En son) linki kontrol ediliyor: $latestLink",
        tag: "Link");

    if (latestLink != null) {
      handleLinkCallback(latestLink.toString());
    }
  } catch (e) {
    LogService().error("Link yakalama hatası: $e", tag: "Link");
  } finally {
    // 🚩 İŞTE BURASI KRİTİK:
    // Link gelse de gelmese de, hata olsa da olmasa da
    // "Link kontrol aşaması bitti" diyoruz.
    if (!Degiskenler.linkKontrolCompleter.isCompleted) {
      Degiskenler.linkKontrolCompleter.complete();
    }
  }
}

void handleLink(String? link) {
  if (link != null) {
    LogService().info("Link işleme başladı: $link", tag: "Link");

    // Çift tetiklenme kontrolü (2 saniye içinde aynı link gelirse reddet)
    final now = DateTime.now();
    if (_lastHandledLink == link &&
        _lastHandleTime != null &&
        now.difference(_lastHandleTime!) < const Duration(seconds: 2)) {
      LogService().warn(
          "Aynı link kısa süre içinde tekrar geldi, yoksayılıyor: $link",
          tag: "Link");
      return;
    }
    _lastHandledLink = link;
    _lastHandleTime = now;

    link =
        link.toString().replaceAll(RegExp(r"\s+"), "").replaceAll("&amp;", "&");
    LogService().debug("Link normalize edildi: $link", tag: "Link");

    if (link.contains('https://benolanben.com/dinle/')) {
      LogService().info("Hediye (Applink) parça tespit edildi", tag: "Link");
      var hediye = link.replaceAll('https://benolanben.com/dinle/', '');
      var parts = hediye.split('&');

      if (parts.length >= 2) {
        var linkPart = parts[0].trim();
        // Bug 2 Düzeltmesi: Takip ve query parametrelerini (?utm_source, ?fbclid, # vs.) temizle
        var idPart = parts[1].split(RegExp(r'[?/#]'))[0].trim();
        LogService().info(
            "Hediye detayları: linkPart=$linkPart, idPart=$idPart",
            tag: "Link");

        if (linkPart.isNotEmpty && idPart.isNotEmpty) {
          if (Degiskenler.listeYuklendi) {
            LogService().info("Liste yüklü, doğrudan oynatılıyor", tag: "Link");
            app_audio.AppAudioService.playGiftTrack(linkPart, idPart);
          } else {
            LogService().info(
                "Liste henüz yüklenmedi, hediye sıraya alındı ve sistem uyandırılıyor",
                tag: "Link");
            Degiskenler.bekleyenHediyeLink = linkPart;
            Degiskenler.bekleyenHediyeId = idPart;

            // Sistem durdurulmuşsa (liste yüklü değilse) tekrar uyandır
            Degiskenler.showSplashNotifier.value = true;
          }
        } else {
          LogService().error(
              "Hediye linki veya ID boş: linkPart='$linkPart', idPart='$idPart'",
              tag: "Link");
        }
      } else {
        LogService().error(
            "Hediye linki ayrıştırılamadı (parts.length < 2): $link",
            tag: "Link");
      }
    } else {
      LogService().info("Bildirim/Duyuru linki tespit edildi", tag: "Link");
      Degiskenler.currentNoticeNotifier.value = link;
      Degiskenler.showDialogNotifier.value = true;
    }
  } else {
    LogService().warn("handleLink null link ile çağrıldı", tag: "Link");
  }
}

Future<void> fetchData_jsonDinlemeListesi(String url, String link,
    {bool playNow = true}) async {
  try {
    LogService().info("Dinleme listesi indiriliyor ($link): $url", tag: "Download");
    final Map<String, dynamic> jsonData = await compute(getirJsonData, url);
    List<dynamic> listDinle = jsonData["sesler"];
    if (Degiskenler.bekleyenHediyeLink != null ||
        Degiskenler.bekleyenHediyeId != null) {
      playNow = true;
      LogService().info(
        "Hediye link bekleniyor, json dinleme listesi playNow=true ile yüklenecek",
        tag: "Logic",
      );
    }
    await setPlaylist(listDinle, playNow: playNow);
    LogService().info("Dinleme listesi başarıyla yüklendi (${listDinle.length} ses)", tag: "Download");
  } catch (error) {
    LogService().error("Dinleme listesi indirme hatası ($url): $error", tag: "Download");
    print("Hata oluştu: $error");
    // Hata durumunda loader'ı kapat ki UI asılı kalmasın
    app_audio.AppAudioService.playlistLoadingNotifier.value = false;
  }
}

Future<void> fetchData_jsonFotograflar(String url) async {
  try {
    LogService().info("Fotoğraflar listesi indiriliyor: $url", tag: "Download");
    final Future<Map<String, dynamic>> jsonData = compute(getirJsonData, url);

    jsonData.then((jsonDataMap) {
      if (jsonDataMap.containsKey("isaretler")) {
        final List<dynamic> fotograflarListesi = jsonDataMap["isaretler"];
        if (fotograflarListesi.isNotEmpty) {
          final degiskenler = Degiskenler();
          degiskenler.listFotograflar = fotograflarListesi;
          UI_support.changeImage();
          LogService().info("Fotoğraflar listesi başarıyla yüklendi (${fotograflarListesi.length} görsel)", tag: "Download");
        } else {
          LogService().warn("Fotoğraf listesi boş döndü: $url", tag: "Download");
          print("fotograf listesi boş.");
        }
      }
    });
  } catch (error) {
    LogService().error("Fotoğraf listesi indirme hatası ($url): $error", tag: "Download");
    print("Hata oluştu: $error");
  }
}

Future<void> fetchData_jsonMenba(String url) async {
  try {
    LogService().info("Menba verisi indiriliyor: $url", tag: "Download");
    final Map<String, dynamic> jsonData = await compute(getirJsonData, url);
    int dinlemeListesiID = jsonData["aktifliste"]["dinlemeListesiID"];
    List<dynamic> dinlemeListeleri = jsonData["dinlemeListeleri"];
    for (var item in dinlemeListeleri) {
      int id = item["id"];
      String link = item["link"];
      String caption = item["caption"];
      if (id == dinlemeListesiID) {
        Degiskenler.liste_adi = caption;
        Degiskenler.liste_link = link;
        await fetchData_jsonDinlemeListesi(
            "${Degiskenler.kaynakYolu}$link.json", link,
            playNow: false);
      }
    }

    Map<String, dynamic> bildirim = jsonData["bildirim"];
    bildirimKontrol(bildirim);

    final degiskenler = Degiskenler();
    degiskenler.versionMenba = jsonData["versiyon"];
    Degiskenler.dinlemeListeleriNotifier.value = dinlemeListeleri;
    LogService().info("Menba verisi başarıyla yüklendi (v${jsonData["versiyon"]})", tag: "Download");
  } catch (error) {
    LogService().error("Menba verisi indirme hatası ($url): $error", tag: "Download");
    print("Hata oluştu: $error");
  }
}

Future<void> fetchData_jsonSozler(String url) async {
  try {
    LogService().info("Sözler listesi indiriliyor: $url", tag: "Download");
    Map<String, dynamic> jsonData = await compute(getirJsonData, url);
    if (jsonData.isEmpty || jsonData["sozler"] == null || jsonData["sozler"] == false) {
      // Fallback 1: Hugging Face raw yolundan dene
      LogService().warn("Birincil sözler listesi boş/hatalı. Fallback 1 (HF raw) deneniyor...", tag: "Download");
      jsonData = await compute(
          getirJsonData, "https://huggingface.co/datasets/benolanben/posts/raw/main/sozler.json");
    }
    if (jsonData.isEmpty || jsonData["sozler"] == null || jsonData["sozler"] == false) {
      // Fallback 2: GitHub kaynak yolundan dene
      LogService().warn("Fallback 1 sözler listesi boş/hatalı. Fallback 2 (GitHub) deneniyor...", tag: "Download");
      jsonData = await compute(
          getirJsonData, "https://raw.githubusercontent.com/benolanben/atesiask/main/kaynak/sozler.json");
    }

    if (jsonData["sozler"] == null || jsonData["sozler"] == false) {
      LogService().error("Tüm kaynaklardan söz listesi çekilemedi!", tag: "Download");
      return;
    }

    if (jsonData.containsKey("sozler")) {
      final List<dynamic> sozlerListesi = jsonData["sozler"];
      if (sozlerListesi.isNotEmpty) {
        final degiskenler = Degiskenler();
        degiskenler.listSozler = sozlerListesi;
        UI_support.changeEpigram();
        LogService().info("Sözler listesi başarıyla yüklendi (${sozlerListesi.length} vecize)", tag: "Download");
      } else {
        print("Söz listesi boş.");
      }
    } else {
      print("Verilerde 'sozler' anahtarı bulunamadı.");
    }
  } catch (error) {
    LogService().error("Sözler listesi indirme hatası ($url): $error", tag: "Download");
    print("Hata oluştu: $error");
  }
}

Future<Map<String, dynamic>> getirJsonData(String yol) async {
  final HttpService _httpService = HttpService();
  print("getirJsonData $yol");

  try {
    final jsonStr = await _httpService.fetchData(yol);
    final jsonDataList = JsonHelper.parseJson(jsonStr);
    return jsonDataList;
  } catch (error) {
    print('Veri çekilirken bir hata oluştu: $error');
    return {};
  }
}

void bildirimKontrol(Map<String, dynamic> bildirim) async {
  try {
    // 1. Platform Kontrolü
    final String targetPlatformStr =
        (bildirim["platform"] ?? "all").toString().toLowerCase();
    if (targetPlatformStr != "all") {
      if (defaultTargetPlatform == TargetPlatform.iOS &&
          targetPlatformStr != "ios") return;
      if (defaultTargetPlatform == TargetPlatform.android &&
          targetPlatformStr != "android") return;
    }

    // 2. Zaman Aralığı Kontrolü (ISO 8601 Formatı)
    String? baslangicStr = bildirim["baslangic"];
    String? bitisStr = bildirim["bitis"];
    if (baslangicStr == null || bitisStr == null) return;

    DateTime baslangic = DateTime.parse(baslangicStr);
    DateTime bitis = DateTime.parse(bitisStr);

    // Türkiye saati (UTC+3) kontrolü
    DateTime suAn = DateTime.now().toUtc().add(const Duration(hours: 3));

    if (suAn.isAfter(baslangic) && suAn.isBefore(bitis)) {
      final String gosterim = bildirim["gosterim"] ?? "H";
      final String metin = bildirim["metin"] ?? "";

      if (metin.isEmpty) return;

      if (gosterim == "T") {
        // "T" (Tek seferlik): Daha önce gösterilip onaylanmış mı?
        SharedPreferences prefs = await SharedPreferences.getInstance();
        String? kaydedilenMetin = prefs.getString('bildirim');

        if (kaydedilenMetin != metin) {
          Degiskenler.currentNoticeNotifier.value = metin;
          Degiskenler.showDialogNotifier.value = true;
        }
      } else {
        // "H" (Her açılışta): Her zaman göster
        Degiskenler.currentNoticeNotifier.value = metin;
        Degiskenler.showDialogNotifier.value = true;
      }
    }
  } catch (e) {
    // Tarih formatı hatalıysa veya veri eksikse hatayı logla ancak uygulamayı çökertme
    LogService().error("Bildirim kontrol hatası: $e", tag: "Logic");
  }
}
