import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../services/Degiskenler.dart';
import '../yaveran/app_theme.dart';

enum _Page { home, setup, tests, days, time, music, volume, review }

Future<Uint8List> downloadWakeTrack(Uri url, http.Client client) async {
  final response = await client.send(http.Request('GET', url));
  const limit = 48 * 1024 * 1024;
  if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
    throw const FormatException();
  }
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response.stream) {
    if (chunk.length + bytes.length > limit) throw const FormatException();
    bytes.add(chunk);
  }
  if (bytes.isEmpty ||
      (response.contentLength != null &&
          bytes.length != response.contentLength)) {
    throw const FormatException();
  }
  return bytes.takeBytes();
}

class WakeScreen extends StatefulWidget {
  const WakeScreen({super.key});
  static Future<void> syncTheme(AppTheme t) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _WakeScreenState.channel.invokeMethod<void>('theme', {
        'background': t.backgroundColor.toARGB32(),
        'card': t.cardColor.toARGB32(),
        'text': t.textColor.toARGB32(),
        'accent': t.accentColor.toARGB32(),
      });
    } on MissingPluginException {
      // Native alarm controls are Android-only.
    } on PlatformException {
      // The system alarm remains available with the default colors.
    }
  }

  @override
  State<WakeScreen> createState() => _WakeScreenState();
}

class _WakeScreenState extends State<WakeScreen> with WidgetsBindingObserver {
  static const channel = MethodChannel('atesi_ask/wake');
  static const labels = [
    'Pazartesi',
    'Salı',
    'Çarşamba',
    'Perşembe',
    'Cuma',
    'Cumartesi',
    'Pazar'
  ];
  static const months = [
    'Ocak',
    'Şubat',
    'Mart',
    'Nisan',
    'Mayıs',
    'Haziran',
    'Temmuz',
    'Ağustos',
    'Eylül',
    'Ekim',
    'Kasım',
    'Aralık'
  ];
  static const permissions = {
    'appSettings': 'Kilit ekranı iznini aç',
    'fullScreen': 'Tam ekran iznini aç',
    'notifications': 'Bildirimlere izin ver',
    'channel': 'Alarm bildirimlerini aç',
    'exact': 'Alarmlar ve hatırlatıcılar iznini ver',
    'volume': 'Telefonun alarm sesini aç',
    'ios': 'AlarmKit iznini ver',
  };
  Map<String, dynamic>? status;
  bool loading = true, busy = false;
  bool attempted = false;
  String? error;
  String? selectedUrl, title;
  TimeOfDay time = const TimeOfDay(hour: 7, minute: 0);
  Set<int> days = {};
  double volume = 85;
  Timer? timer;
  Timer? previewTimer;
  Timer? testTimer;
  int testSeconds = 0;
  int? testAt;

  void updateTestCountdown(int target) {
    if (target == testAt) return;
    testTimer?.cancel();
    testAt = target;
    final left = target - DateTime.now().millisecondsSinceEpoch;
    testSeconds = (left / 1000).ceil().clamp(0, 30);
    if (testSeconds == 0) return;
    final initial = testSeconds;
    testTimer = Timer.periodic(const Duration(seconds: 1), (tick) {
      setState(() {
        testSeconds = (initial - tick.tick).clamp(0, initial);
      });
      if (testSeconds == 0) {
        tick.cancel();
        unawaited(refresh());
      }
    });
  }

  bool preparing = false, playing = false;
  int previewId = 0;
  String? previewError;
  http.Client? previewClient;

  void stopPreview() {
    if (!preparing && !playing) return;
    previewId++;
    previewClient?.close();
    previewClient = null;
    previewTimer?.cancel();
    preparing = playing = false;
    unawaited(channel.invokeMethod<void>('stopPreview'));
  }

