import 'package:bizidealcennetine/screens/wake_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const channel = MethodChannel('atesi_ask/wake');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final url = Uri.parse('https://example.org/music.mp3');
  test('Boş ve başarısız indirmeler reddedilir', () async {
    for (final response in [
      http.Response('', 200),
      http.Response('error', 503)
    ]) {
      await expectLater(
          downloadWakeTrack(url, MockClient((_) async => response)),
          throwsFormatException);
    }
  });
  test('Dosya baytları korunur', () async {
    expect(
        await downloadWakeTrack(url,
            MockClient((_) async => http.Response.bytes([1, 2, 255], 200))),
        [1, 2, 255]);
  });
  tearDown(() =>
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  late Map<String, dynamic> state;
  late List<MethodCall> calls;
  setUp(() {
    state = {
      'hour': 7,
      'minute': 15,
      'days': <int>[],
      'volume': 85,
      'permission': '',
      'ready': false,
      'verified': false,
      'highPriority': true,
      'fullScreen': true,
      'active': false,
      'ios': false
    };
    calls = [];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (call.method == 'theme') return null;
      if (call.method == 'status') return state;
      calls.add(call);
      if (call.method == 'preview') return true;
      if (call.method == 'verify') state['checking'] = true;
      if (call.method == 'save') {
        state.addAll(Map<String, dynamic>.from(call.arguments as Map));
        state.addAll({'active': true, 'ready': true, 'setupComplete': true});
      }
      return null;
    });
  });
  Future<void> open(WidgetTester tester, {bool large = false}) async {
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data:
                MediaQueryData(textScaler: TextScaler.linear(large ? 1.7 : 1)),
            child: const WakeScreen())));
    await tester.pumpAndSettle();
  }

  testWidgets('Desteklenmeyen cihazda kurulum açılmaz', (tester) async {
    binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
    await open(tester);
    expect(find.textContaining('desteklenmiyor'), findsOneWidget);
    expect(find.textContaining('Android 12'), findsOneWidget);
  });
  for (final need in [
    'notifications',
    'appSettings',
    'exact',
    'fullScreen',
    'channel',
    'volume',
    'ios'
  ]) {
    testWidgets('Önce gereken tek izin gösterilir $need', (tester) async {
      if (need == 'fullScreen') {
        state['fullScreen'] = false;
      } else if (need == 'channel') {
        state['highPriority'] = false;
      } else {
        state['permission'] = need;
      }
      if (need == 'ios') state['ios'] = true;
      await open(tester);
      await tap(tester, 'Başla');
      expect(find.text('Telefon ayarları'), findsOneWidget);
      expect(find.text('Alarm kur'), findsNothing);
      expect(find.text('Denemeyi başlat'), findsNothing);
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(calls.single.arguments, need);
    });
  }
  testWidgets('Düşük alarm sesi uyarısı kullanıcıyı ses ayarlarına yönlendirir',
      (tester) async {
    state.addAll({'alarmLevel': 1, 'alarmMax': 7});
    await open(tester, large: true);
    await tap(tester, 'Başla');
    expect(find.textContaining('Alarm sesi 7 üzerinden 1'), findsOneWidget);
    await tap(tester, 'Ses ayarlarını aç');
    expect(calls.single.method, 'permission');
    expect(calls.single.arguments, 'volume');
  });
  testWidgets('Deneme süresi ve zaman aşımı mesajı 60 saniye gösterir',
      (tester) async {
    await open(tester);
    await tap(tester, 'Başla');
    await tap(tester, 'Denemeyi başlat');
    expect(find.textContaining('60 saniyeniz var'), findsOneWidget);
    state.addAll({'checking': false, 'checkFailure': 'timeout'});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.textContaining('60 saniye içinde'), findsOneWidget);
    expect(find.text('Tekrar dene'), findsOneWidget);
  });
  testWidgets('Deneme başarısız olursa saat seçimine geçilmez', (tester) async {
    await open(tester);
    await tap(tester, 'Başla');
    await tap(tester, 'Denemeyi başlat');
    expect(find.text('Şimdi telefonu kilitleyin'), findsOneWidget);
    state['checking'] = false;
    state['checkFailure'] = 'unlocked';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Tekrar deneyelim'), findsOneWidget);
    expect(find.textContaining('Telefon kilitlenmedi'), findsOneWidget);
    expect(find.text('Tekrar dene'), findsOneWidget);
    expect(find.text('Devam et'), findsNothing);
  });
  testWidgets('Kilit ekranı onayından sonra yedek seçilmeden devam edilmez',
      (tester) async {
    await open(tester);
    await tap(tester, 'Başla');
    await tap(tester, 'Denemeyi başlat');
    state.addAll({'checking': false, 'verified': true});
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tap(tester, 'Devam et');
    expect(find.text('Hangi günler?'), findsOneWidget);
    expect(find.text('Adım 1 / 5'), findsOneWidget);
    await tap(tester, 'Pazartesi');
    await tap(tester, 'Devam et');
    expect(find.text('Saat kaçta?'), findsOneWidget);
    expect(find.text('Adım 2 / 5'), findsOneWidget);
    await tap(tester, 'Devam et');
    expect(
        find.text('Alarm gelişi-güzel bir parçayla başlar.'), findsOneWidget);
    expect(find.textContaining('yedek parça hizmet verir.'), findsOneWidget);
    expect(find.text('Parça seç'), findsOneWidget);
    expect(find.text('Devam et'), findsNothing);
    await tap(tester, 'Geri');
    expect(find.text('Saat kaçta?'), findsOneWidget);
    await tap(tester, 'Geri');
    expect(
        tester
            .widget<CheckboxListTile>(
                find.widgetWithText(CheckboxListTile, 'Pazartesi'))
            .value,
        true);
  });
  for (final permission in ['appSettings', 'notifications', 'exact', '']) {
    testWidgets(
        'İzin veya doğrulama eksikse müzik denemesi engellenir $permission',
        (tester) async {
      state.addAll({
        'title': 'Yedek',
        'ready': true,
        'active': true,
        'permission': permission,
        'verified': permission.isNotEmpty
      });
      await open(tester, large: true);
      await tap(tester, 'Alarmı test et');
      expect(find.text('30 saniye sonra çaldır'), findsNothing);
      expect(find.text('Kilit ekranını dene'),
          permission.isEmpty ? findsOneWidget : findsNothing);
      expect(calls, isEmpty);
    });
  }
  testWidgets('Eyvallah alarmı durdurur', (tester) async {
    state['ringing'] = true;
    await open(tester);
    await tap(tester, 'Eyvallah');
    expect(calls.single.method, 'stop');
  });
  testWidgets('Denemeler yalnız alt menüde görünür', (tester) async {
    state.addAll(
        {'title': 'Yedek', 'ready': true, 'active': true, 'verified': true});
    await open(tester);
    expect(find.text('Kilit ekranını dene'), findsNothing);
    expect(find.text('30 saniye sonra çaldır'), findsNothing);
    await tap(tester, 'Alarmı test et');
    expect(find.text('Kilit ekranını dene'), findsOneWidget);
    await tap(tester, '30 saniye sonra çaldır');
    expect(calls.single.method, 'test');
    expect(find.text('Şimdi ekranı kilitleyin'), findsOneWidget);
    expect(find.text('Denemeye 30 saniye kaldı'), findsOneWidget);
    expect(find.textContaining('güç düğmesine'), findsOneWidget);
    expect(find.textContaining('kilidi açmadan Eyvallah'), findsOneWidget);
    expect(find.text('30 saniye sonra çaldır'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Denemeye 25 saniye kaldı'), findsOneWidget);
    await tester.pump(const Duration(seconds: 25));
    await tester.pumpAndSettle();
    expect(find.text('30 saniye sonra çaldır'), findsOneWidget);
  });
  for (final finish in ['leave', 'timeout', 'stop']) {
    testWidgets('Ön dinleme ses ayarını izler ve durur $finish',
        (tester) async {
      state.addAll(
          {'title': 'Yedek', 'ready': true, 'active': true, 'verified': true});
      await open(tester);
      await tap(tester, 'Alarmı düzenle');
      for (var i = 0; i < 3; i++) {
        await tap(tester, 'Devam et');
      }
      await tap(tester, 'Sesi dinle');
      expect(calls.single.method, 'preview');
      expect(calls.single.arguments['volume'], 85);
      await tap(tester, 'Azalt');
      expect(calls.last.method, 'previewVolume');
      expect(calls.last.arguments, 80);
      if (finish == 'leave') {
        await tap(tester, 'Devam et');
      } else if (finish == 'timeout') {
        await tester.pump(const Duration(seconds: 11));
      } else {
        await tap(tester, 'Dinlemeyi durdur');
      }
      expect(calls.last.method, 'stopPreview');
      expect(find.text('Dinlemeyi durdur'), findsNothing);
      expect(calls.any((call) => call.method == 'save'), isFalse);
    });
  }
  for (final entry in <String, List<int>>{
    'Bir kez': [],
    'Her gün': [1, 2, 3, 4, 5, 6, 7],
    'Pazartesi, Cuma': [5, 1],
  }.entries) {
    testWidgets('Saatin altında tekrar seçimi: ${entry.key}', (tester) async {
      final daily = entry.value.length == DateTime.daysPerWeek;
      final next = DateTime.now().add(const Duration(days: 1));
      state.addAll({
        'title': 'Yedek',
        'ready': true,
        'active': true,
        'verified': true,
        'days': entry.value,
        'nextAt': next.millisecondsSinceEpoch,
      });
      await open(tester);
      expect(find.text(entry.key), findsOneWidget);
      if (daily) {
        expect(find.textContaining('${next.day} '), findsNothing);
      } else {
        expect(find.textContaining('Sonraki alarm · ${next.day} '),
            findsOneWidget);
      }
      expect(find.text('Yedek parça'), findsOneWidget);
      await tap(tester, 'Alarmı düzenle');
      await tap(tester, 'Devam et');
      expect(tester.getTopLeft(find.text(entry.key)).dy,
          greaterThan(tester.getBottomLeft(find.text('07:15')).dy));
      expect(find.textContaining('İlk alarm · '),
          daily ? findsNothing : findsOneWidget);
      if (daily) {
        for (var i = 0; i < 3; i++) {
          await tap(tester, 'Devam et');
        }
        expect(find.text('Alarmı kontrol edin'), findsOneWidget);
        expect(find.text('Her gün'), findsOneWidget);
        expect(find.text('Bugün'), findsNothing);
        expect(find.text('Yarın'), findsNothing);
      }
    });
  }
  for (final ios in [false, true]) {
    testWidgets('Büyük yazıda düzenleme ve kayıt ios=$ios', (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      state.addAll({
        'title': 'Yedek',
        'ready': true,
        'active': true,
        'verified': true,
        'ios': ios
      });
      await open(tester, large: true);
      await tap(tester, 'Alarmı düzenle');
      expect(find.text('Hangi günler?'), findsOneWidget);
      await tap(tester, 'Pazartesi');
      await tap(tester, 'Devam et');
      expect(find.text('07:15'), findsOneWidget);
      await tap(tester, 'Devam et');
      await tap(tester, 'Devam et');
      if (!ios) await tap(tester, 'Devam et');
      expect(find.text('Alarmı kontrol edin'), findsOneWidget);
      expect(find.text('Önizleme 10 saniye sürer.'), findsOneWidget);
      await tap(tester, 'Önizleme');
      expect(calls.single.method, 'preview');
      expect(calls.single.arguments['volume'], 85);
      expect(find.text('Dinlemeyi durdur'), findsOneWidget);
      await tap(tester, 'Alarmı güncelle');
      expect(calls.map((c) => c.method), ['preview', 'stopPreview', 'save']);
      expect(calls.last.arguments['days'], [1]);
      expect(calls.last.arguments['title'], 'Yedek');
      expect(find.text('Alarmınız açık'), findsOneWidget);
    });
  }
}
