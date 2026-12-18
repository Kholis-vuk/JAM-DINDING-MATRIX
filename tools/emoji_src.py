"""Sumber tunggal daftar emoji LED.
Jalankan:  python3 tools/emoji_src.py
-> menulis firmware/JamMatriks/emoji.h dan app/lib/emoji_list.dart (selalu sinkron).
Tiap emoji: (kode, emoji utama di HP, [emoji lain yang ikut dikenali], 8 baris gambar).
'X' = titik menyala. Lebar maksimal 8 kolom.
"""
import os

E = [
 ("love", "❤️", ["❤", "♥", "💖", "💕", "😍", "🥰", "💗", "💓"], [
  ".XX.XX.", "XXXXXXX", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X...", "......."]),
 ("hatipatah", "💔", [], [
  ".XX.XX.", "XXX.XXX", "XXX.XXX", "XX.XXXX", ".XX.XX.", "..X.X..", "...X...", "......."]),
 ("senyum", "😀", ["😃", "😄", "😊", "🙂", "😁", "☺"], [
  "..XXXX..", ".X....X.", "X.X..X.X", "X......X", "X.X..X.X", "X..XX..X", ".X....X.", "..XXXX.."]),
 ("tertawa", "😂", ["🤣", "😆"], [
  "..XXXX..", ".X....X.", "XX.XX.XX", "X......X", "XXXXXXXX", "X.XXXX.X", ".X.XX.X.", "..XXXX.."]),
 ("kedip", "😉", ["😜"], [
  "..XXXX..", ".X....X.", "X.X.XX.X", "X......X", "X.X..X.X", "X..XX..X", ".X....X.", "..XXXX.."]),
 ("keren", "😎", [], [
  "..XXXX..", ".X....X.", "XXXXXXXX", "XXX..XXX", "X......X", "X.X..X.X", ".X.XX.X.", "..XXXX.."]),
 ("cium", "😘", ["😚", "💋"], [
  "..XXXX..", ".X....X.", "X.X.XX.X", "X......X", "X..X...X", "X...X..X", ".X.X..X.", "..XXXX.."]),
 ("sedih", "😢", ["😭", "😞", "☹", "🙁", "😔"], [
  "..XXXX..", ".X....X.", "X.X..X.X", "X......X", "X..XX..X", "X.X..X.X", ".X....X.", "..XXXX.."]),
 ("kaget", "😮", ["😲", "😱", "😯"], [
  "..XXXX..", ".X....X.", "X.X..X.X", "X......X", "X..XX..X", "X.X..X.X", ".X.XX.X.", "..XXXX.."]),
 ("marah", "😠", ["😡", "🤬"], [
  "..XXXX..", ".X....X.", "XXX..XXX", "X......X", "X..XX..X", "X.X..X.X", ".X....X.", "..XXXX.."]),
 ("tengkorak", "💀", ["☠"], [
  ".XXXXX.", "XXXXXXX", "X..X..X", "X..X..X", "XXXXXXX", ".XX.XX.", ".XXXXX.", ".X.X.X."]),
 ("alien", "👽", ["👾"], [
  "..XXX..", ".XXXXX.", "XXXXXXX", "X..X..X", "XX.X.XX", ".XXXXX.", "..XXX..", "...X..."]),
 ("jempol", "👍", ["👌"], [
  "...XX..", "...XX..", "..XX...", "XXXXXX.", "XXXXXXX", "XXXXXX.", "XXXXXXX", "XXXXXX."]),
 ("bintang", "⭐", ["🌟", "✨"], [
  "...X...", "..XXX..", "XXXXXXX", ".XXXXX.", "..XXX..", ".XX.XX.", "XX...XX", "......."]),
 ("bulan", "🌙", ["☪", "🌛", "🌜"], [
  "..XXX", ".XX..", "XX...", "XX...", "XX...", ".XX..", "..XXX", "....."]),
 ("matahari", "☀️", ["☀", "🌞"], [
  "X..X..X", ".X.X.X.", "..XXX..", "XXXXXXX", "..XXX..", ".X.X.X.", "X..X..X", "......."]),
 ("awan", "☁️", ["☁", "⛅"], [
  "........", "...XX...", "..XXXX..", ".XXXXXX.", "XXXXXXXX", "XXXXXXXX", ".XXXXXX.", "........"]),
 ("hujan", "🌧️", ["🌧", "🌦"], [
  "..XXX...", ".XXXXX..", "XXXXXXX.", "XXXXXXXX", "........", ".X..X..X", "X..X..X.", "........"]),
 ("petir", "⚡", [], [
  "...XXX", "..XXX.", ".XXX..", "XXXXXX", "..XXX.", ".XXX..", ".XX...", ".X...."]),
 ("salju", "❄️", ["❄", "☃"], [
  "...X...", "X.XXX.X", ".X.X.X.", "XXXXXXX", ".X.X.X.", "X.XXX.X", "...X...", "......."]),
 ("payung", "☔", ["☂", "🌂"], [
  "...X...", ".XXXXX.", "XXXXXXX", "X..X..X", "...X...", "...X...", ".X.X...", "..X...."]),
 ("api", "🔥", [], [
  "...X...", "..XX...", "..XX.X.", ".XXX.X.", ".XXXXXX", "XXX.XXX", "XX...XX", ".XXXXX."]),
 ("bunga", "🌸", ["🌹", "🌺", "🌼", "🌷", "💐"], [
  "..XXX..", "XX.X.XX", "XXX.XXX", ".XXXXX.", "..XXX..", "...X...", ".XXX...", "...X..."]),
 ("pohon", "🌳", ["🌲", "🌴", "🌱"], [
  "..XXX..", ".XXXXX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "...X...", "...X...", ".XXXXX."]),
 ("kucing", "🐱", ["🐈"], [
  "X.....X", "XX...XX", "XXXXXXX", "X.XXX.X", "XXXXXXX", "XXX.XXX", ".XXXXX.", "..XXX.."]),
 ("ikan", "🐟", ["🐠"], [
  "........", "..XXXX.X", ".X.XXXXX", "XXXXXXX.", "XXXXXXX.", ".XXXXXXX", "..XXXX.X", "........"]),
 ("burung", "🐦", ["🕊"], [
  "........", ".XXX....", "X.XXX...", ".XXXXX.X", "..XXXXXX", "..XXXXX.", "...X.X..", "........"]),
 ("apel", "🍎", ["🍏"], [
  "...X...", "..X....", ".XX.XX.", "XXXXXXX", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..X.X.."]),
 ("kopi", "☕", ["🍵"], [
  ".X..X...", "X..X....", ".X..X...", "XXXXXXX.", "XXXXXX.X", "XXXXXX.X", ".XXXXXX.", "..XXXX.."]),
 ("ultah", "🎂", ["🎉"], [
  ".X.X.X.", ".X.X.X.", "XXXXXXX", "X.X.X.X", "XXXXXXX", "X.....X", "XXXXXXX", "......."]),
 ("kado", "🎁", [], [
  ".XX..XX.", "...XX...", "XXXXXXXX", "X..XX..X", "XXXXXXXX", "X..XX..X", "X..XX..X", "XXXXXXXX"]),
 ("balon", "🎈", [], [
  ".XXXX.", "XXXXXX", "XXXXXX", "XXXXXX", ".XXXX.", "..XX..", "...X..", "..X..."]),
 ("trofi", "🏆", ["🥇"], [
  ".XXXXXX.", "XXXXXXXX", "X.XXXX.X", ".XXXXXX.", "..XXXX..", "...XX...", "..XXXX..", ".XXXXXX."]),
 ("bola", "⚽", [], [
  "..XXXX..", ".X.XX.X.", "X..XX..X", "XXX..XXX", "XXX..XXX", "X..XX..X", ".X.XX.X.", "..XXXX.."]),
 ("musik", "🎵", ["🎶"], [
  "..XXXXX", "..X...X", "..X...X", "..X...X", ".XX..XX", "XXX.XXX", ".X...X.", "......."]),
 ("masjid", "🕌", ["🕋"], [
  "...X...", "...X...", "..XXX..", ".XXXXX.", "XXXXXXX", "X.XXX.X", "X.X.X.X", "XXXXXXX"]),
 ("bendera", "🇮🇩", ["🚩"], [
  "X.......", "XXXXXXXX", "XXXXXXXX", "XXXXXXXX", "X......X", "X......X", "XXXXXXXX", "X......."]),
 ("rumah", "🏠", ["🏡"], [
  "...XX...", "..XXXX..", ".XXXXXX.", "XXXXXXXX", ".X....X.", ".X.XX.X.", ".X.XX.X.", ".XXXXXX."]),
 ("mobil", "🚗", ["🚙", "🚕"], [
  "........", "..XXXX..", ".X.X..X.", "XXXXXXXX", "XXXXXXXX", "XXXXXXXX", ".XX..XX.", "........"]),
 ("pesawat", "✈️", ["✈", "🛫"], [
  "...X....", "...XX...", "X..XX...", "XXXXXXXX", "XXXXXXX.", "X..XX...", "...XX...", "...X...."]),
 ("alarm", "⏰", ["⏱", "🕐"], [
  "XX...XX", "X.XXX.X", ".X.X.X.", "X..X..X", "X..XX.X", "X.....X", ".X...X.", "..XXX.."]),
 ("lonceng", "🔔", ["📢"], [
  "...X...", "..XXX..", ".XXXXX.", ".XXXXX.", ".XXXXX.", "XXXXXXX", ".......", "...X..."]),
 ("telepon", "📞", ["☎", "📱"], [
  "XX.....", "XXX....", ".XX....", ".XX....", "..XX...", "...XX.X", "....XXX", ".....XX"]),
 ("surat", "✉️", ["✉", "📩", "📧"], [
  "........", "XXXXXXXX", "XX....XX", "X.X..X.X", "X..XX..X", "X......X", "XXXXXXXX", "........"]),
 ("lampu", "💡", [], [
  ".XXXX.", "XXXXXX", "XXXXXX", "XXXXXX", ".XXXX.", "..XX..", ".XXXX.", "..XX.."]),
 ("uang", "💰", ["💵", "💲"], [
  "..X..", ".XXXX", "X.X..", ".XXX.", "..X.X", "XXXX.", "..X..", "....."]),
 ("baterai", "🔋", [], [
  "........", "XXXXXXX.", "X.....X.", "X.XXX.XX", "X.XXX.XX", "X.....X.", "XXXXXXX.", "........"]),
 ("sinyal", "📶", [], [
  "......X", "....X.X", "....X.X", "..X.X.X", "..X.X.X", "X.X.X.X", "X.X.X.X", "......."]),
 ("centang", "✅", ["✔️", "✔", "☑"], [
  "........", ".......X", "......XX", "X....XX.", "XX..XX..", ".XXXX...", "..XX....", "........"]),
 ("silang", "❌", ["✖", "❎"], [
  "X.....X", "XX...XX", ".XX.XX.", "..XXX..", ".XX.XX.", "XX...XX", "X.....X", "......."]),
 ("tanya", "❓", ["❔"], [
  ".XXX.", "XX.XX", "...XX", "..XX.", "..X..", ".....", "..X..", "....."]),
 ("seru", "❗", ["❕", "‼"], [
  "XX", "XX", "XX", "XX", "XX", "..", "XX", ".."]),
 ("panah", "➡️", ["➡", "→", "▶"], [
  "....X...", "....XX..", "....XXX.", "XXXXXXXX", "....XXX.", "....XX..", "....X...", "........"]),
 ("kiri", "⬅️", ["⬅", "←", "◀"], [
  "...X....", "..XX....", ".XXX....", "XXXXXXXX", ".XXX....", "..XX....", "...X....", "........"]),
 ("atas", "⬆️", ["⬆", "↑"], [
  "...X...", "..XXX..", ".XXXXX.", "XXXXXXX", "...X...", "...X...", "...X...", "...X..."]),
 ("bawah", "⬇️", ["⬇", "↓"], [
  "...X...", "...X...", "...X...", "...X...", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."]),
]

# ---- pemeriksaan
names = set()
seen = set()
for n, main, alts, rows in E:
    assert len(n) <= 10 and n.isalpha() and n not in names, n
    names.add(n)
    assert len(rows) == 8, n
    for em in [main] + alts:
        assert em not in seen, ('emoji ganda', em, n)
        seen.add(em)
    w = len(rows[0]); assert w <= 8 and all(len(r) == w for r in rows), n
assert len(E) <= 120

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# ---- firmware
h = ['// Emoji LED 8x8 untuk teks berjalan. FILE INI DIBUAT OTOMATIS oleh tools/emoji_src.py',
     '// Di teks ditulis sebagai kode, misal ":love:" (aplikasi HP mengubah emoji otomatis).',
     '#pragma once', '#include <Arduino.h>', '',
     'struct Emoji { const char *name; const char *rows[8]; };', '', 'const Emoji EMOJIS[] = {']
for n, main, alts, rows in E:
    h.append('  {"%s", {%s}},' % (n, ', '.join('"%s"' % r for r in rows)))
h += ['};', 'const uint8_t N_EMOJI = sizeof(EMOJIS) / sizeof(EMOJIS[0]);',
      '#define EMOJI_BASE 0x80   // kode karakter pertama untuk emoji di font Parola', '']
tail = open(os.path.join(root, 'tools/emoji_tail.h')).read()
open(os.path.join(root, 'firmware/JamMatriks/emoji.h'), 'w').write('\n'.join(h) + '\n' + tail)

# ---- aplikasi
def q(s): return "'" + s.replace("\\", "\\\\").replace("'", "\\'") + "'"
d = ['// FILE INI DIBUAT OTOMATIS oleh tools/emoji_src.py — jangan diedit manual.',
     '/// [kode, emoji utama, emoji lain yang ikut diubah ke kode ini]',
     'const ledEmojis = <List<Object>>[']
for n, main, alts, rows in E:
    d.append('  [%s, %s, <String>[%s]],' % (q(n), q(main), ', '.join(q(a) for a in alts)))
d.append('];')
open(os.path.join(root, 'app/lib/emoji_list.dart'), 'w').write('\n'.join(d) + '\n')
print(len(E), 'emoji ditulis')