  Future<void> togglePreview() async {
    if (preparing || playing) {
      setState(stopPreview);
      return;
    }
    final id = ++previewId;
    setState(() {
      preparing = true;
      previewError = null;
    });
    try {
      Uint8List? bytes;
      if (ios && selectedUrl != null) {
        final client = previewClient = http.Client();
        try {
          bytes = await downloadWakeTrack(Uri.parse(selectedUrl!), client)
              .timeout(const Duration(seconds: 30));
        } finally {
          client.close();
          if (previewClient == client) previewClient = null;
        }
        if (!mounted || id != previewId) return;
      }
      final started = await channel.invokeMethod<bool>('preview', {
        'volume': volume.round(),
        'url': selectedUrl,
        if (bytes != null) 'bytes': bytes,
      });
      if (!mounted || id != previewId) return;
      setState(() {
        preparing = false;
        playing = started == true;
      });
      if (playing) {
        previewTimer = Timer(const Duration(seconds: 10), () {
          if (mounted && id == previewId) setState(stopPreview);
        });
      }
    } catch (e) {
      if (!mounted || id != previewId) return;
      setState(() {
        preparing = false;
        previewError = (e is PlatformException ? e.message : null) ??
            'Parça çalınamadı. Tekrar deneyin.';
      });
    }
  }

