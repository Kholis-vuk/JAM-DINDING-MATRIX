import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart' show md5;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

import 'models.dart';

void main() => runApp(const JamApp());

const kBlue = Color(0xFF1565C0);
const kBlueLight = Color(0xFF1E88E5);
const kBlueDark = Color(0xFF0D47A1);
const kAuthor = 'Nurkholis';
const kWa = '+62 851-7424-1454';

const slotColors = [Colors.blue, Colors.teal, Colors.orange, Colors.purple, Colors.green, Colors.pink];
const prayerIcons = [
  Icons.nights_stay, Icons.wb_twilight, Icons.wb_sunny, Icons.light_mode,
  Icons.wb_cloudy, Icons.wb_twilight, Icons.dark_mode
];
const prayerColors = [
  Colors.indigo, Colors.deepPurple, Colors.amber, Colors.orange,
  Colors.deepOrange, Colors.pink, Colors.blueGrey
];

ThemeData _theme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: kBlue, brightness: b);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    cardTheme: CardTheme(
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    appBarTheme: const AppBarTheme(foregroundColor: Colors.white, centerTitle: false),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    ),
    sliderTheme: const SliderThemeData(showValueIndicator: ShowValueIndicator.always),
  );
}

/// Latar biru bergradasi untuk AppBar
Widget gradientBar() => Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [kBlueLight, kBlueDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
    );

/// Ikon bulat berwarna
Widget colorIcon(IconData icon, Color color, {double size = 20}) => Container(
      padding: EdgeInsets.all(size * 0.45),
      decoration: BoxDecoration(color: color.withOpacity(0.16), shape: BoxShape.circle),
      child: Icon(icon, color: color, size: size),
    );

/// Keterangan pembuat (ketuk untuk menyalin nomor WA)
class CreditFooter extends StatelessWidget {
  const CreditFooter({super.key});
  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        await Clipboard.setData(const ClipboardData(text: '6285174241454'));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Nomor WhatsApp disalin: $kWa')),
          );
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Column(children: [
          Text('Jam Matriks • by $kAuthor',
              style: TextStyle(fontWeight: FontWeight.bold, color: muted)),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.chat, size: 16, color: Color(0xFF25D366)),
            const SizedBox(width: 6),
            Text('WhatsApp $kWa', style: TextStyle(color: muted)),
          ]),
        ]),
      ),
    );
  }
}

/// Deretan tombol emoji LED; ketuk untuk menyisipkan ke kolom teks
class EmojiBar extends StatelessWidget {
  final TextEditingController ctl;
  final VoidCallback? onChanged;
  const EmojiBar({super.key, required this.ctl, this.onChanged});

  void _insert(String t) {
    final sel = ctl.selection;
    final text = ctl.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    ctl.value = TextEditingValue(
      text: text.replaceRange(start, end, t),
      selection: TextSelection.collapsed(offset: start + t.length),
    );
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).colorScheme.surfaceContainerHighest;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    // width: maxFinite agar aman dipakai di dalam AlertDialog
    return SizedBox(
      width: double.maxFinite,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.swipe, size: 16, color: muted),
          const SizedBox(width: 6),
          Text('Geser ke kiri/kanan • ${ledEmojis.length} emoji', style: TextStyle(fontSize: 12, color: muted)),
        ]),
        const SizedBox(height: 6),
        SizedBox(
          height: 96,
          child: GridView.count(
            scrollDirection: Axis.horizontal,
            crossAxisCount: 2,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final e in ledEmojis)
                Material(
                  color: bg,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _insert(e[1] as String),
                    child: Center(child: Text(e[1] as String, style: const TextStyle(fontSize: 22))),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
      ]),
    );
  }
}

class JamApp extends StatelessWidget {
  const JamApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Jam Matriks',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: ThemeMode.system,
        home: const ScanPage(),
      );
}

