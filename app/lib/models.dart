import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'emoji_list.dart';
export 'emoji_list.dart';

// UUID Nordic UART Service (sama dengan firmware)
final Guid kSvc = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
final Guid kRx = Guid('6e400002-b5a3-f393-e0a9-e50e24dcca9e');
final Guid kTx = Guid('6e400003-b5a3-f393-e0a9-e50e24dcca9e');
const String kDeviceName = 'JamMatriks';
final Guid kOta = Guid('6e400004-b5a3-f393-e0a9-e50e24dcca9e'); // data update firmware

/// Repo GitHub tempat file firmware dirilis (GitHub Releases)
const String kRepo = 'Kholis-vuk/JAM-DINDING-MATRIX';

const slotTypes = ['Jam', 'Tanggal', 'Teks berjalan', 'Animasi', 'Jadwal sholat', 'Hitung mundur sholat'];
const slotIcons = [
  Icons.access_time, Icons.calendar_today, Icons.text_fields,
  Icons.auto_awesome, Icons.mosque, Icons.hourglass_bottom
];
const effects = [
  'Geser ke kiri', 'Geser ke kanan', 'Geser ke atas', 'Geser ke bawah', 'Wipe',
  'Membuka', 'Tirai', 'Larut', 'Iris', 'Jaring', 'Pudar', 'Tumbuh', 'Pindai', 'Acak', 'Langsung'
];
const anims = [
  'Hujan', 'Bintang berkelip', 'Gelombang', 'Bola memantul',
  'Game of Life', 'Scanner', 'Kotak riak', 'Hati berdetak'
];
const clockStyles = ['HH:MM besar', 'HH:MM + bar detik', 'HH:MM:SS kecil'];
const prayerNames = ['Imsak', 'Subuh', 'Terbit', 'Dzuhur', 'Ashar', 'Maghrib', 'Isya'];
const dayNames = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
const maxSlots = 10;
const maxText = 120;
const maxAlarms = 6;

class City {
  final String name;
  final double lat, lon;
  const City(this.name, this.lat, this.lon);
}

const cities = [
  City('Banda Aceh', 5.5483, 95.3238), City('Medan', 3.5952, 98.6722),
  City('Padang', -0.9471, 100.4172), City('Pekanbaru', 0.5071, 101.4478),
  City('Batam', 1.0456, 104.0305), City('Jambi', -1.6101, 103.6131),
  City('Palembang', -2.9761, 104.7754), City('Bengkulu', -3.8004, 102.2655),
  City('Bandar Lampung', -5.3971, 105.2668), City('Pangkal Pinang', -2.1291, 106.1090),
  City('Serang', -6.1200, 106.1503), City('Tangerang', -6.1781, 106.6300),
  City('Jakarta', -6.2088, 106.8456), City('Bogor', -6.5971, 106.8060),
  City('Depok', -6.4025, 106.7942), City('Bekasi', -6.2383, 106.9756),
  City('Bandung', -6.9175, 107.6191), City('Cirebon', -6.7320, 108.5523),
  City('Tasikmalaya', -7.3274, 108.2207), City('Purwokerto', -7.4245, 109.2302),
  City('Semarang', -6.9667, 110.4167), City('Solo', -7.5755, 110.8243),
  City('Yogyakarta', -7.7956, 110.3695), City('Madiun', -7.6298, 111.5239),
  City('Kediri', -7.8480, 112.0178), City('Surabaya', -7.2575, 112.7521),
  City('Malang', -7.9666, 112.6326), City('Jember', -8.1724, 113.7000),
  City('Pontianak', -0.0263, 109.3425), City('Palangkaraya', -2.2161, 113.9135),
  City('Banjarmasin', -3.3186, 114.5944), City('Balikpapan', -1.2379, 116.8529),
  City('Samarinda', -0.5022, 117.1536), City('Denpasar', -8.6705, 115.2126),
  City('Mataram', -8.5833, 116.1167), City('Kupang', -10.1772, 123.6070),
  City('Makassar', -5.1477, 119.4327), City('Palu', -0.8917, 119.8707),
  City('Kendari', -3.9985, 122.5129), City('Gorontalo', 0.5435, 123.0568),
  City('Manado', 1.4748, 124.8421), City('Ambon', -3.6954, 128.1814),
  City('Ternate', 0.7893, 127.3842), City('Sorong', -0.8762, 131.2558),
  City('Jayapura', -2.5337, 140.7181), City('Merauke', -8.4932, 140.4018),
];

int toInt(dynamic v, int def) => v is num ? v.toInt() : def;
double toDouble(dynamic v, double def) => v is num ? v.toDouble() : def;
bool toBool(dynamic v, bool def) => v is bool ? v : (v is num ? v != 0 : def);
/// Daftar emoji LED ada di emoji_list.dart (dibuat otomatis oleh tools/emoji_src.py)

/// Ubah emoji HP menjadi kode ":nama:" yang dimengerti jam
String emojiToCode(String s) {
  for (final e in ledEmojis) {
    final code = ':${e[0]}:';
    s = s.replaceAll(e[1] as String, code);
    for (final alt in e[2] as List<String>) {
      s = s.replaceAll(alt, code);
    }
  }
  return s;
}

/// Kebalikannya, untuk ditampilkan di aplikasi
String codeToEmoji(String s) {
  for (final e in ledEmojis) {
    s = s.replaceAll(':${e[0]}:', e[1] as String);
  }
  return s;
}