  void changeVolume(double value) {
    setState(() => volume = value.clamp(20.0, 100.0).toDouble());
    if (preparing || playing) {
      unawaited(channel.invokeMethod<void>('previewVolume', volume.round()));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(WakeScreen.syncTheme(Degiskenler.currentThemeNotifier.value));
    refresh(reset: true);
    timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!busy &&
          mounted &&
          status != null &&
          status!['ios'] != true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        refresh();
      }
    });
  }

  @override
  void dispose() {
    stopPreview();
    timer?.cancel();
    testTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && (playing || preparing)) {
      setState(stopPreview);
    }
    if (state == AppLifecycleState.resumed && !busy) refresh();
  }

  Future<void> refresh({bool reset = false}) async {
    try {
      final data = await channel.invokeMapMethod<String, dynamic>('status');
      if (!mounted) return;
      status = data;
      if (data?['testAt'] is int) updateTestCountdown(data!['testAt'] as int);
      if (data?['ringing'] == true) stopPreview();
      if (data != null && (reset || loading)) {
        title = data['ready'] == true ? data['title'] : null;
        selectedUrl = null;
        time = TimeOfDay(hour: data['hour'], minute: data['minute']);
        days = Set<int>.from(data['days']);
        volume = (data['volume'] as int).toDouble();
      }
      if (reset) error = null;
    } on MissingPluginException {
      status = null;
    } catch (_) {
      error = 'Alarm durumu okunamadı.';
    }
    if (mounted) {
      setState(() {
        loading = false;
      });
    }
  }

  List<Map> get tracks =>
      Degiskenler.songListNotifier.value.whereType<Map>().where((s) {
        final uri = Uri.tryParse(s['url'].toString());
        return uri != null &&
            uri.host.isNotEmpty &&
            ['http', 'https'].contains(uri.scheme);
      }).toList();

  Future<void> pick(BuildContext context) async {
    final list = tracks;
    var filtered = list;
    final track = await showModalBottomSheet<Map>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => StatefulBuilder(
            builder: (context, update) => Padding(
                padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(context).bottom),
                child: FractionallySizedBox(
                    heightFactor: 0.8,
                    child: Column(children: [
                      Padding(
                          padding: const EdgeInsets.all(16),
                          child: TextField(
                              decoration: const InputDecoration(
                                  prefixIcon: Icon(Icons.search),
                                  hintText: 'Yedek parça ara'),
                              onChanged: (q) => update(() => filtered = list
                                  .where((s) =>
                                      "${s['parca_adi']} ${s['seslendiren']}"
                                          .toLowerCase()
                                          .contains(q.toLowerCase()))
                                  .toList()))),
                      if (filtered.isEmpty)
                        Text(list.isEmpty
                            ? 'Önce bir müzik listesi yükleyin.'
                            : 'Bu aramayla parça bulunamadı.'),
                      Expanded(
                          child: ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (context, i) => ListTile(
                                  title:
                                      Text(filtered[i]['parca_adi'] ?? 'Parça'),
                                  subtitle:
                                      Text(filtered[i]['seslendiren'] ?? ''),
                                  onTap: () =>
                                      Navigator.pop(context, filtered[i])))),
                    ])))));
    if (track != null && mounted) {
      setState(() {
        selectedUrl = track['url'];
        title = track['parca_adi'] ?? 'Parça';
      });
    }
  }

  Future<void> action(String name) async {
    if (busy) return;
    stopPreview();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      Object? args;
      if (name == 'permission') args = status!['permission'];
      final settings = const {'fullScreen', 'appSettings', 'channel', 'volume'}
          .contains(name);
      if (settings) args = name;
      if (name == 'save') {
        Uint8List? bytes;
        if (selectedUrl != null) {
          final client = http.Client();
          try {
            bytes = await downloadWakeTrack(Uri.parse(selectedUrl!), client)
                .timeout(const Duration(minutes: 2));
          } finally {
            client.close();
          }
        }
        args = {
          'hour': time.hour,
          'minute': time.minute,
          'days': days.toList(),
          'volume': volume.round(),
          'title': title,
          'bytes': bytes,
          'urls': tracks.map((s) => s['url'] as String).toSet().toList()
        };
      }
      await channel.invokeMethod<void>(settings ? 'permission' : name, args);
      if (name == 'test' && mounted) {
        updateTestCountdown(DateTime.now().millisecondsSinceEpoch + 30000);
      }
      if (name == 'verify') attempted = true;
      if (name == 'save' || name == 'cancel') attempted = false;
      await refresh(reset: name == 'save' || name == 'cancel');
      if (!mounted) return;
      if (name == 'save' || name == 'cancel') go(_Page.home);
      if (name == 'save' && status?['active'] == true) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Alarm kuruldu.')));
      }
    } on PlatformException catch (e) {
      if (e.code == 'permission') await refresh();
      error = e.message ?? 'İşlem tamamlanamadı.';
    } catch (_) {
      error =
          'Yedek parça indirilemedi. Bağlantıyı kontrol edin veya daha küçük bir parça seçin (en fazla 48 MB).';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool get ios => status?['ios'] == true;
  bool get hasAlarm => status?['title'] != null;
  bool get configured => hasAlarm || status?['setupComplete'] == true;
  bool get confirmed => ios || status?['verified'] == true;
  bool get checking => status?['checking'] == true;
  String? get missing {
    final permission = status?['permission'] as String?;
    if (permission != null && permission.isNotEmpty) return permission;
    if (!ios && status?['fullScreen'] != true) return 'fullScreen';
    if (!ios && status?['highPriority'] != true) return 'channel';
    return null;
  }

  _Page page = _Page.home;
  _Page afterSetup = _Page.days;
  bool returningToTests = false;
  bool get editing => page.index >= _Page.days.index;

  void go(_Page next) {
    stopPreview();
    previewError = null;
    setState(() {
      page = next;
      error = null;
    });
  }

  void startSetup(_Page destination) {
    afterSetup = destination;
    returningToTests = false;
    attempted = false;
    go(missing == null && confirmed ? destination : _Page.setup);
  }

  void edit() {
    final s = status!;
    title = s['ready'] == true ? s['title'] : null;
    selectedUrl = null;
    time = TimeOfDay(hour: s['hour'], minute: s['minute']);
    days = Set<int>.from(s['days']);
    volume = (s['volume'] as int).toDouble();
    startSetup(_Page.days);
  }

  void back() {
    switch (page) {
      case _Page.home:
        Navigator.of(context).pop();
        return;
      case _Page.setup:
        go(returningToTests ? _Page.tests : _Page.home);
        return;
      case _Page.review:
        go(ios ? _Page.music : _Page.volume);
        return;
      case _Page.tests:
      case _Page.days:
        go(_Page.home);
        return;
      default:
        go(_Page.values[page.index - 1]);
    }
  }

  String clock(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  String repeatLabel(Set<int> values) {
    if (values.isEmpty) return 'Bir kez';
    if (values.length == 7) return 'Her gün';
    if (values.length == 5 && !values.contains(6) && !values.contains(7)) {
      return 'Hafta içi';
    }
    return (values.toList()..sort()).map((d) => labels[d - 1]).join(', ');
  }

  String nextDate() {
    final now = DateTime.now();
    for (var i = 0; i <= 7; i++) {
      final when =
          DateTime(now.year, now.month, now.day + i, time.hour, time.minute);
      if (when.isAfter(now) && (days.isEmpty || days.contains(when.weekday))) {
        if (i == 0) return 'Bugün';
        if (i == 1) return 'Yarın';
        return '${when.day} ${months[when.month - 1]} ${labels[when.weekday - 1]}';
      }
    }
    return '';
  }

  Future<void> remove(BuildContext context) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Alarm silinsin mi?'),
                content: const Text('Bu alarm ve tekrarları silinecek.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Vazgeç')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Sil')),
                ]));
    if (ok == true && mounted) await action('cancel');
  }

  Widget button(String text, VoidCallback? tap, {bool secondary = false}) {
    final label = Text(text, textAlign: TextAlign.center);
    return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: secondary
            ? OutlinedButton(onPressed: tap, child: label)
            : FilledButton(onPressed: tap, child: label));
  }

  Widget note(String text) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Text(text, style: const TextStyle(fontSize: 17, height: 1.45)));

  Widget instruction(String text, {int? step}) {
    final accent = Degiskenler.currentThemeNotifier.value.accentColor;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (step == null)
          Container(
              width: 4,
              height: 23,
              decoration: BoxDecoration(
                  color: accent, borderRadius: BorderRadius.circular(4)))
        else
          Container(
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              child: Text('$step',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: accent.computeLuminance() > 0.179
                          ? Colors.black
                          : Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.bold))),
        const SizedBox(width: 12),
        Expanded(
            child:
                Text(text, style: const TextStyle(fontSize: 17, height: 1.45))),
      ]),
    );
  }

  Widget panel(IconData icon, String heading, List<Widget> children) {
    final t = Degiskenler.currentThemeNotifier.value;
    return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: t.cardColor, borderRadius: BorderRadius.circular(20)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, color: t.accentColor, size: 26),
            const SizedBox(width: 12),
            Expanded(
                child: Semantics(
                    header: true,
                    child: Text(heading,
                        style: const TextStyle(
                            fontSize: 21, fontWeight: FontWeight.w700))))
          ]),
          ...children,
        ]));
  }

  Widget hourText(TimeOfDay value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(clock(value),
              style: const TextStyle(
                  fontSize: 56,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1))));

  Widget summary({required bool draft}) {
    final s = status!;
    final value =
        draft ? time : TimeOfDay(hour: s['hour'], minute: s['minute']);
    final savedDays = draft ? days : Set<int>.from(s['days']);
    final daily = savedDays.length == DateTime.daysPerWeek;
    final at = s['nextAt'] as int?;
    final next = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
    final active = s['active'] == true;
    return panel(
        Icons.alarm,
        draft
            ? 'Alarmı kontrol edin'
            : active
                ? 'Alarmınız açık'
                : 'Alarmınız kapalı',
        [
          hourText(value),
          if (draft && !daily)
            Text(nextDate(),
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          Center(child: note(repeatLabel(savedDays))),
          if (!draft &&
              !daily &&
              active &&
              next != null &&
              next.isAfter(DateTime.now()))
            Center(
              child: note(
                  'Sonraki alarm · ${next.day} ${months[next.month - 1]} ${labels[next.weekday - 1]}'),
            ),
          if (!ios)
            Center(
              child: note('Alarm sesi %${draft ? volume.round() : s['volume']}'),
            ),
        ]);
  }

  Widget musicSummary(String track, {bool preview = false}) => panel(
        Icons.library_music_outlined,
        ios ? 'Alarm müziği' : 'Yedek parça',
        [note(track), if (preview) ...previewControls(review: true)],
      );

  List<Widget> permissionCard(String need) {
    final explanation = switch (need) {
      'notifications' =>
        'Alarm çalarken Eyvallah ve Ertele düğmelerini görebilmeniz için bildirimlere izin verin.',
      'appSettings' =>
        '“Kilit ekranında göster” seçeneğine dokunun ve “İzin ver”i seçin.',
      'exact' =>
        'Açılan ekranda Alarmlar ve hatırlatıcılar iznini açın. Böylece alarm seçtiğiniz saatte çalabilir.',
      'channel' =>
        'Uyandırma Hizmeti bildirimlerini açın. Önem düzeyini yüksek seçin ve kilit ekranında gösterime izin verin.',
      'fullScreen' =>
        'Telefon kilitliyken alarm ekranının açılabilmesi için tam ekran iznini açın.',
      'volume' =>
        'Telefonunuzun alarm sesi kapalı. Ses ayarlarında alarm sesini yükseltin.',
      _ => 'Bu uygulamanın alarm kurmasına izin verin.',
    };
    return [
      panel(Icons.settings_outlined, 'Telefon ayarları', [
        instruction(explanation, step: 1),
        instruction('İşlem bitince uygulamaya dönün.', step: 2),
      ]),
      button(
          permissions[need] ?? 'İzin ver',
          () => action(
              need == 'fullScreen' || need == 'channel' ? need : 'permission'))
    ];
  }

  List<Widget> lowVolumeWarning() {
    final level = status?['alarmLevel'] as int?;
    final max = status?['alarmMax'] as int?;
    if (level == null || max == null || max <= 0 || level * 2 >= max) {
      return const [];
    }
    return [
      panel(Icons.volume_down_outlined, 'Telefonun alarm sesi düşük', [
        instruction(
            'Alarm sesi $max üzerinden $level. Daha iyi duymak için ses ayarlarında Alarm düzeyini yükseltin.'),
        button('Ses ayarlarını aç', () => action('volume'), secondary: true),
      ]),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> setup() {
    if (missing != null) return permissionCard(missing!);
    if (checking) {
      return [
        panel(Icons.lock_clock, 'Şimdi telefonu kilitleyin', [
          instruction('Yan düğmeye basarak telefonu kilitleyin.', step: 1),
          instruction('Ses gelince kilidi açmadan Eyvallah düğmesine dokunun.',
              step: 2),
          instruction(
              'Ses başladığında 60 saniyeniz var. Sesi yan tuşlarla ayarlayabilirsiniz.'),
        ])
      ];
    }
    if (confirmed && (!returningToTests || attempted)) {
      return [
        panel(Icons.check_circle_outline,
            ios ? 'İzin verildi' : 'Kilit ekranı doğrulandı', [
          instruction(returningToTests
              ? 'Deneme tamamlandı. Alarmınız değişmedi.'
              : 'Şimdi alarm ayarlarınıza geçebilirsiniz.'),
        ]),
        button(returningToTests ? 'Denemelere dön' : 'Devam et',
            () => go(returningToTests ? _Page.tests : afterSetup))
      ];
    }
    final failure = attempted ? status!['checkFailure'] : null;
    final hint = switch (failure) {
      'unlocked' => 'Telefon kilitlenmedi. Bu yüzden deneme sesi çalmadı.',
      'timeout' =>
        'Süre doldu. Ses düzeyini kontrol edin ve tekrar deneyin. Ses başlayınca 60 saniye içinde Eyvallah düğmesine dokunun.',
      'hidden' =>
        'Alarm ekranı görünmedi. Kilit ekranı ve bildirim izinlerini kontrol edin.',
      _ => 'Kilit ekranı doğrulanamadı. Lütfen tekrar deneyin.',
    };
    return [
      if (attempted) ...[
        Semantics(
            liveRegion: true,
            child: panel(Icons.info_outline, 'Deneme tamamlanamadı',
                [instruction(hint)])),
        const SizedBox(height: 16),
      ],
      ...lowVolumeWarning(),
      panel(Icons.lock_outline,
          attempted ? 'Tekrar deneyelim' : 'Kilit ekranını deneyelim', [
        instruction('Aşağıdaki düğmeye dokunun.', step: 1),
        instruction('10 saniye içinde yan düğmeye basıp telefonu kilitleyin.',
            step: 2),
        instruction('Ses gelince kilidi açmadan Eyvallah düğmesine dokunun.',
            step: 3),
      ]),
      button(attempted ? 'Tekrar dene' : 'Denemeyi başlat',
          () => action('verify')),
      if (status!['xiaomi'] == true) ...[
        instruction(
            'Xiaomi telefonlarda “Kilit ekranında göster” izni açık olmalı.'),
        button('Kilit ekranı iznini aç', () => action('appSettings'),
            secondary: true),
      ],
      if (attempted && failure != 'unlocked')
        button('Bildirim ayarlarını aç', () => action('channel'),
            secondary: true),
    ];
  }

  List<Widget> home(BuildContext context) {
    final s = status!;
    final active = s['active'] == true;
    if (!configured) {
      return [
        panel(Icons.alarm_add, 'İlk alarmınızı kuralım', [
          instruction('Telefonunuzun alarm izinlerini kontrol edeceğiz.',
              step: 1),
          if (!ios)
            instruction('Ekran kilitliyken kısa bir deneme yapacağız.',
                step: 2),
          instruction('Günleri, saati ve müziği seçeceğiz.', step: ios ? 2 : 3),
        ]),
        button('Başla', edit)
      ];
    }
    return [
      if (hasAlarm) ...[
        summary(draft: false),
        const SizedBox(height: 12),
        musicSummary(s['title']),
      ] else
        panel(Icons.alarm_add, 'Henüz alarm yok',
            [note('Uyanmak istediğiniz saati seçin.')]),
      if (missing != null) note('Alarm için telefon ayarlarını kontrol edin.'),
      button(
          hasAlarm
              ? (active ? 'Alarmı düzenle' : 'Yeniden kur')
              : 'Yeni alarm kur',
          edit),
      if (!ios || active)
        button('Alarmı test et', () => go(_Page.tests), secondary: true),
      if (hasAlarm)
        TextButton(
            onPressed: () => remove(context), child: const Text('Alarmı sil')),
    ];
  }

  List<Widget> tests() {
    if (testSeconds > 0) {
      return [
        panel(Icons.lock_outline, 'Şimdi ekranı kilitleyin', [
          const SizedBox(height: 18),
          Text('Denemeye $testSeconds saniye kaldı',
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
          instruction('Telefonun yanındaki güç düğmesine bir kez basın.',
              step: 1),
          instruction('Ekran karardığında müziğin başlamasını bekleyin.',
              step: 2),
          instruction(
              'Müzik başlayınca kilidi açmadan Eyvallah düğmesine dokunun.',
              step: 3),
        ]),
        if (!ios)
          instruction(
              'Yanlışlıkla ana ekrana dönerseniz uygulamayı tekrar açın. Eyvallah düğmesi yeniden görünür.'),
      ];
    }
    if (missing != null) return permissionCard(missing!);
    return [
      panel(Icons.fact_check_outlined, 'Alarmı test et',
          [instruction('Bu denemeler kayıtlı alarm saatinizi değiştirmez.')]),
      if (!confirmed)
        instruction('Müzik denemesinden önce kilit ekranını doğrulayın.'),
      if (status!['active'] == true && confirmed && !checking)
        button('30 saniye sonra çaldır', () => action('test')),
      if (!ios && !checking)
        button('Kilit ekranını dene', () {
          attempted = false;
          returningToTests = true;
          go(_Page.setup);
        }, secondary: status!['active'] == true && confirmed),
      if (!ios)
        button('Bildirim ayarları', () => action('channel'), secondary: true),
    ];
  }

  Future<void> changeTime(BuildContext context) async {
    final result = await showTimePicker(
        context: context,
        initialTime: time,
        helpText: 'Alarm saati',
        cancelText: 'Vazgeç',
        confirmText: 'Tamam',
        hourLabelText: 'Saat',
        minuteLabelText: 'Dakika',
        errorInvalidText: 'Geçerli bir saat girin',
        builder: (ctx, child) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
            child: child!));
    if (mounted && result != null) setState(() => time = result);
  }

  List<Widget> form(BuildContext context) {
    final active = status!['active'] == true;
    switch (page) {
      case _Page.home:
        return home(context);
      case _Page.tests:
        return tests();
      case _Page.setup:
        return setup();
      case _Page.days:
        return [
          panel(Icons.calendar_today_outlined, 'Hangi günler?', [
            note(days.isEmpty
                ? 'Bir kez çalacak. Tekrar etmesi için gün seçin.'
                : repeatLabel(days)),
            Wrap(spacing: 10, children: [
              ChoiceChip(
                  label: const Text('Bir kez'),
                  selected: days.isEmpty,
                  onSelected: (_) => setState(days.clear)),
              ChoiceChip(
                  label: const Text('Her gün'),
                  selected: days.length == 7,
                  onSelected: (_) =>
                      setState(() => days = {1, 2, 3, 4, 5, 6, 7})),
            ]),
            for (int i = 1; i <= 7; i++)
              CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(labels[i - 1]),
                  value: days.contains(i),
                  onChanged: (yes) => setState(() {
                        if (yes == true) {
                          days.add(i);
                        } else {
                          days.remove(i);
                        }
                      })),
          ]),
          button('Devam et', () => go(_Page.time))
        ];
      case _Page.time:
        return [
          panel(Icons.schedule, 'Saat kaçta?', [
            hourText(time),
            Text(repeatLabel(days),
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
            if (days.length != DateTime.daysPerWeek) ...[
              const SizedBox(height: 8),
              Text('İlk alarm · ${nextDate()}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16)),
            ],
            button('Saati değiştir', () => changeTime(context),
                secondary: true),
          ]),
          button('Devam et', () => go(_Page.music))
        ];
      case _Page.music:
        return [
          panel(Icons.library_music_outlined,
              ios ? 'Alarm müziği seçin' : 'Yedek parça seçin', [
            instruction(ios
                ? 'Alarmda seçtiğiniz parçanın ilk 25 saniyesi çalacak.'
                : 'Alarm gelişi-güzel bir parçayla başlar.'),
            if (!ios)
              instruction(
                  'Müzik alarmdan 3 dakika önce hazırlanır. Hazır olmazsa seçtiğiniz yedek parça hizmet verir.'),
            if (title != null) note(title!),
            button(title == null ? 'Parça seç' : 'Parçayı değiştir',
                () => pick(context),
                secondary: title != null),
          ]),
          if (title != null)
            button('Devam et', () => go(ios ? _Page.review : _Page.volume))
        ];
      case _Page.volume:
        return [
          ...lowVolumeWarning(),
          panel(Icons.volume_up_outlined, 'Ses ne kadar yüksek olsun?', [
            note('Telefonunuzun alarm sesinin %${volume.round()} kadarı'),
            Slider(
                min: 20,
                max: 100,
                divisions: 16,
                value: volume,
                label: '%${volume.round()}',
                onChanged: changeVolume),
            Wrap(alignment: WrapAlignment.spaceBetween, children: [
              TextButton(
                  onPressed:
                      volume > 20 ? () => changeVolume(volume - 5) : null,
                  child: const Text('Azalt')),
              TextButton(
                  onPressed:
                      volume < 100 ? () => changeVolume(volume + 5) : null,
                  child: const Text('Artır')),
            ]),
            ...previewControls(review: false),
          ]),
          button('Devam et', () => go(_Page.review))
        ];
      case _Page.review:
        return [
          summary(draft: true),
          const SizedBox(height: 12),
          musicSummary(title ?? 'Seçilmedi', preview: true),
          if (missing != null || !confirmed)
            button('Telefonu kontrol et', () => startSetup(_Page.review))
          else
            button(
                active ? 'Alarmı güncelle' : 'Alarm kur', () => action('save')),
          if (!ios)
            instruction(
                'Uygulamayı telefon ayarlarından zorla durdurursanız alarm çalmayabilir.'),
        ];
    }
  }

  List<Widget> previewControls({required bool review}) => [
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: Icon(playing || preparing
              ? Icons.stop_circle_outlined
              : Icons.play_circle_outline),
          onPressed: togglePreview,
          label: Text(preparing
              ? 'Vazgeç'
              : playing
                  ? 'Dinlemeyi durdur'
                  : review
                      ? 'Önizleme'
                      : 'Sesi dinle'),
        ),
        if (preparing)
          note('Parça hazırlanıyor…')
        else if (previewError != null)
          Semantics(liveRegion: true, child: note(previewError!))
        else if (playing && !review)
          note('Dinlerken sesi azaltıp artırabilirsiniz.')
        else
          note('Önizleme 10 saniye sürer.'),
      ];

  Widget content(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (status == null) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(error ??
                  'Bu cihazda desteklenmiyor. Android 12 veya iOS 26 ve üzeri gerekir.')));
    }
    final step = page.index -
        _Page.days.index +
        1 -
        (ios && page == _Page.review ? 1 : 0);
    final count = ios ? 4 : 5;
    final ring = status!['ringing'] == true && !checking;
    return SafeArea(
        child: AbsorbPointer(
            absorbing: busy,
            child: SingleChildScrollView(
                key: ValueKey((
                  page,
                  ring,
                  checking,
                  missing,
                  confirmed,
                  page == _Page.tests && testSeconds > 0
                )),
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 540),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (busy) ...[
                                const LinearProgressIndicator(),
                                note('Lütfen bekleyin…')
                              ],
                              if (error != null)
                                Semantics(
                                    liveRegion: true, child: note(error!)),
                              if (ring) ...[
                                panel(Icons.alarm_on, 'Uyanma zamanı', []),
                                button('Eyvallah', () => action('stop')),
                                button(
                                    '5 dakika ertele', () => action('snooze'),
                                    secondary: true),
                              ] else ...[
                                if (editing) ...[
                                  Text('Adım $step / $count',
                                      style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 10),
                                  LinearProgressIndicator(
                                      value: step / count,
                                      minHeight: 7,
                                      borderRadius: BorderRadius.circular(8)),
                                  const SizedBox(height: 20),
                                ],
                                ...form(context),
                                if (page != _Page.home && !checking)
                                  TextButton(
                                      onPressed: back,
                                      child: const Text('Geri')),
                              ]
                            ]))))));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppTheme>(
      valueListenable: Degiskenler.currentThemeNotifier,
      builder: (context, t, _) {
        final brightness =
            ThemeData.estimateBrightnessForColor(t.backgroundColor);
        final ink = t.accentColor.computeLuminance() > 0.179
            ? Colors.black
            : Colors.white;
        final colors = ColorScheme.fromSeed(
                seedColor: t.accentColor, brightness: brightness)
            .copyWith(
                surface: t.cardColor,
                onSurface: t.textColor,
                primary: t.accentColor,
                onPrimary: ink,
                onSurfaceVariant: t.textColor);
        const label = TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
        const size = Size(0, 56);
        final theme = ThemeData(
            useMaterial3: true,
            colorScheme: colors,
            scaffoldBackgroundColor: t.backgroundColor,
            appBarTheme: AppBarTheme(
                backgroundColor: t.backgroundColor,
                foregroundColor: t.textColor,
                scrolledUnderElevation: 0),
            textButtonTheme: TextButtonThemeData(
                style: TextButton.styleFrom(
                    foregroundColor: t.textColor,
                    textStyle: label,
                    minimumSize: size)),
            filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                    textStyle: label,
                    minimumSize: size,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)))),
            outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                    foregroundColor: t.textColor,
                    textStyle: label,
                    minimumSize: size,
                    side: BorderSide(color: t.accentColor),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18)))));
        return Theme(
            data: theme,
            child: PopScope(
                canPop: !busy && page == _Page.home,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop && !busy && page != _Page.home) back();
                },
                child: Scaffold(
                    appBar: AppBar(
                        title: const Text('Uyandırma Hizmeti'),
                        leading: IconButton(
                            onPressed: busy ? null : back,
                            tooltip: 'Geri',
                            icon: const Icon(Icons.arrow_back))),
                    body: Builder(builder: content))));
      });
}