// ===================================================================== SCAN
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  List<ScanResult> results = [];
  List<BluetoothDevice> known = []; // sudah tersambung / dipasangkan di HP
  bool scanning = false;
  StreamSubscription? _resSub, _scanSub;

  @override
  void initState() {
    super.initState();
    _resSub = FlutterBluePlus.scanResults.listen((r) {
      if (mounted) setState(() => results = r);
    });
    _scanSub = FlutterBluePlus.isScanning.listen((s) {
      if (mounted) setState(() => scanning = s);
    });
    _init();
  }

  Future<void> _init() async {
    await [Permission.bluetoothScan, Permission.bluetoothConnect, Permission.locationWhenInUse].request();
    await _scan();
  }

  /// Jam yang sudah tersambung ke HP (mis. lewat menu Bluetooth) tidak selalu
  /// muncul saat memindai, jadi ambil juga dari daftar sistem & perangkat terpasang.
  Future<void> _loadKnown() async {
    final found = <String, BluetoothDevice>{};
    try {
      for (final d in await FlutterBluePlus.systemDevices([kSvc])) {
        if (d.platformName.contains(kDeviceName)) found[d.remoteId.str] = d;
      }
    } catch (_) {}
    try {
      for (final d in await FlutterBluePlus.bondedDevices) {
        if (d.platformName.contains(kDeviceName)) found[d.remoteId.str] = d;
      }
    } catch (_) {}
    for (final d in FlutterBluePlus.connectedDevices) {
      if (d.platformName.contains(kDeviceName)) found[d.remoteId.str] = d;
    }
    if (mounted) setState(() => known = found.values.toList());
  }

  Future<void> _scan() async {
    try {
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        try {
          await FlutterBluePlus.turnOn();
        } catch (_) {}
      }
      await _loadKnown();
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 8));
    } catch (e) {
      _snack('Gagal memindai: $e');
    }
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String _name(ScanResult r) =>
      r.device.platformName.isNotEmpty ? r.device.platformName : r.advertisementData.advName;

  bool _isJam(ScanResult r) =>
      _name(r).contains(kDeviceName) || r.advertisementData.serviceUuids.contains(kSvc);

  Future<void> _open(BluetoothDevice d) async {
    await FlutterBluePlus.stopScan();
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => DevicePage(device: d)));
    _loadKnown();
  }

  @override
  void dispose() {
    _resSub?.cancel();
    _scanSub?.cancel();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final knownIds = known.map((d) => d.remoteId.str).toSet();
    final list = results.where((r) => _name(r).isNotEmpty && !knownIds.contains(r.device.remoteId.str)).toList()
      ..sort((a, b) {
        final ja = _isJam(a) ? 0 : 1;
        final jb = _isJam(b) ? 0 : 1;
        return ja != jb ? ja - jb : b.rssi - a.rssi;
      });
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: kBlue,
        foregroundColor: Colors.white,
        onPressed: scanning ? FlutterBluePlus.stopScan : _scan,
        icon: Icon(scanning ? Icons.stop : Icons.bluetooth_searching),
        label: Text(scanning ? 'Berhenti' : 'Pindai'),
      ),
      body: Column(children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [kBlueLight, kBlueDark],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
              child: Row(children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset('assets/logo.png', width: 72, height: 72),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Jam Matriks',
                        style: TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                    SizedBox(height: 4),
                    Text('Jam LED • Jadwal Sholat • Alarm',
                        style: TextStyle(color: Colors.white70, fontSize: 14)),
                    SizedBox(height: 2),
                    Text('by $kAuthor', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  ]),
                ),
              ]),
            ),
          ),
        ),
        if (scanning) const LinearProgressIndicator(),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 88, top: 8), children: [
            if (known.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text('Sudah tersambung / dipasangkan di HP'),
              ),
              for (final d in known)
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: ListTile(
                    leading: colorIcon(Icons.watch_later, Colors.green),
                    title: Text(d.platformName.isEmpty ? kDeviceName : d.platformName,
                        style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(d.remoteId.str),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(d),
                  ),
                ),
              const Divider(),
            ],
            if (list.isEmpty && known.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Belum ada perangkat.\n\n'
                  '• Pastikan jam menyala.\n'
                  '• Aktifkan Bluetooth dan Lokasi (GPS) di HP.\n'
                  '• Kalau jam pernah dipasangkan lewat menu Bluetooth HP, '
                  'buka Setelan > Bluetooth > JamMatriks > Lupakan/Unpair, lalu pindai lagi.',
                ),
              ),
            for (final r in list)
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ListTile(
                  leading: _isJam(r)
                      ? colorIcon(Icons.watch_later, primary)
                      : colorIcon(Icons.bluetooth, Colors.grey),
                  title: Text(_name(r), style: TextStyle(fontWeight: _isJam(r) ? FontWeight.bold : null)),
                  subtitle: Text('${r.device.remoteId}  •  ${r.rssi} dBm'),
                  trailing: Icon(Icons.signal_cellular_alt,
                      color: r.rssi > -70 ? Colors.green : r.rssi > -85 ? Colors.orange : Colors.red),
                  onTap: () => _open(r.device),
                ),
              ),
            const SizedBox(height: 8),
            const CreditFooter(),
          ]),
        ),
      ]),
    );
  }
}


// ===================================================================== PERANGKAT
class DevicePage extends StatefulWidget {
  final BluetoothDevice device;
  const DevicePage({super.key, required this.device});
  @override
  State<DevicePage> createState() => _DevicePageState();
}

