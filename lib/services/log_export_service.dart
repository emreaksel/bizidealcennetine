import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:bizidealcennetine/services/Degiskenler.dart';
import 'package:bizidealcennetine/services/audio/audio_service.dart';
import 'package:bizidealcennetine/services/log_service.dart';

class LogExportService {
  /// Sistem tanılama raporunu (cihaz, sistem, uygulama durumu ve tüm loglar)
  /// JSON dosyası olarak oluşturur ve sistem paylaşım menüsü üzerinden (WhatsApp, Telegram vb.) paylaşır.
  static Future<void> shareLogsAsJson(BuildContext context) async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    // Context ile ilgili verileri asenkron çağrılardan önce yakalıyoruz (iOS origin ve ekran ölçüleri)
    Rect? sharePositionOrigin;
    Map<String, dynamic> displayInfo = {};
    try {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        sharePositionOrigin = box.localToGlobal(Offset.zero) & box.size;
      }
      final media = MediaQuery.of(context);
      displayInfo = {
        'size': {
          'width': media.size.width,
          'height': media.size.height,
        },
        'devicePixelRatio': media.devicePixelRatio,
        'orientation': media.orientation.name,
        'platformBrightness': media.platformBrightness.name,
        'padding': {
          'top': media.padding.top,
          'bottom': media.padding.bottom,
          'left': media.padding.left,
          'right': media.padding.right,
        },
        'viewInsets': {
          'bottom': media.viewInsets.bottom,
        },
      };
    } catch (_) {}

    try {
      scaffoldMessenger.hideCurrentSnackBar();
      scaffoldMessenger.showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                    strokeWidth: 2, color: Colors.white),
              ),
              SizedBox(width: 12),
              Text('Tanılama verileri ve loglar hazırlanıyor...'),
            ],
          ),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );

      final report = await _generateFullReport(displayInfo);
      final jsonString = const JsonEncoder.withIndent('  ').convert(report);

      final tempDir = Directory.systemTemp;
      final timestampStr =
          DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final fileName = 'atesiask_debug_report_$timestampStr.json';
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsString(jsonString);

      final xFile =
          XFile(file.path, mimeType: 'application/json', name: fileName);

      await Share.shareXFiles(
        [xFile],
        text: 'Âteş-i Aşk Sistem & Hata Tanılama Raporu ($fileName)',
        subject: 'Âteş-i Aşk Sistem Logları',
        sharePositionOrigin: sharePositionOrigin,
      );

      LogService().info(
        "Sistem logları ve tanılama raporu dışa aktarıldı: $fileName",
        tag: "UI",
      );
    } catch (e) {
      LogService().error("Log paylaşımında hata: $e", tag: "UI");
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text('Loglar paylaşılırken bir hata oluştu: $e'),
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  static Future<Map<String, dynamic>> _generateFullReport(
      Map<String, dynamic> displayInfo) async {
    // 1. Paket & Versiyon Bilgileri
    Map<String, dynamic> appInfo = {};
    try {
      final pkg = await PackageInfo.fromPlatform();
      appInfo = {
        'appName': pkg.appName,
        'packageName': pkg.packageName,
        'version': pkg.version,
        'buildNumber': pkg.buildNumber,
        'buildSignature': pkg.buildSignature,
        'installerStore': pkg.installerStore,
      };
    } catch (e) {
      appInfo = {'error': e.toString()};
    }

    // 2. Kapsamlı Cihaz Bilgileri (Android & iOS & Web & Windows)
    Map<String, dynamic> deviceInfoMap = {};
    final deviceInfo = DeviceInfoPlugin();
    try {
      if (kIsWeb) {
        final web = await deviceInfo.webBrowserInfo;
        deviceInfoMap = {
          'platform': 'Web',
          'browserName': web.browserName.name,
          'appCodeName': web.appCodeName,
          'appName': web.appName,
          'appVersion': web.appVersion,
          'deviceMemory': web.deviceMemory,
          'language': web.language,
          'languages': web.languages,
          'webPlatform': web.platform,
          'product': web.product,
          'productSub': web.productSub,
          'userAgent': web.userAgent,
          'vendor': web.vendor,
          'vendorSub': web.vendorSub,
          'hardwareConcurrency': web.hardwareConcurrency,
          'maxTouchPoints': web.maxTouchPoints,
        };
      } else if (Platform.isAndroid) {
        final android = await deviceInfo.androidInfo;
        deviceInfoMap = {
          'platform': 'Android',
          'brand': android.brand,
          'manufacturer': android.manufacturer,
          'model': android.model,
          'device': android.device,
          'product': android.product,
          'hardware': android.hardware,
          'board': android.board,
          'display': android.display,
          'fingerprint': android.fingerprint,
          'host': android.host,
          'id': android.id,
          'type': android.type,
          'tags': android.tags,
          'bootloader': android.bootloader,
          'isPhysicalDevice': android.isPhysicalDevice,
          'supportedAbis': android.supportedAbis,
          'supported32BitAbis': android.supported32BitAbis,
          'supported64BitAbis': android.supported64BitAbis,
          'systemFeatures': android.systemFeatures,
          'version': {
            'baseOS': android.version.baseOS,
            'codename': android.version.codename,
            'incremental': android.version.incremental,
            'previewSdkInt': android.version.previewSdkInt,
            'release': android.version.release,
            'sdkInt': android.version.sdkInt,
            'securityPatch': android.version.securityPatch,
          },
        };
      } else if (Platform.isIOS) {
        final ios = await deviceInfo.iosInfo;
        deviceInfoMap = {
          'platform': 'iOS',
          'name': ios.name,
          'systemName': ios.systemName,
          'systemVersion': ios.systemVersion,
          'model': ios.model,
          'localizedModel': ios.localizedModel,
          'identifierForVendor': ios.identifierForVendor,
          'isPhysicalDevice': ios.isPhysicalDevice,
          'utsname': {
            'sysname': ios.utsname.sysname,
            'nodename': ios.utsname.nodename,
            'release': ios.utsname.release,
            'version': ios.utsname.version,
            'machine': ios.utsname.machine,
          },
        };
      } else if (Platform.isWindows) {
        final win = await deviceInfo.windowsInfo;
        deviceInfoMap = {
          'platform': 'Windows',
          'computerName': win.computerName,
          'numberOfCores': win.numberOfCores,
          'systemMemoryInMegabytes': win.systemMemoryInMegabytes,
          'userName': win.userName,
          'majorVersion': win.majorVersion,
          'minorVersion': win.minorVersion,
          'buildNumber': win.buildNumber,
          'platformId': win.platformId,
          'csdVersion': win.csdVersion,
          'servicePackMajor': win.servicePackMajor,
          'servicePackMinor': win.servicePackMinor,
          'releaseId': win.releaseId,
          'deviceId': win.deviceId,
        };
      }
    } catch (e) {
      deviceInfoMap = {'error': e.toString()};
    }

    // 3. Sistem & Çalışma Ortamı Bilgileri
    Map<String, dynamic> systemInfo = {};
    try {
      systemInfo = {
        'operatingSystem': Platform.operatingSystem,
        'operatingSystemVersion': Platform.operatingSystemVersion,
        'numberOfProcessors': Platform.numberOfProcessors,
        'localeName': Platform.localeName,
        'localHostname': Platform.localHostname,
        'timestampUtc': DateTime.now().toUtc().toIso8601String(),
        'timestampLocal': DateTime.now().toIso8601String(),
        'timeZoneName': DateTime.now().timeZoneName,
        'timeZoneOffsetMinutes': DateTime.now().timeZoneOffset.inMinutes,
      };
    } catch (e) {
      systemInfo = {'error': e.toString()};
    }

    // 4. Uygulama Durumu & Değişkenler
    Map<String, dynamic> appState = {};
    try {
      final currentTheme = Degiskenler.currentThemeNotifier.value;
      appState = {
        'theme': {
          'name': currentTheme.name,
          'backgroundColor':
              currentTheme.backgroundColor.toARGB32().toRadixString(16),
          'cardColor': currentTheme.cardColor.toARGB32().toRadixString(16),
          'accentColor': currentTheme.accentColor.toARGB32().toRadixString(16),
        },
        'audio': {
          'volume': AppAudioService.volumeNotifier.value,
        },
        'variables': {
          'parcaIndex': Degiskenler.parcaIndex,
          'hediyeninIndex': Degiskenler.hediyeninIndex,
          'liste_link': Degiskenler.liste_link,
          'liste_adi': Degiskenler.liste_adi,
          'songListLength': Degiskenler.songListNotifier.value.length,
          'myLikesLength': Degiskenler.myLikesNotifier.value.length,
          'currentEpigram': Degiskenler.currentEpigramNotifier.value,
          'hazirlaniyor': Degiskenler.hazirlaniyor,
          'listeYuklendi': Degiskenler.listeYuklendi,
          'showLogs': Degiskenler.showLogs,
        },
      };
    } catch (e) {
      appState = {'error': e.toString()};
    }

    // 5. Log Kayıtları & İstatistiksel Özet
    final allLogs = LogService().logsNotifier.value;
    final summary = {
      'totalLogs': allLogs.length,
      'infoCount': allLogs.where((l) => l.level == LogLevel.info).length,
      'warningCount': allLogs.where((l) => l.level == LogLevel.warning).length,
      'errorCount': allLogs.where((l) => l.level == LogLevel.error).length,
      'debugCount': allLogs.where((l) => l.level == LogLevel.debug).length,
    };

    final logsJson = allLogs.map((l) => l.toJson()).toList();

    return {
      'reportTitle': 'Âteş-i Aşk Sistem & Hata Tanılama Raporu',
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'app': appInfo,
      'device': deviceInfoMap,
      'system': systemInfo,
      if (displayInfo.isNotEmpty) 'display': displayInfo,
      'appState': appState,
      'logsSummary': summary,
      'logs': logsJson,
    };
  }
}
