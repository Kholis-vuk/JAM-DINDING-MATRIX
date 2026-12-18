import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import 'models.dart';

void main() => runApp(const JamApp());

class JamApp extends StatelessWidget {
  const JamApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Jam Matriks',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.red, brightness: Brightness.dark),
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

  Future<void> _scan() async {
    try {
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        try {
          await FlutterBluePlus.turnOn();
        } catch (_) {}
      }
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 6));
    } catch (e) {
      _snack('Gagal memindai: $e');
    }
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  String _name(ScanResult r) =>
      r.device.platformName.isNotEmpty ? r.device.platformName : r.advertisementData.advName;

  @override
  void dispose() {
    _resSub?.cancel();
    _scanSub?.cancel();
    FlutterBluePlus.stopScan();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = results.where((r) => _name(r).isNotEmpty).toList()
      ..sort((a, b) {
        final ja = _name(a).contains(kDeviceName) ? 0 : 1;
        final jb = _name(b).contains(kDeviceName) ? 0 : 1;
        return ja != jb ? ja - jb : b.rssi - a.rssi;
      });
    return Scaffold(
      appBar: AppBar(title: const Text('Cari Jam Matriks')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: scanning ? FlutterBluePlus.stopScan : _scan,
        icon: Icon(scanning ? Icons.stop : Icons.search),
        label: Text(scanning ? 'Berhenti' : 'Pindai'),
      ),
      body: Column(children: [
        if (scanning) const LinearProgressIndicator(),
        Expanded(
          child: list.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Belum ada perangkat.\nPastikan jam menyala dan Bluetooth + Lokasi HP aktif.',
                      textAlign: TextAlign.center),
                ))
              : ListView(
                  children: list.map((r) {
                    final isJam = _name(r).contains(kDeviceName);
                    return ListTile(
                      leading: Icon(isJam ? Icons.grid_on : Icons.bluetooth,
                          color: isJam ? Theme.of(context).colorScheme.primary : null),
                      title: Text(_name(r)),
                      subtitle: Text('${r.device.remoteId}  •  ${r.rssi} dBm'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await FlutterBluePlus.stopScan();
                        if (!context.mounted) return;
                        Navigator.push(context, MaterialPageRoute(builder: (_) => DevicePage(device: r.device)));
                      },
                    );
                  }).toList(),
                ),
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
  BluetoothCharacteristic? rx, tx;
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
      for (final s in services) {
        if (s.uuid != kSvc) continue;
        for (final c in s.characteristics) {
          if (c.uuid == kRx) rx = c;
          if (c.uuid == kTx) tx = c;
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
    final t = asciiOnly(msgCtl.text).trim();
    if (t.isEmpty) return;
    final r = await _send({'cmd': 'msg', 's': t});
    if (r?['ok'] == true) _snack('Pesan dikirim');
  }

  // ------------------------------------------------------------ editor playlist
  Future<void> _editSlot(Slot? original) async {
    final s = original?.copy() ?? Slot(t: 2, d: 1, s: 'Halo!');
    final textCtl = TextEditingController(text: s.s);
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
              if (s.t == 2)
                TextField(
                  controller: textCtl,
                  maxLength: maxText,
                  decoration: const InputDecoration(
                      labelText: 'Teks', helperText: 'Huruf/angka biasa saja (tanpa emoji)'),
                ),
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
                s.s = asciiOnly(textCtl.text);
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
    final labelCtl = TextEditingController(text: a.s);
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
                a.s = asciiOnly(labelCtl.text);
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
  Widget _section(String title, List<Widget> children) => Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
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
        _section('Status', [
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
        _section('Tampilan', [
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
        _section('Mode malam', [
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
        _section('Pesan cepat', [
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
        _section('Urutan tampilan (playlist)', [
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
                  leading: Icon(slotIcons[cfg.sl[i].t.clamp(0, slotIcons.length - 1)]),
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
      _section('Jadwal sholat', [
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
      _section('Jadwal hari ini (dari jam)', [
        if (todayTimes.length == 7)
          Table(
            columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(1)},
            children: [
              for (var i = 0; i < 7; i++)
                TableRow(children: [
                  Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(prayerNames[i])),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(hhmm(todayTimes[i]), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ]),
            ],
          )
        else
          const Text('Aktifkan jadwal sholat lalu tekan "Kirim & Simpan" untuk melihat jadwal.'),
      ]),
      _section('Bunyi buzzer', [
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
        _section('Buzzer', [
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
        _section('Alarm', [
          if (cfg.al.isEmpty) const Text('Belum ada alarm.'),
          for (var i = 0; i < cfg.al.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.alarm),
              title: Text(hhmm(cfg.al[i].h * 60 + cfg.al[i].m), style: const TextStyle(fontSize: 22)),
              subtitle: Text(cfg.al[i].s.isEmpty ? cfg.al[i].daysText : '${cfg.al[i].s} • ${cfg.al[i].daysText}'),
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
      ]);

  @override
  Widget build(BuildContext context) {
    final name = widget.device.platformName.isEmpty ? kDeviceName : widget.device.platformName;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(name),
          actions: [
            if (!connected && !busy)
              IconButton(onPressed: _connect, icon: const Icon(Icons.refresh), tooltip: 'Hubungkan ulang'),
            if (connected) IconButton(onPressed: _readCfg, icon: const Icon(Icons.download), tooltip: 'Baca dari jam'),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(52),
            child: Column(children: [
              const TabBar(tabs: [
                Tab(text: 'Tampilan'),
                Tab(text: 'Sholat'),
                Tab(text: 'Alarm'),
              ]),
              SizedBox(height: 4, child: busy ? const LinearProgressIndicator() : null),
            ]),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              onPressed: connected && !busy ? _save : null,
              icon: const Icon(Icons.save),
              label: const Text('Kirim & Simpan ke Jam'),
            ),
          ),
        ),
        body: TabBarView(children: [_tabTampilan(), _tabSholat(), _tabAlarm()]),
      ),
    );
  }
}