class _DevicePageState extends State<DevicePage> {
  BluetoothCharacteristic? rx, tx, otaChar;
  String fw = '';
  bool otaSupported = false;
  String? latestTag, assetUrl;
  double? otaProgress;
  String otaStatus = '';
  StreamSubscription? _notifySub, _connSub;
  bool connected = false, busy = false;
  String status = 'Menghubungkan...';
  String deviceTime = '-';
  String board = '';
  bool rtcOk = true;
  List<int> todayTimes = [];
  String inbox = '';
  Completer<Map<String, dynamic>>? pending;
  Cfg cfg = Cfg();
  final msgCtl = TextEditingController();
  final latCtl = TextEditingController();
  final lonCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _syncCoordFields();
    _connect();
  }

  @override
  void dispose() {
    _notifySub?.cancel();
    _connSub?.cancel();
    msgCtl.dispose();
    latCtl.dispose();
    lonCtl.dispose();
    widget.device.disconnect();
    super.dispose();
  }

  void _syncCoordFields() {
    latCtl.text = cfg.lat.toStringAsFixed(4);
    lonCtl.text = cfg.lon.toStringAsFixed(4);
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  /// Potong teks ke panjang maksimal jam tanpa memotong kode emoji ":nama:"
  String _fit(String s, int maxLen) {
    if (s.length <= maxLen) return s;
    var cut = s.substring(0, maxLen);
    final open = ':'.allMatches(cut).length;
    if (open.isOdd) cut = cut.substring(0, cut.lastIndexOf(':'));
    _snack('Teks terlalu panjang untuk jam, dipotong menjadi $maxLen karakter');
    return cut;
  }

  // ------------------------------------------------------------ koneksi BLE
  Future<void> _connect() async {
    setState(() {
      status = 'Menghubungkan...';
      busy = true;
    });
    try {
      await widget.device.connect(timeout: const Duration(seconds: 15), autoConnect: false);
      _connSub?.cancel();
      _connSub = widget.device.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected && mounted) {
          setState(() {
            connected = false;
            status = 'Terputus';
          });
        }
      });
      try {
        await widget.device.requestMtu(247);
      } catch (_) {}
      final services = await widget.device.discoverServices();
      rx = null;
      tx = null;
      otaChar = null;
      for (final s in services) {
        if (s.uuid != kSvc) continue;
        for (final c in s.characteristics) {
          if (c.uuid == kRx) rx = c;
          if (c.uuid == kTx) tx = c;
          if (c.uuid == kOta) otaChar = c;
        }
      }
      if (rx == null || tx == null) throw 'Layanan jam tidak ditemukan. Apakah ini perangkat Jam Matriks?';
      await tx!.setNotifyValue(true);
      _notifySub?.cancel();
      _notifySub = tx!.onValueReceived.listen(_onData);
      setState(() {
        connected = true;
        status = 'Terhubung';
      });
      await _syncTime(silent: true);
      await _readCfg();
    } catch (e) {
      setState(() => status = 'Gagal: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _onData(List<int> v) {
    inbox += utf8.decode(v, allowMalformed: true);
    int nl;
    while ((nl = inbox.indexOf('\n')) >= 0) {
      final line = inbox.substring(0, nl).trim();
      inbox = inbox.substring(nl + 1);
      if (line.isEmpty) continue;
      try {
        final m = jsonDecode(line);
        if (m is Map) {
          final map = Map<String, dynamic>.from(m);
          if (pending != null && !pending!.isCompleted) pending!.complete(map);
        }
      } catch (_) {}
    }
  }

  Future<Map<String, dynamic>?> _send(Map<String, dynamic> m) async {
    if (!connected || rx == null) {
      _snack('Belum terhubung');
      return null;
    }
    final data = utf8.encode('${jsonEncode(m)}\n');
    final chunk = max(20, min(widget.device.mtuNow - 3, 240));
    pending = Completer<Map<String, dynamic>>();
    inbox = '';
    try {
      for (var i = 0; i < data.length; i += chunk) {
        await rx!.write(data.sublist(i, min(i + chunk, data.length)), withoutResponse: false);
      }
      return await pending!.future.timeout(const Duration(seconds: 6));
    } catch (e) {
      _snack('Gagal kirim: $e');
      return null;
    }
  }

  /// Kirim jam + zona waktu HP ke jam (otomatis setiap tersambung)
  Future<void> _syncTime({bool silent = false}) async {
    final n = DateTime.now();
    final r = await _send({
      'cmd': 'time', 'y': n.year, 'mo': n.month, 'd': n.day,
      'h': n.hour, 'mi': n.minute, 's': n.second,
      'tz': n.timeZoneOffset.inMinutes,
    });
    if (r?['ok'] == true && !silent) _snack('Waktu & zona waktu jam disamakan dengan HP');
  }

  Future<void> _readCfg() async {
    setState(() => busy = true);
    final r = await _send({'cmd': 'get'});
    if (r != null && r['type'] == 'cfg') {
      setState(() {
        cfg = Cfg()..load(r);
        deviceTime = (r['now'] ?? '-').toString();
        rtcOk = toBool(r['rtc'], true);
        board = (r['board'] ?? '').toString();
        fw = (r['fw'] ?? '').toString();
        otaSupported = toBool(r['ota'], false) && otaChar != null;
        todayTimes = r['pt'] is List ? (r['pt'] as List).map((e) => toInt(e, 0)).toList() : <int>[];
        _syncCoordFields();
      });
    }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _save() async {
    setState(() => busy = true);
    final r = await _send({'cmd': 'set', ...cfg.toJson()});
    if (mounted) setState(() => busy = false);
    if (r?['ok'] == true) {
      _snack('Tersimpan di jam ✓');
      await _readCfg(); // ambil jadwal sholat terbaru
    }
  }

  Future<void> _sendMsg() async {
    final t = _fit(asciiOnly(msgCtl.text).trim(), maxText);
    if (t.isEmpty) return;
    final r = await _send({'cmd': 'msg', 's': t});
    if (r?['ok'] == true) _snack('Pesan dikirim');
  }

  // ------------------------------------------------------------ update firmware (OTA)
  String _assetName() => board.contains('C3') ? 'JamMatriks-esp32c3.bin' : 'JamMatriks-esp32dev.bin';

  Future<void> _checkUpdate() async {
    setState(() {
      otaStatus = 'Mengecek GitHub...';
      latestTag = null;
      assetUrl = null;
    });
    try {
      final res = await http.get(Uri.parse('https://api.github.com/repos/$kRepo/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 20));
      if (res.statusCode == 404) {
        setState(() => otaStatus = 'Belum ada rilis di GitHub. Buat tag (mis. v1.0) dulu.');
        return;
      }
      if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
      final j = jsonDecode(res.body);
      final tag = (j['tag_name'] ?? '').toString();
      final want = _assetName();
      String? url;
      for (final a in (j['assets'] as List? ?? const [])) {
        if (a is Map && a['name'] == want) url = (a['browser_download_url'] ?? '').toString();
      }
      setState(() {
        if (url == null || url!.isEmpty) {
          otaStatus = 'Rilis $tag belum punya file $want';
          return;
        }
        latestTag = tag;
        assetUrl = url;
        otaStatus = tag == fw ? 'Firmware sudah versi terbaru ($tag)' : 'Tersedia firmware $tag';
      });
    } catch (e) {
      setState(() => otaStatus = 'Gagal cek update: $e');
    }
  }

  Future<void> _doUpdate() async {
    if (otaChar == null || assetUrl == null) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update firmware?'),
        content: Text('Firmware $latestTag akan dikirim ke jam lewat Bluetooth (±1–3 menit). '
            'Jangan tutup aplikasi dan jauhkan HP maksimal 1–2 meter dari jam.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Update')),
        ],
      ),
    );
    if (yes != true) return;
    setState(() {
      busy = true;
      otaProgress = 0;
      otaStatus = 'Mengunduh firmware...';
    });
    try {
      final res = await http.get(Uri.parse(assetUrl!)).timeout(const Duration(seconds: 90));
      if (res.statusCode != 200) throw 'unduh gagal (HTTP ${res.statusCode})';
      final bin = res.bodyBytes;
      if (bin.length < 100000 || bin[0] != 0xE9) throw 'file firmware tidak valid';
      setState(() => otaStatus = 'Mengirim ke jam (${(bin.length / 1024).round()} KB)...');
      final r = await _send({'cmd': 'ota_begin', 'size': bin.length, 'md5': md5.convert(bin).toString()});
      if (r?['ok'] != true) throw 'jam menolak: ${r?['err'] ?? 'tidak ada jawaban'}';
      try {
        await widget.device.requestConnectionPriority(connectionPriorityRequest: ConnectionPriority.high);
      } catch (_) {}
      final chunk = max(20, min(widget.device.mtuNow - 3, 509));
      final sw = Stopwatch()..start();
      for (var i = 0; i < bin.length; i += chunk) {
        if (!connected) throw 'koneksi terputus';
        await otaChar!.write(bin.sublist(i, min(i + chunk, bin.length)), withoutResponse: false);
        if (sw.elapsedMilliseconds > 250) {
          sw.reset();
          if (mounted) setState(() => otaProgress = min(1.0, (i + chunk) / bin.length));
        }
      }
      setState(() {
        otaProgress = 1;
        otaStatus = 'Memeriksa firmware...';
      });
      final e = await _send({'cmd': 'ota_end'});
      if (e?['ok'] != true) throw 'pemeriksaan gagal: ${e?['err'] ?? 'tidak ada jawaban'}';
      setState(() => otaStatus = 'Berhasil! Jam restart, menyambung ulang...');
      await Future.delayed(const Duration(seconds: 7));
      if (mounted) {
        setState(() => otaProgress = null);
        await _connect();
        if (mounted) setState(() => otaStatus = 'Selesai. Firmware sekarang: $fw');
      }
    } catch (e) {
      if (connected) await _send({'cmd': 'ota_abort'});
      if (mounted) setState(() => otaStatus = 'Update gagal: $e');
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          otaProgress = null;
        });
      }
    }
  }

  // ------------------------------------------------------------ editor playlist
  Future<void> _editSlot(Slot? original) async {
    final s = original?.copy() ?? Slot(t: 2, d: 1, s: 'Halo!');
    final textCtl = TextEditingController(text: codeToEmoji(s.s));
    final res = await showDialog<Slot>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final isText = s.isTextLike;
        return AlertDialog(
          title: Text(original == null ? 'Tambah tampilan' : 'Ubah tampilan'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              DropdownButtonFormField<int>(
                value: s.t.clamp(0, slotTypes.length - 1),
                decoration: const InputDecoration(labelText: 'Jenis'),
                items: List.generate(slotTypes.length, (i) => DropdownMenuItem(value: i, child: Text(slotTypes[i]))),
                onChanged: (v) => setD(() {
                  s.t = v ?? 0;
                  if (s.isTextLike) {
                    s.d = s.d.clamp(1, 10);
                  } else if (s.d < 3) {
                    s.d = 10;
                  }
                  if (s.t == 3 && s.sp < 20) s.sp = 60;
                }),
              ),
              if (s.t == 2) ...[
                const SizedBox(height: 10),
                EmojiBar(ctl: textCtl),
                TextField(
                  controller: textCtl,
                  maxLength: maxText,
                  decoration: const InputDecoration(
                      labelText: 'Teks',
                      helperText: 'Emoji di atas tampil sebagai gambar LED; emoji lain dibuang'),
                ),
              ],
              if (s.t == 4 || s.t == 5)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('Butuh "Jadwal sholat" diaktifkan di tab Sholat.', style: TextStyle(fontSize: 12)),
                ),
              if (isText)
                DropdownButtonFormField<int>(
                  value: s.e.clamp(0, effects.length - 1),
                  decoration: const InputDecoration(
                      labelText: 'Efek',
                      helperText: 'Selain geser kiri/kanan, cocok untuk teks pendek (≤5 huruf)'),
                  items: List.generate(effects.length, (i) => DropdownMenuItem(value: i, child: Text(effects[i]))),
                  onChanged: (v) => setD(() => s.e = v ?? 0),
                ),
              if (s.t == 3)
                DropdownButtonFormField<int>(
                  value: s.a.clamp(0, anims.length - 1),
                  decoration: const InputDecoration(labelText: 'Animasi'),
                  items: List.generate(anims.length, (i) => DropdownMenuItem(value: i, child: Text(anims[i]))),
                  onChanged: (v) => setD(() => s.a = v ?? 0),
                ),
              const SizedBox(height: 12),
              if (isText) ...[
                Text('Diulang: ${s.d}x'),
                Slider(value: s.d.clamp(1, 10).toDouble(), min: 1, max: 10, divisions: 9,
                    onChanged: (v) => setD(() => s.d = v.round())),
              ] else ...[
                Text('Lama tampil: ${s.d} detik'),
                Slider(value: s.d.clamp(3, 120).toDouble(), min: 3, max: 120, divisions: 117,
                    onChanged: (v) => setD(() => s.d = v.round())),
              ],
              if (s.t != 0) ...[
                Text('Jeda per langkah: ${s.sp} ms (kecil = cepat)'),
                Slider(value: s.sp.clamp(10, 300).toDouble(), min: 10, max: 300, divisions: 58,
                    onChanged: (v) => setD(() => s.sp = v.round())),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                s.s = _fit(asciiOnly(textCtl.text), maxText);
                Navigator.pop(ctx, s);
              },
              child: const Text('OK'),
            ),
          ],
        );
      }),
    );
    textCtl.dispose();
    if (res == null) return;
    setState(() {
      if (original == null) {
        cfg.sl.add(res);
      } else {
        cfg.sl[cfg.sl.indexOf(original)] = res;
      }
    });
  }

  // ------------------------------------------------------------ editor alarm
  Future<void> _editAlarm(Alarm? original) async {
    final a = original?.copy() ?? Alarm(h: TimeOfDay.now().hour, m: TimeOfDay.now().minute, dy: 127);
    final labelCtl = TextEditingController(text: codeToEmoji(a.s));
    final res = await showDialog<Alarm>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        return AlertDialog(
          title: Text(original == null ? 'Tambah alarm' : 'Ubah alarm'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(
                child: TextButton(
                  onPressed: () async {
                    final t = await showTimePicker(
                      context: ctx,
                      initialTime: TimeOfDay(hour: a.h, minute: a.m),
                      builder: (c, child) => MediaQuery(
                        data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true),
                        child: child ?? const SizedBox(),
                      ),
                    );
                    if (t != null) {
                      setD(() {
                        a.h = t.hour;
                        a.m = t.minute;
                      });
                    }
                  },
                  child: Text(hhmm(a.h * 60 + a.m), style: const TextStyle(fontSize: 44)),
                ),
              ),
              EmojiBar(ctl: labelCtl),
              TextField(
                controller: labelCtl,
                maxLength: 40,
                decoration: const InputDecoration(labelText: 'Keterangan (tampil di layar)', hintText: 'Bangun!'),
              ),
              const Text('Ulangi pada hari:'),
              Wrap(spacing: 4, children: [
                for (var i = 0; i < 7; i++)
                  FilterChip(
                    label: Text(dayNames[i]),
                    selected: a.dy & (1 << i) != 0,
                    onSelected: (v) => setD(() => a.dy = v ? (a.dy | (1 << i)) : (a.dy & ~(1 << i))),
                  ),
              ]),
              Text(a.daysText, style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              Text('Lama bunyi: ${a.d} detik'),
              Slider(value: a.d.clamp(10, 300).toDouble(), min: 10, max: 300, divisions: 29,
                  onChanged: (v) => setD(() => a.d = v.round())),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: () {
                a.s = _fit(asciiOnly(labelCtl.text), 40);
                a.en = true;
                Navigator.pop(ctx, a);
              },
              child: const Text('OK'),
            ),
          ],
        );
      }),
    );
    labelCtl.dispose();
    if (res == null) return;
    setState(() {
      if (original == null) {
        cfg.al.add(res);
      } else {
        cfg.al[cfg.al.indexOf(original)] = res;
      }
    });
  }

  // ------------------------------------------------------------ UI helper
  Widget _section(String title, IconData icon, Color color, List<Widget> children) => Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              colorIcon(icon, color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              ),
            ]),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  Widget _hourPicker(String label, int value, ValueChanged<int> onChanged) => Expanded(
        child: DropdownButtonFormField<int>(
          value: value.clamp(0, 23),
          decoration: InputDecoration(labelText: label),
          items: List.generate(24, (h) => DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}:00'))),
          onChanged: (v) => setState(() => onChanged(v ?? 0)),
        ),
      );

  /// indeks waktu sholat berikutnya hari ini (-1 jika sudah lewat Isya)
  int _nextPrayer() {
    if (todayTimes.length != 7) return -1;
    final n = DateTime.now();
    final now = n.hour * 60 + n.minute;
    for (final i in [1, 3, 4, 5, 6]) {
      if (todayTimes[i] > now) return i;
    }
    return -1;
  }

  String _tzText() {
    final off = DateTime.now().timeZoneOffset.inMinutes;
    final name = off == 420 ? ' (WIB)' : off == 480 ? ' (WITA)' : off == 540 ? ' (WIT)' : '';
    final sign = off >= 0 ? '+' : '-';
    final a = off.abs();
    final mm = a % 60 == 0 ? '' : ':${(a % 60).toString().padLeft(2, '0')}';
    return 'UTC$sign${a ~/ 60}$mm$name';
  }

  // ------------------------------------------------------------ TAB 1: tampilan
  Widget _tabTampilan() => ListView(padding: const EdgeInsets.only(bottom: 16), children: [
        _section('Status', Icons.bluetooth_connected, Colors.green, [
          Row(children: [
            Icon(connected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
                color: connected ? Colors.green : Colors.grey),
            const SizedBox(width: 8),
            Expanded(child: Text(board.isEmpty ? status : '$status • $board')),
          ]),
          const SizedBox(height: 4),
          Text('Waktu di jam: $deviceTime'),
          if (!rtcOk)
            const Text(
                '⚠ RTC tidak terdeteksi. Jam memakai waktu dari HP (otomatis dikirim saat tersambung). '
                'Jika listrik jam mati, sambungkan aplikasi lagi agar waktu kembali benar.',
                style: TextStyle(color: Colors.orange)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: connected
                  ? () async {
                      await _syncTime();
                      await _readCfg();
                    }
                  : null,
              icon: const Icon(Icons.sync),
              label: const Text('Samakan waktu'),
            ),
            OutlinedButton.icon(
              onPressed: connected ? () => _send({'cmd': 'stop'}) : null,
              icon: const Icon(Icons.notifications_off),
              label: const Text('Matikan bunyi'),
            ),
          ]),
        ]),
        _section('Update firmware', Icons.system_update, Colors.cyan, [
          Text('Firmware di jam: ${fw.isEmpty ? '-' : fw}'),
          if (connected && !otaSupported)
            const Text(
                'Firmware di jam belum mendukung update lewat HP. Upload sekali lewat USB '
                '(Partition Scheme "Minimal SPIFFS"), setelah itu bisa update dari sini.',
                style: TextStyle(color: Colors.orange)),
          if (otaStatus.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(otaStatus)),
          if (otaProgress != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: otaProgress, minHeight: 8, borderRadius: BorderRadius.circular(4)),
            Text('${(otaProgress! * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: connected && !busy ? _checkUpdate : null,
              icon: const Icon(Icons.cloud_download),
              label: const Text('Cek update'),
            ),
            if (latestTag != null && assetUrl != null)
              FilledButton.icon(
                onPressed: connected && !busy && otaSupported ? _doUpdate : null,
                icon: const Icon(Icons.system_update),
                label: Text('Update ke $latestTag'),
              ),
          ]),
          const SizedBox(height: 4),
          const Text('Sumber: GitHub Releases $kRepo', style: TextStyle(fontSize: 12)),
        ]),
        _section('Tampilan', Icons.palette, Colors.indigo, [
          Text('Kecerahan: ${cfg.br}'),
          Slider(value: cfg.br.clamp(0, 15).toDouble(), min: 0, max: 15, divisions: 15,
              onChanged: (v) => setState(() => cfg.br = v.round())),
          DropdownButtonFormField<int>(
            value: cfg.cs.clamp(0, clockStyles.length - 1),
            decoration: const InputDecoration(labelText: 'Gaya jam'),
            items: List.generate(clockStyles.length, (i) => DropdownMenuItem(value: i, child: Text(clockStyles[i]))),
            onChanged: (v) => setState(() => cfg.cs = v ?? 0),
          ),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Format 12 jam'),
              value: cfg.h12, onChanged: (v) => setState(() => cfg.h12 = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Titik dua berkedip'),
              value: cfg.bl, onChanged: (v) => setState(() => cfg.bl = v)),
        ]),
        _section('Mode malam', Icons.bedtime, Colors.deepPurple, [
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Aktifkan mode malam'),
              value: cfg.ne, onChanged: (v) => setState(() => cfg.ne = v)),
          if (cfg.ne) ...[
            Row(children: [
              _hourPicker('Mulai', cfg.ns, (v) => cfg.ns = v),
              const SizedBox(width: 16),
              _hourPicker('Selesai', cfg.nd, (v) => cfg.nd = v),
            ]),
            const SizedBox(height: 8),
            Text('Kecerahan malam: ${cfg.nbr}'),
            Slider(value: cfg.nbr.clamp(0, 15).toDouble(), min: 0, max: 15, divisions: 15,
                onChanged: (v) => setState(() => cfg.nbr = v.round())),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Malam hari tampilkan jam saja'),
                value: cfg.nco, onChanged: (v) => setState(() => cfg.nco = v)),
          ],
        ]),
        _section('Pesan cepat', Icons.campaign, Colors.teal, [
          EmojiBar(ctl: msgCtl),
          Row(children: [
            Expanded(
              child: TextField(
                controller: msgCtl,
                maxLength: maxText,
                decoration: const InputDecoration(hintText: 'Tampilkan sekali sekarang...'),
              ),
            ),
            IconButton(onPressed: connected ? _sendMsg : null, icon: const Icon(Icons.send)),
          ]),
        ]),
        _section('Urutan tampilan (playlist)', Icons.queue_music, Colors.orange, [
          const Text('Tekan lama lalu geser untuk mengubah urutan.', style: TextStyle(fontSize: 12)),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            onReorder: (o, n) => setState(() {
              if (n > o) n--;
              cfg.sl.insert(n, cfg.sl.removeAt(o));
            }),
            children: [
              for (var i = 0; i < cfg.sl.length; i++)
                ListTile(
                  key: ObjectKey(cfg.sl[i]),
                  contentPadding: EdgeInsets.zero,
                  leading: colorIcon(slotIcons[cfg.sl[i].t.clamp(0, slotIcons.length - 1)],
                      slotColors[cfg.sl[i].t.clamp(0, slotColors.length - 1)]),
                  title: Text(cfg.sl[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(cfg.sl[i].subtitle),
                  onTap: () => _editSlot(cfg.sl[i]),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Switch(value: cfg.sl[i].en, onChanged: (v) => setState(() => cfg.sl[i].en = v)),
                    PopupMenuButton<String>(
                      onSelected: (a) {
                        if (a == 'show') _send({'cmd': 'show', 'i': i});
                        if (a == 'del') setState(() => cfg.sl.removeAt(i));
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'show', child: Text('Tampilkan sekarang*')),
                        PopupMenuItem(value: 'del', child: Text('Hapus')),
                      ],
                    ),
                  ]),
                ),
            ],
          ),
          const Text('*sesuai data yang sudah tersimpan di jam', style: TextStyle(fontSize: 11)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: cfg.sl.length < maxSlots ? () => _editSlot(null) : null,
            icon: const Icon(Icons.add),
            label: Text('Tambah tampilan (${cfg.sl.length}/$maxSlots)'),
          ),
        ]),
      ]);

  // ------------------------------------------------------------ TAB 2: sholat
  Widget _tabSholat() {
    final cityIdx = cities.indexWhere((c) => c.name == cfg.city);
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
      _section('Jadwal sholat', Icons.mosque, Colors.green, [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Aktifkan jadwal sholat'),
          subtitle: const Text('Dihitung otomatis di jam (metode Kemenag RI), tetap jalan tanpa HP'),
          value: cfg.pen,
          onChanged: (v) => setState(() => cfg.pen = v),
        ),
        DropdownButtonFormField<int>(
          value: cityIdx,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Kota'),
          items: [
            const DropdownMenuItem(value: -1, child: Text('Lainnya (isi koordinat manual)')),
            for (var i = 0; i < cities.length; i++) DropdownMenuItem(value: i, child: Text(cities[i].name)),
          ],
          onChanged: (v) => setState(() {
            if (v == null || v < 0) {
              if (cityIdx >= 0) cfg.city = 'Lokasi saya';
              return;
            }
            cfg.city = cities[v].name;
            cfg.lat = cities[v].lat;
            cfg.lon = cities[v].lon;
            _syncCoordFields();
          }),
        ),
        Row(children: [
          Expanded(
            child: TextField(
              controller: latCtl,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              decoration: const InputDecoration(labelText: 'Lintang (lat)', helperText: 'Selatan = minus'),
              onChanged: (t) {
                final v = double.tryParse(t.replaceAll(',', '.'));
                if (v != null) cfg.lat = v;
                if (cityIdx >= 0 && v != null && v != cities[cityIdx].lat) setState(() => cfg.city = 'Lokasi saya');
              },
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: lonCtl,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              decoration: const InputDecoration(labelText: 'Bujur (lon)', helperText: 'Indonesia ±95 s/d 141'),
              onChanged: (t) {
                final v = double.tryParse(t.replaceAll(',', '.'));
                if (v != null) cfg.lon = v;
                if (cityIdx >= 0 && v != null && v != cities[cityIdx].lon) setState(() => cfg.city = 'Lokasi saya');
              },
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Text('Zona waktu: ikut HP, ${_tzText()} (dikirim otomatis saat tersambung)',
            style: const TextStyle(fontSize: 12)),
      ]),
      _section('Jadwal hari ini (dari jam)', Icons.schedule, Colors.teal, [
        if (todayTimes.length == 7)
          for (var i = 0; i < 7; i++)
            Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: i == _nextPrayer() ? prayerColors[i].withOpacity(0.15) : null,
                borderRadius: BorderRadius.circular(12),
                border: i == _nextPrayer() ? Border.all(color: prayerColors[i], width: 1.5) : null,
              ),
              child: Row(children: [
                colorIcon(prayerIcons[i], prayerColors[i], size: 18),
                const SizedBox(width: 12),
                Expanded(child: Text(prayerNames[i], style: const TextStyle(fontSize: 16))),
                if (i == _nextPrayer())
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text('berikutnya', style: TextStyle(fontSize: 12, color: prayerColors[i])),
                  ),
                Text(hhmm(todayTimes[i]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ]),
            )
        else
          const Text('Aktifkan jadwal sholat lalu tekan "Kirim & Simpan" untuk melihat jadwal.'),
      ]),
      _section('Bunyi buzzer', Icons.notifications_active, Colors.orange, [
        const Text('Bunyikan buzzer saat masuk waktu:'),
        Wrap(spacing: 6, children: [
          for (var i = 0; i < 7; i++)
            FilterChip(
              label: Text(prayerNames[i]),
              selected: cfg.pbz & (1 << i) != 0,
              onSelected: (v) => setState(() => cfg.pbz = v ? (cfg.pbz | (1 << i)) : (cfg.pbz & ~(1 << i))),
            ),
        ]),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          value: const [0, 5, 10, 15, 20, 30].contains(cfg.prem) ? cfg.prem : 0,
          decoration: const InputDecoration(labelText: 'Pengingat sebelum waktu sholat'),
          items: const [
            DropdownMenuItem(value: 0, child: Text('Mati')),
            DropdownMenuItem(value: 5, child: Text('5 menit sebelum')),
            DropdownMenuItem(value: 10, child: Text('10 menit sebelum')),
            DropdownMenuItem(value: 15, child: Text('15 menit sebelum')),
            DropdownMenuItem(value: 20, child: Text('20 menit sebelum')),
            DropdownMenuItem(value: 30, child: Text('30 menit sebelum')),
          ],
          onChanged: (v) => setState(() => cfg.prem = v ?? 0),
        ),
        const SizedBox(height: 8),
        Text('Lama bunyi & tampilan saat masuk waktu: ${cfg.pdur} detik'),
        Slider(value: cfg.pdur.clamp(10, 300).toDouble(), min: 10, max: 300, divisions: 29,
            onChanged: (v) => setState(() => cfg.pdur = v.round())),
      ]),
      Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: ExpansionTile(
          title: const Text('Koreksi waktu (menit)'),
          subtitle: const Text('Jika ingin menyamakan dengan jadwal masjid setempat'),
          children: [
            for (var i = 0; i < 7; i++)
              ListTile(
                dense: true,
                title: Text(prayerNames[i]),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () => setState(() => cfg.padj[i] = max(-30, cfg.padj[i] - 1)),
                  ),
                  SizedBox(
                    width: 36,
                    child: Text(cfg.padj[i] > 0 ? '+${cfg.padj[i]}' : '${cfg.padj[i]}', textAlign: TextAlign.center),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: () => setState(() => cfg.padj[i] = min(30, cfg.padj[i] + 1)),
                  ),
                ]),
              ),
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Tip: tambahkan "Jadwal sholat" atau "Hitung mundur sholat" ke playlist di tab Tampilan '
          'agar jadwal ikut berjalan di layar.',
          style: TextStyle(fontSize: 12),
        ),
      ),
    ]);
  }

  // ------------------------------------------------------------ TAB 3: alarm
  Widget _tabAlarm() => ListView(padding: const EdgeInsets.only(bottom: 16), children: [
        _section('Buzzer', Icons.volume_up, Colors.pink, [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Buzzer aktif'),
            subtitle: const Text('Matikan untuk mode senyap (tulisan tetap tampil)'),
            value: cfg.bz,
            onChanged: (v) => setState(() => cfg.bz = v),
          ),
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: connected ? () => _send({'cmd': 'buzz'}) : null,
              icon: const Icon(Icons.volume_up),
              label: const Text('Tes buzzer'),
            ),
            OutlinedButton.icon(
              onPressed: connected ? () => _send({'cmd': 'stop'}) : null,
              icon: const Icon(Icons.notifications_off),
              label: const Text('Matikan bunyi'),
            ),
          ]),
        ]),
        _section('Alarm', Icons.alarm, Colors.red, [
          if (cfg.al.isEmpty) const Text('Belum ada alarm.'),
          for (var i = 0; i < cfg.al.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: colorIcon(Icons.alarm, cfg.al[i].en ? Colors.red : Colors.grey),
              title: Text(hhmm(cfg.al[i].h * 60 + cfg.al[i].m), style: const TextStyle(fontSize: 22)),
              subtitle: Text(cfg.al[i].s.isEmpty ? cfg.al[i].daysText : '${codeToEmoji(cfg.al[i].s)} • ${cfg.al[i].daysText}'),
              onTap: () => _editAlarm(cfg.al[i]),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Switch(value: cfg.al[i].en, onChanged: (v) => setState(() => cfg.al[i].en = v)),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => setState(() => cfg.al.removeAt(i)),
                ),
              ]),
            ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: cfg.al.length < maxAlarms ? () => _editAlarm(null) : null,
            icon: const Icon(Icons.add_alarm),
            label: Text('Tambah alarm (${cfg.al.length}/$maxAlarms)'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Alarm berhenti otomatis setelah lama bunyi habis, atau tekan tombol di jam / "Matikan bunyi".',
            style: TextStyle(fontSize: 12),
          ),
        ]),
        const SizedBox(height: 8),
        const CreditFooter(),
      ]);

  @override
  Widget build(BuildContext context) {
    final name = widget.device.platformName.isEmpty ? kDeviceName : widget.device.platformName;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          flexibleSpace: gradientBar(),
          title: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/logo.png', width: 32, height: 32),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
          ]),
          actions: [
            if (!connected && !busy)
              IconButton(onPressed: _connect, icon: const Icon(Icons.refresh), tooltip: 'Hubungkan ulang'),
            if (connected) IconButton(onPressed: _readCfg, icon: const Icon(Icons.download), tooltip: 'Baca dari jam'),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(76),
            child: Column(children: [
              const TabBar(
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                indicatorColor: Colors.white,
                indicatorWeight: 3,
                tabs: [
                  Tab(icon: Icon(Icons.palette), text: 'Tampilan'),
                  Tab(icon: Icon(Icons.mosque), text: 'Sholat'),
                  Tab(icon: Icon(Icons.alarm), text: 'Alarm'),
                ],
              ),
              SizedBox(height: 4, child: busy ? const LinearProgressIndicator() : null),
            ]),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: kBlue,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(52),
              ),
              onPressed: connected && !busy ? _save : null,
              icon: const Icon(Icons.send_to_mobile),
              label: const Text('Kirim & Simpan ke Jam'),
            ),
          ),
        ),
        body: TabBarView(children: [_tabTampilan(), _tabSholat(), _tabAlarm()]),
      ),
    );
  }
}