/// Teks yang aman untuk jam: emoji -> kode, sisanya hanya huruf/angka biasa
String asciiOnly(String s) =>
    String.fromCharCodes(emojiToCode(s).runes.where((c) => c >= 32 && c < 127));
String hhmm(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

class Slot {
  int t, d, e, sp, a;
  bool en;
  String s;
  Slot({this.t = 0, this.d = 10, this.e = 0, this.sp = 40, this.a = 0, this.en = true, this.s = ''});

  factory Slot.fromJson(Map<String, dynamic> j) => Slot(
        t: toInt(j['t'], 0),
        d: toInt(j['d'], 10),
        e: toInt(j['e'], 0),
        sp: toInt(j['sp'], 40),
        a: toInt(j['a'], 0),
        en: toBool(j['en'], true),
        s: (j['s'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {'t': t, 'd': d, 'e': e, 'sp': sp, 'a': a, 'en': en, 's': s};
  Slot copy() => Slot.fromJson(toJson());

  /// Jenis yang berupa teks berjalan (punya efek & jumlah ulangan)
  bool get isTextLike => t == 1 || t == 2 || t == 4 || t == 5;

  String get title {
    if (t == 2) return s.isEmpty ? '(teks kosong)' : codeToEmoji(s);
    if (t == 3) return 'Animasi: ${anims[a.clamp(0, anims.length - 1)]}';
    return slotTypes[t.clamp(0, slotTypes.length - 1)];
  }

  String get subtitle {
    if (t == 0) return 'Tampil $d detik';
    if (isTextLike) return '${effects[e.clamp(0, effects.length - 1)]} • ${d}x • kecepatan $sp ms';
    return 'Tampil $d detik • kecepatan $sp ms';
  }
}

class Alarm {
  bool en;
  int h, m, dy, d;
  String s;
  Alarm({this.en = true, this.h = 5, this.m = 0, this.dy = 0, this.d = 60, this.s = ''});

  factory Alarm.fromJson(Map<String, dynamic> j) => Alarm(
        en: toBool(j['en'], true),
        h: toInt(j['h'], 5),
        m: toInt(j['m'], 0),
        dy: toInt(j['dy'], 0),
        d: toInt(j['d'], 60),
        s: (j['s'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {'en': en, 'h': h, 'm': m, 'dy': dy, 'd': d, 's': s};
  Alarm copy() => Alarm.fromJson(toJson());

  String get daysText {
    if (dy == 0) return 'Sekali saja';
    if (dy == 127) return 'Setiap hari';
    if (dy == 62) return 'Senin - Jumat';
    final list = <String>[];
    for (var i = 0; i < 7; i++) {
      if (dy & (1 << i) != 0) list.add(dayNames[i]);
    }
    return list.join(', ');
  }
}

class Cfg {
  int br = 4, cs = 0, ns = 22, nd = 5, nbr = 0;
  bool h12 = false, bl = true, ne = false, nco = true;
  List<Slot> sl = [];

  bool bz = true;
  bool pen = false;
  double lat = -6.2088, lon = 106.8456;
  int tz = 420;
  String city = 'Jakarta';
  int pbz = 0x7A; // subuh, dzuhur, ashar, maghrib, isya
  int prem = 0, pdur = 60;
  List<int> padj = List<int>.filled(7, 0);
  List<Alarm> al = [];

  void load(Map<String, dynamic> j) {
    br = toInt(j['br'], br);
    cs = toInt(j['cs'], cs);
    ns = toInt(j['ns'], ns);
    nd = toInt(j['nd'], nd);
    nbr = toInt(j['nbr'], nbr);
    h12 = toBool(j['h12'], h12);
    bl = toBool(j['bl'], bl);
    ne = toBool(j['ne'], ne);
    nco = toBool(j['nco'], nco);
    if (j['sl'] is List) {
      sl = (j['sl'] as List).whereType<Map>().map((m) => Slot.fromJson(Map<String, dynamic>.from(m))).toList();
    }
    bz = toBool(j['bz'], bz);
    pen = toBool(j['pen'], pen);
    lat = toDouble(j['lat'], lat);
    lon = toDouble(j['lon'], lon);
    tz = toInt(j['tz'], tz);
    city = (j['city'] ?? city).toString();
    pbz = toInt(j['pbz'], pbz);
    prem = toInt(j['prem'], prem);
    pdur = toInt(j['pdur'], pdur);
    if (j['padj'] is List) {
      final l = j['padj'] as List;
      padj = List<int>.generate(7, (i) => i < l.length ? toInt(l[i], 0) : 0);
    }
    if (j['al'] is List) {
      al = (j['al'] as List).whereType<Map>().map((m) => Alarm.fromJson(Map<String, dynamic>.from(m))).toList();
    }
  }

  Map<String, dynamic> toJson() => {
        'br': br, 'h12': h12, 'cs': cs, 'bl': bl,
        'ne': ne, 'ns': ns, 'nd': nd, 'nbr': nbr, 'nco': nco,
        'sl': sl.map((s) => s.toJson()).toList(),
        'bz': bz, 'pen': pen, 'lat': lat, 'lon': lon, 'city': asciiOnly(city),
        'pbz': pbz, 'prem': prem, 'pdur': pdur, 'padj': padj,
        'al': al.map((a) => a.toJson()).toList(),
      };
}
