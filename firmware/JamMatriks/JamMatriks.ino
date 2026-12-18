/*
  JAM MATRIKS - ESP32-C3 SuperMini / ESP32 DevKit + MAX7219 4-in-1 + RTC DS1307
  Diatur lewat aplikasi Android via Bluetooth Low Energy (BLE).
  Pin otomatis menyesuaikan board (lihat config.h).

  Library (Arduino IDE > Library Manager):
    - MD_Parola       (majicDesigns)
    - MD_MAX72XX      (majicDesigns)
    - RTClib          (Adafruit)
    - ArduinoJson     (Benoit Blanchon) versi 6 atau 7
  Board ESP32-C3 SuperMini : "ESP32C3 Dev Module", USB CDC On Boot: Enabled
  Board ESP32 DevKit       : "ESP32 Dev Module"
  Keduanya -> Partition Scheme: "Minimal SPIFFS (1.9MB APP with OTA/190KB SPIFFS)"
              (wajib, agar firmware bisa di-update lewat aplikasi HP)
*/
#include <Arduino.h>
#include <SPI.h>
#include <Wire.h>
#include <MD_Parola.h>
#include <MD_MAX72xx.h>
#include <RTClib.h>
#include <Preferences.h>
#include <ArduinoJson.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include <Update.h>
#include "config.h"
#include "fonts.h"
#include "prayer.h"
#include "emoji.h"

// Kompatibel dengan ArduinoJson versi 6 maupun 7
#if ARDUINOJSON_VERSION_MAJOR >= 7
  #define JDOC(name) JsonDocument name
#else
  #define JDOC(name) DynamicJsonDocument name(8192)
#endif

#define COLS (MAX_DEVICES * 8)

// ---------------------------------------------------------------- objek
MD_Parola P(HARDWARE_TYPE, PIN_DIN, PIN_CLK, PIN_CS, MAX_DEVICES);
MD_MAX72XX *mx;
RTC_DS1307 rtc;
Preferences prefs;
// ---- update firmware lewat Bluetooth (OTA)
volatile bool otaActive = false, otaError = false;
volatile uint32_t otaSize = 0, otaWritten = 0;
uint32_t restartAt = 0;
bool rtcOk = false;
bool timeValid = false;                    // false = waktu belum pernah diset (tanpa RTC)
uint32_t softEpoch = 0, softEpochMs = 0;   // jam internal ESP32 (dipakai bila RTC tidak ada)

// ---------------------------------------------------------------- konfigurasi
enum SlotType : uint8_t { S_CLOCK = 0, S_DATE = 1, S_TEXT = 2, S_ANIM = 3, S_PRAYLIST = 4, S_PRAYNEXT = 5 };
#define N_SLOT_TYPES 6

struct Alarm {
  bool en;
  uint8_t h, m;
  uint8_t days;      // bit0 = Minggu ... bit6 = Sabtu. 0 = sekali saja
  uint16_t dur;      // lama bunyi (detik)
  char label[41];
};

struct Slot {
  uint8_t type;      // SlotType
  uint16_t dur;      // jam/animasi: detik, teks/tanggal: jumlah ulangan
  uint8_t eff;       // efek teks
  uint16_t speed;    // ms per langkah (kecil = cepat)
  uint8_t anim;      // id animasi
  bool en;           // aktif?
  char text[MAX_TEXT + 1];
};

struct Config {
  uint8_t bright;        // 0..15
  bool h12;              // format 12 jam
  uint8_t clockStyle;    // 0 besar, 1 besar + bar detik, 2 HH:MM:SS kecil
  bool blink;            // titik dua berkedip
  bool nightEn;          // mode malam
  uint8_t nightStart, nightEnd, nightBright;
  bool nightClockOnly;   // malam: tampilkan jam saja
  uint8_t nSlots;
  Slot slots[MAX_SLOTS];

  bool bzEn;             // buzzer aktif
  // ---- jadwal sholat
  bool prEn;
  float lat, lon;
  int16_t tz;            // zona waktu dalam menit (WIB 420, WITA 480, WIT 540)
  char city[32];
  uint8_t pbz;           // bit per waktu (0 imsak,1 subuh,2 terbit,3 dzuhur,4 ashar,5 maghrib,6 isya) -> bunyi
  uint8_t prem;          // pengingat X menit sebelum (0 = mati)
  uint16_t pdur;         // lama bunyi saat masuk waktu (detik)
  int8_t padj[prayer::COUNT];  // koreksi manual (menit)
  // ---- alarm
  uint8_t nAlarms;
  Alarm alarms[MAX_ALARMS];
} cfg;

const textEffect_t EFFECTS[] = {
  PA_SCROLL_LEFT, PA_SCROLL_RIGHT, PA_SCROLL_UP, PA_SCROLL_DOWN, PA_WIPE,
  PA_OPENING, PA_BLINDS, PA_DISSOLVE, PA_SLICE, PA_MESH, PA_FADE,
  PA_GROW_UP, PA_SCAN_HORIZ, PA_RANDOM, PA_PRINT
};
const uint8_t N_EFFECTS = sizeof(EFFECTS) / sizeof(EFFECTS[0]);
const uint8_t N_ANIMS = 8;

const char *HARI[]  = {"Minggu", "Senin", "Selasa", "Rabu", "Kamis", "Jumat", "Sabtu"};
const char *BULAN[] = {"Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli",
                       "Agustus", "September", "Oktober", "November", "Desember"};

// hapus karakter non-ASCII (font LED hanya ASCII)
void sanitize(char *s) {
  char *w = s;
  for (char *r = s; *r; r++) {
    uint8_t c = (uint8_t)*r;
    if (c >= 32 && c < 127) *w++ = *r;
  }
  *w = 0;
}

void setSlot(Slot &s, uint8_t type, uint16_t dur, uint8_t eff, uint16_t speed, uint8_t anim, const char *text) {
  s.type = type; s.dur = dur; s.eff = eff; s.speed = speed; s.anim = anim; s.en = true;
  strlcpy(s.text, text, MAX_TEXT + 1);
}

void setDefaults() {
  memset(&cfg, 0, sizeof(cfg));
  cfg.bright = 4; cfg.h12 = false; cfg.clockStyle = 0; cfg.blink = true;
  cfg.nightEn = false; cfg.nightStart = 22; cfg.nightEnd = 5; cfg.nightBright = 0;
  cfg.nightClockOnly = true;
  cfg.nSlots = 4;
  setSlot(cfg.slots[0], S_CLOCK, 15, 0, 40, 0, "");
  setSlot(cfg.slots[1], S_DATE, 1, 0, 40, 0, "");
  setSlot(cfg.slots[2], S_TEXT, 1, 0, 40, 0, "Selamat datang!");
  setSlot(cfg.slots[3], S_ANIM, 8, 0, 60, 2, "");

  cfg.bzEn = true;
  cfg.prEn = false;
  cfg.lat = -6.2088f; cfg.lon = 106.8456f; cfg.tz = 420;
  strlcpy(cfg.city, "Jakarta", sizeof(cfg.city));
  cfg.pbz = (1 << prayer::SUBUH) | (1 << prayer::DZUHUR) | (1 << prayer::ASHAR) |
            (1 << prayer::MAGHRIB) | (1 << prayer::ISYA);
  cfg.prem = 0; cfg.pdur = 60;
  cfg.nAlarms = 0;
}

int clampi(int v, int lo, int hi) { return v < lo ? lo : (v > hi ? hi : v); }

void cfgFromJson(JsonVariantConst j) {
  cfg.bright      = clampi(j["br"]  | (int)cfg.bright, 0, 15);
  cfg.h12         = j["h12"] | cfg.h12;
  cfg.clockStyle  = clampi(j["cs"]  | (int)cfg.clockStyle, 0, 2);
  cfg.blink       = j["bl"]  | cfg.blink;
  cfg.nightEn     = j["ne"]  | cfg.nightEn;
  cfg.nightStart  = clampi(j["ns"]  | (int)cfg.nightStart, 0, 23);
  cfg.nightEnd    = clampi(j["nd"]  | (int)cfg.nightEnd, 0, 23);
  cfg.nightBright = clampi(j["nbr"] | (int)cfg.nightBright, 0, 15);
  cfg.nightClockOnly = j["nco"] | cfg.nightClockOnly;

  JsonArrayConst sl = j["sl"];
  if (!sl.isNull()) {
    cfg.nSlots = 0;
    for (JsonObjectConst o : sl) {
      if (cfg.nSlots >= MAX_SLOTS) break;
      Slot &s = cfg.slots[cfg.nSlots++];
      s.type  = clampi(o["t"] | 0, 0, N_SLOT_TYPES - 1);
      s.dur   = clampi(o["d"] | 10, 1, 3600);
      s.eff   = clampi(o["e"] | 0, 0, N_EFFECTS - 1);
      s.speed = clampi(o["sp"] | 40, 5, 1000);
      s.anim  = clampi(o["a"] | 0, 0, N_ANIMS - 1);
      s.en    = o["en"] | true;
      strlcpy(s.text, o["s"] | "", MAX_TEXT + 1);
      sanitize(s.text);
    }
  }

  cfg.bzEn = j["bz"] | cfg.bzEn;
  cfg.prEn = j["pen"] | cfg.prEn;
  cfg.lat  = j["lat"] | cfg.lat;
  cfg.lon  = j["lon"] | cfg.lon;
  cfg.tz   = clampi(j["tz"] | (int)cfg.tz, -720, 840);
  if (!j["city"].isNull()) { strlcpy(cfg.city, j["city"] | "", sizeof(cfg.city)); sanitize(cfg.city); }
  cfg.pbz  = clampi(j["pbz"] | (int)cfg.pbz, 0, 127);
  cfg.prem = clampi(j["prem"] | (int)cfg.prem, 0, 60);
  cfg.pdur = clampi(j["pdur"] | (int)cfg.pdur, 3, 600);
  JsonArrayConst pa = j["padj"];
  if (!pa.isNull()) for (int i = 0; i < prayer::COUNT; i++) cfg.padj[i] = clampi(pa[i] | 0, -30, 30);

  JsonArrayConst al = j["al"];
  if (!al.isNull()) {
    cfg.nAlarms = 0;
    for (JsonObjectConst o : al) {
      if (cfg.nAlarms >= MAX_ALARMS) break;
      Alarm &a = cfg.alarms[cfg.nAlarms++];
      a.en   = o["en"] | true;
      a.h    = clampi(o["h"] | 6, 0, 23);
      a.m    = clampi(o["m"] | 0, 0, 59);
      a.days = clampi(o["dy"] | 0, 0, 127);
      a.dur  = clampi(o["d"] | 60, 3, 600);
      strlcpy(a.label, o["s"] | "", sizeof(a.label));
      sanitize(a.label);
    }
  }
}

void cfgToJson(JsonDocument &d) {
  d["br"] = cfg.bright; d["h12"] = cfg.h12; d["cs"] = cfg.clockStyle; d["bl"] = cfg.blink;
  d["ne"] = cfg.nightEn; d["ns"] = cfg.nightStart; d["nd"] = cfg.nightEnd;
  d["nbr"] = cfg.nightBright; d["nco"] = cfg.nightClockOnly;
  JsonArray sl = d.createNestedArray("sl");
  for (int i = 0; i < cfg.nSlots; i++) {
    Slot &s = cfg.slots[i];
    JsonObject o = sl.createNestedObject();
    o["t"] = s.type; o["d"] = s.dur; o["e"] = s.eff; o["sp"] = s.speed;
    o["a"] = s.anim; o["en"] = s.en; o["s"] = s.text;
  }
  d["bz"] = cfg.bzEn; d["pen"] = cfg.prEn; d["lat"] = cfg.lat; d["lon"] = cfg.lon;
  d["tz"] = cfg.tz; d["city"] = cfg.city; d["pbz"] = cfg.pbz; d["prem"] = cfg.prem;
  d["pdur"] = cfg.pdur;
  JsonArray pa = d.createNestedArray("padj");
  for (int i = 0; i < prayer::COUNT; i++) pa.add(cfg.padj[i]);
  JsonArray al = d.createNestedArray("al");
  for (int i = 0; i < cfg.nAlarms; i++) {
    Alarm &a = cfg.alarms[i];
    JsonObject o = al.createNestedObject();
    o["en"] = a.en; o["h"] = a.h; o["m"] = a.m; o["dy"] = a.days; o["d"] = a.dur; o["s"] = a.label;
  }
}

void saveCfg() {
  JDOC(d); cfgToJson(d);
  String out; serializeJson(d, out);
  prefs.putBytes("cfg2", out.c_str(), out.length());
}

void loadCfg() {
  setDefaults();
  size_t n = prefs.getBytesLength("cfg2");
  if (n > 0 && n < 16000) {
    char *buf = (char *)malloc(n + 1);
    if (!buf) return;
    prefs.getBytes("cfg2", buf, n);
    buf[n] = 0;
    JDOC(d);
    if (!deserializeJson(d, (const char *)buf)) cfgFromJson(d.as<JsonVariantConst>());
    free(buf);
  }
}

// ---------------------------------------------------------------- waktu
DateTime nowTime() {
  if (rtcOk) return rtc.now();
  return DateTime(softEpoch + (millis() - softEpochMs) / 1000);
}

// Dipanggil saat HP mengirim waktu lewat Bluetooth.
// Ada RTC -> disimpan ke RTC. Tidak ada RTC -> disimpan di jam internal ESP32.
void setTime(const DateTime &t) {
  if (rtcOk) rtc.adjust(t);
  softEpoch = t.unixtime(); softEpochMs = millis();
  timeValid = true;
}

// Cek apakah ada perangkat di alamat I2C DS1307 (0x68).
// (RTClib versi lama selalu mengembalikan true walau RTC tidak terpasang)
bool rtcPresent() {
  Wire.beginTransmission(0x68);
  return Wire.endTransmission() == 0;
}

// Coba deteksi RTC lagi (misal kabel baru dipasang)
void retryRtc() {
  if (rtcOk || !rtcPresent() || !rtc.begin()) return;
  rtcOk = true;
  if (timeValid) rtc.adjust(DateTime(softEpoch + (millis() - softEpochMs) / 1000)); // salin waktu HP ke RTC
  else if (rtc.isrunning()) timeValid = true;
  Serial.println("RTC terdeteksi");
}

bool isNight() {
  if (!timeValid) return false;
  if (!cfg.nightEn || cfg.nightStart == cfg.nightEnd) return false;
  int h = nowTime().hour();
  if (cfg.nightStart < cfg.nightEnd) return h >= cfg.nightStart && h < cfg.nightEnd;
  return h >= cfg.nightStart || h < cfg.nightEnd;   // melewati tengah malam
}

int lastIntensity = -1;
void applyBrightness() {
  int b = isNight() ? cfg.nightBright : cfg.bright;
  if (b != lastIntensity) { P.setIntensity(b); lastIntensity = b; }
}

// ---------------------------------------------------------------- framebuffer
uint8_t fb[COLS];   // 1 byte per kolom, bit0 = baris atas

inline void fbClear() { memset(fb, 0, sizeof(fb)); }
inline void px(int x, int y, bool on = true) {
  if (x < 0 || x >= COLS || y < 0 || y > 7) return;
  if (on) fb[x] |= (1 << y); else fb[x] &= ~(1 << y);
}
inline bool getPx(int x, int y) {
  if (x < 0 || x >= COLS || y < 0 || y > 7) return false;
  return fb[x] & (1 << y);
}

void flush() {
  mx->control(MD_MAX72XX::UPDATE, MD_MAX72XX::OFF);
  for (int x = 0; x < COLS; x++) {
    for (int y = 0; y < 8; y++) {
      int col = MIRROR_X ? x : (COLS - 1 - x);
      int row = MIRROR_Y ? (7 - y) : y;
      mx->setPoint(row, col, fb[x] & (1 << y));
    }
  }
  mx->control(MD_MAX72XX::UPDATE, MD_MAX72XX::ON);
}

void drawBig(int x, int d) {
  for (int c = 0; c < 5; c++) fb[x + c] |= pgm_read_byte(&DIGIT5x7[d][c]);
}
void drawSmall(int x, int d) {
  for (int c = 0; c < 3; c++) fb[x + c] |= pgm_read_byte(&DIGIT3x5[d][c]) << 1;
}

// ---------------------------------------------------------------- jam
int lastSec = -1; uint32_t secChangeMs = 0;

void renderClock() {
  DateTime n = nowTime();
  if (n.second() != lastSec) { lastSec = n.second(); secChangeMs = millis(); }
  bool colon = !cfg.blink || (millis() - secChangeMs < 500);
  int h = n.hour();
  bool hideLead = false;
  if (cfg.h12) { h %= 12; if (h == 0) h = 12; hideLead = h < 10; }
  int m = n.minute(), s = n.second();

  fbClear();
  if (!timeValid) {                     // belum ada waktu: tampilkan --:-- berkedip
    if (millis() % 1000 < 700) {
      for (int x : {4, 10, 18, 24}) for (int i = 0; i < 4; i++) px(x + i, 3);
      px(15, 2); px(15, 4);
    }
    flush();
    return;
  }
  if (cfg.clockStyle == 2) {            // HH:MM:SS kecil (lebar 27)
    int x = 2;
    if (!hideLead) drawSmall(x, h / 10);
    drawSmall(x + 4, h % 10);
    if (colon) { px(x + 8, 2); px(x + 8, 4); }
    drawSmall(x + 10, m / 10); drawSmall(x + 14, m % 10);
    if (colon) { px(x + 18, 2); px(x + 18, 4); }
    drawSmall(x + 20, s / 10); drawSmall(x + 24, s % 10);
  } else {                              // HH:MM besar (lebar 25)
    int x = 3;
    if (!hideLead) drawBig(x, h / 10);
    drawBig(x + 6, h % 10);
    if (colon) { px(x + 12, 2); px(x + 12, 4); }
    drawBig(x + 14, m / 10); drawBig(x + 20, m % 10);
    if (cfg.clockStyle == 1) {          // bar detik di baris bawah
      int w = (s + 1) * COLS / 60;
      for (int i = 0; i < w; i++) px(i, 7);
    }
  }
  flush();
}

// ---------------------------------------------------------------- animasi
uint32_t frame = 0;
int8_t rainY[COLS];
float bx[3], by[3], bdx[3], bdy[3];

void animInit(uint8_t id) {
  frame = 0; fbClear();
  if (id == 0) for (int i = 0; i < COLS; i++) rainY[i] = -1 - random(20);
  if (id == 3) for (int i = 0; i < 3; i++) {
    bx[i] = random(COLS); by[i] = random(8);
    bdx[i] = (random(2) ? 1 : -1) * (0.4f + random(60) / 100.0f);
    bdy[i] = (random(2) ? 1 : -1) * (0.3f + random(40) / 100.0f);
  }
  if (id == 4) for (int x = 0; x < COLS; x++) fb[x] = random(256);
}

const char *HEART_BIG[]   = {".XX.XX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."};
const char *HEART_SMALL[] = {".X.X.", "XXXXX", ".XXX.", "..X.."};

void drawPattern(const char **p, int rows, int x0, int y0) {
  for (int r = 0; r < rows; r++)
    for (int c = 0; p[r][c]; c++)
      if (p[r][c] == 'X') px(x0 + c, y0 + r);
}

void animStep(uint8_t id) {
  frame++;
  switch (id) {
    case 0: // Hujan
      fbClear();
      for (int x = 0; x < COLS; x++) {
        rainY[x]++;
        if (rainY[x] > 9) rainY[x] = -1 - random(15);
        px(x, rainY[x]); px(x, rainY[x] - 1);
      }
      break;
    case 1: // Bintang berkelip
      for (int i = 0; i < 3; i++) px(random(COLS), random(8), true);
      for (int i = 0; i < 4; i++) px(random(COLS), random(8), false);
      break;
    case 2: // Gelombang
      fbClear();
      for (int x = 0; x < COLS; x++) {
        int y = (int)roundf(3.5f + 3.4f * sinf((x + frame) * 0.35f));
        px(x, y); px(x, 7 - y);
      }
      break;
    case 3: // Bola memantul
      fbClear();
      for (int i = 0; i < 3; i++) {
        bx[i] += bdx[i]; by[i] += bdy[i];
        if (bx[i] < 0) { bx[i] = 0; bdx[i] = -bdx[i]; }
        if (bx[i] > COLS - 1) { bx[i] = COLS - 1; bdx[i] = -bdx[i]; }
        if (by[i] < 0) { by[i] = 0; bdy[i] = -bdy[i]; }
        if (by[i] > 7) { by[i] = 7; bdy[i] = -bdy[i]; }
        px((int)bx[i], (int)by[i]); px((int)bx[i] + 1, (int)by[i]);
      }
      break;
    case 4: { // Game of Life
      uint8_t nx[COLS]; int alive = 0; bool changed = false;
      for (int x = 0; x < COLS; x++) {
        nx[x] = 0;
        for (int y = 0; y < 8; y++) {
          int n = 0;
          for (int dx = -1; dx <= 1; dx++)
            for (int dy = -1; dy <= 1; dy++)
              if ((dx || dy) && getPx((x + dx + COLS) % COLS, (y + dy + 8) % 8)) n++;
          bool on = getPx(x, y) ? (n == 2 || n == 3) : (n == 3);
          if (on) { nx[x] |= 1 << y; alive++; }
        }
        if (nx[x] != fb[x]) changed = true;
      }
      memcpy(fb, nx, COLS);
      if (!alive || !changed || frame % 150 == 0)
        for (int x = 0; x < COLS; x++) fb[x] = random(256);
      break;
    }
    case 5: { // Scanner
      fbClear();
      int span = (COLS - 2) * 2;
      int p = frame % span; if (p >= COLS - 1) p = span - p;
      for (int y = 0; y < 8; y++) { px(p, y); px(p + 1, y); }
      for (int y = 2; y < 6; y++) { px(p - 2, y); px(p + 3, y); }
      break;
    }
    case 6: { // Kotak riak
      fbClear();
      for (int k = 0; k < 3; k++) {
        int r = (int)((frame + k * 6) % 18);
        int x0 = 15 - r, x1 = 16 + r;
        int y0 = 3 - r, y1 = 4 + r;
        for (int x = x0; x <= x1; x++) { px(x, y0); px(x, y1); }
        for (int y = y0; y <= y1; y++) { px(x0, y); px(x1, y); }
      }
      break;
    }
    case 7: { // Hati berdetak
      fbClear();
      bool big = (frame / 4) % 2 == 0;
      for (int i = 0; i < 4; i++) {
        if (big) drawPattern(HEART_BIG, 6, i * 8, 1);
        else     drawPattern(HEART_SMALL, 4, i * 8 + 1, 2);
      }
      break;
    }
  }
  flush();
}

// ---------------------------------------------------------------- pemutar playlist
Slot nightSlot = {S_CLOCK, 30, 0, 40, 0, true, ""};
Slot *cur = nullptr;
int curIdx = -1;
uint32_t slotStart = 0, lastFrame = 0;
uint16_t reps = 0;
char textBuf[MAX_TEXT + 64];
bool msgActive = false;

void startParola(const char *txt, uint8_t effIdx, uint16_t speed) {
  textEffect_t e = EFFECTS[effIdx < N_EFFECTS ? effIdx : 0];
  bool scroll = (e == PA_SCROLL_LEFT || e == PA_SCROLL_RIGHT);
  P.displayClear();
  P.displayText((char *)txt, PA_CENTER, speed, scroll ? 0 : 2000, e, e);
}

// ---------------------------------------------------------------- jadwal sholat
const char *PR_NAME[prayer::COUNT] = {"Imsak", "Subuh", "Terbit", "Dzuhur", "Ashar", "Maghrib", "Isya"};
int ptimes[prayer::COUNT];
long pDayKey = -1;

void invalidatePrayer() { pDayKey = -1; }

void updatePrayer(const DateTime &n) {
  long key = n.year() * 400L + n.month() * 32L + n.day();
  if (key == pDayKey) return;
  pDayKey = key;
  int adj[prayer::COUNT];
  for (int i = 0; i < prayer::COUNT; i++) adj[i] = cfg.padj[i];
  prayer::compute(n.year(), n.month(), n.day(), cfg.lat, cfg.lon, cfg.tz, 2, adj, ptimes);
}

const char *prName(int i, const DateTime &n) {
  if (i == prayer::DZUHUR && n.dayOfTheWeek() == 5) return "Jumat";
  return PR_NAME[i];
}

const int FARDHU[] = {prayer::SUBUH, prayer::DZUHUR, prayer::ASHAR, prayer::MAGHRIB, prayer::ISYA};

void buildPrayerList(char *out, size_t len) {
  if (!cfg.prEn || !timeValid) { strlcpy(out, "Jadwal sholat belum diaktifkan", len); return; }
  DateTime n = nowTime(); updatePrayer(n);
  snprintf(out, len, "%s:  Imsak %02d:%02d  Subuh %02d:%02d  %s %02d:%02d  Ashar %02d:%02d  Maghrib %02d:%02d  Isya %02d:%02d",
           cfg.city,
           ptimes[0] / 60, ptimes[0] % 60, ptimes[1] / 60, ptimes[1] % 60,
           prName(prayer::DZUHUR, n), ptimes[3] / 60, ptimes[3] % 60,
           ptimes[4] / 60, ptimes[4] % 60, ptimes[5] / 60, ptimes[5] % 60, ptimes[6] / 60, ptimes[6] % 60);
}

void buildPrayerNext(char *out, size_t len) {
  if (!cfg.prEn || !timeValid) { strlcpy(out, "Jadwal sholat belum diaktifkan", len); return; }
  DateTime n = nowTime(); updatePrayer(n);
  int nowMin = n.hour() * 60 + n.minute();
  int idx = -1;
  for (int k = 0; k < 5; k++) if (ptimes[FARDHU[k]] > nowMin) { idx = FARDHU[k]; break; }
  int target, diff;
  if (idx < 0) { idx = prayer::SUBUH; target = ptimes[idx]; diff = target + 1440 - nowMin; }
  else { target = ptimes[idx]; diff = target - nowMin; }
  if (diff >= 60)
    snprintf(out, len, "%s %02d:%02d - %d jam %d menit lagi", prName(idx, n), target / 60, target % 60, diff / 60, diff % 60);
  else
    snprintf(out, len, "%s %02d:%02d - %d menit lagi", prName(idx, n), target / 60, target % 60, diff);
}

void startSlot(Slot *s) {
  cur = s; slotStart = millis(); reps = 0; lastFrame = 0;
  mx->clear();
  switch (s->type) {
    case S_CLOCK: lastSec = -1; renderClock(); break;
    case S_DATE: {
      DateTime n = nowTime();
      if (!timeValid) {
        strlcpy(textBuf, "Sambungkan aplikasi HP untuk atur jam", sizeof(textBuf));
        startParola(textBuf, 0, s->speed);
        break;
      }
      snprintf(textBuf, sizeof(textBuf), "%s, %d %s %d",
               HARI[n.dayOfTheWeek()], n.day(), BULAN[n.month() - 1], n.year());
      startParola(textBuf, s->eff, s->speed);
      break;
    }
    case S_TEXT:
      expandEmoji(s->text[0] ? s->text : " ", textBuf, sizeof(textBuf));   // ":love:" -> gambar hati
      startParola(textBuf, s->eff, s->speed);
      break;
    case S_ANIM: animInit(s->anim); break;
    case S_PRAYLIST:
      buildPrayerList(textBuf, sizeof(textBuf));
      startParola(textBuf, s->eff, s->speed);
      break;
    case S_PRAYNEXT:
      buildPrayerNext(textBuf, sizeof(textBuf));
      startParola(textBuf, s->eff, s->speed);
      break;
  }
}

void nextSlot() {
  if (isNight() && cfg.nightClockOnly) { curIdx = -1; startSlot(&nightSlot); return; }
  for (int k = 1; k <= cfg.nSlots; k++) {
    int i = (curIdx + k) % cfg.nSlots;
    if (cfg.slots[i].en) { curIdx = i; startSlot(&cfg.slots[i]); return; }
  }
  curIdx = -1; startSlot(&nightSlot);   // tidak ada yang aktif -> jam
}

void showMessage(const char *msg) {
  char tmp[sizeof(textBuf)];
  strlcpy(tmp, msg, sizeof(tmp));
  sanitize(tmp);
  expandEmoji(tmp, textBuf, sizeof(textBuf));
  msgActive = true;
  mx->clear();
  startParola(textBuf, 0, 35);
}

// ---------------------------------------------------------------- buzzer
// Pola bunyi: durasi (ms) bergantian NYALA, MATI, NYALA, MATI, ...
const uint16_t PAT_PRAYER[] = {700, 300, 700, 300, 700, 1800};
const uint16_t PAT_ALARM[]  = {100, 100, 100, 100, 100, 100, 100, 700};
const uint16_t PAT_REMIND[] = {150, 150, 150, 150};
#define PAT(x) x, (uint8_t)(sizeof(x) / sizeof(x[0]))

const uint16_t *bzSeq = nullptr;
uint8_t bzLen = 0, bzIdx = 0;
bool bzRepeat = false;
uint32_t bzT = 0;

void buzzerOut(bool on) {
#if BUZZER_PASSIVE
  if (on) tone(PIN_BUZZER, BUZZER_FREQ); else noTone(PIN_BUZZER);
#else
  digitalWrite(PIN_BUZZER, on ? BUZZER_ON_LEVEL : !BUZZER_ON_LEVEL);
#endif
}

void buzzStart(const uint16_t *seq, uint8_t len, bool repeat) {
  bzSeq = seq; bzLen = len; bzIdx = 0; bzRepeat = repeat; bzT = millis();
  buzzerOut(true);
}

void buzzStop() { bzSeq = nullptr; buzzerOut(false); }

void buzzLoop() {
  if (!bzSeq || millis() - bzT < bzSeq[bzIdx]) return;
  bzT = millis();
  if (++bzIdx >= bzLen) {
    if (!bzRepeat) { buzzStop(); return; }
    bzIdx = 0;
  }
  buzzerOut(bzIdx % 2 == 0);
}

// ---------------------------------------------------------------- alert (sholat / alarm)
bool alertActive = false;
uint32_t alertStart = 0, alertDur = 0;
char alertText[96];

void startAlert(const char *txt, uint16_t durSec, const uint16_t *seq, uint8_t len, bool repeat, bool force) {
  char tmp[sizeof(alertText)];
  strlcpy(tmp, txt, sizeof(tmp));
  sanitize(tmp);
  expandEmoji(tmp, alertText, sizeof(alertText));
  alertActive = true; msgActive = false;
  alertStart = millis(); alertDur = durSec * 1000UL;
  P.setIntensity(cfg.bright); lastIntensity = -1;   // terang walau mode malam
  mx->clear();
  startParola(alertText, 0, 30);
  if (cfg.bzEn || force) buzzStart(seq, len, repeat);
}

void stopAlert() {
  if (!alertActive) return;
  alertActive = false;
  buzzStop();
  applyBrightness();
  if (cur) startSlot(cur); else nextSlot();
}

int lastMinuteKey = -1;

void checkEvents() {
  if (!timeValid) return;
  DateTime n = nowTime();
  int nowMin = n.hour() * 60 + n.minute();
  int key = n.day() * 1440 + nowMin;
  if (key == lastMinuteKey) return;
  lastMinuteKey = key;
  char buf[64];

  // --- alarm
  for (int i = 0; i < cfg.nAlarms; i++) {
    Alarm &a = cfg.alarms[i];
    if (!a.en || a.h * 60 + a.m != nowMin) continue;
    if (a.days && !(a.days & (1 << n.dayOfTheWeek()))) continue;
    snprintf(buf, sizeof(buf), ":alarm: %02d:%02d  %s", a.h, a.m, a.label[0] ? a.label : "ALARM");
    startAlert(buf, a.dur, PAT(PAT_ALARM), true, false);
    if (a.days == 0) { a.en = false; saveCfg(); }   // alarm sekali saja
    return;
  }

  // --- waktu sholat
  if (!cfg.prEn) return;
  updatePrayer(n);
  for (int i = 0; i < prayer::COUNT; i++) {
    if (!(cfg.pbz & (1 << i))) continue;
    if (ptimes[i] == nowMin) {
      if (i == prayer::IMSAK)       strlcpy(buf, ":bulan: Waktu Imsak", sizeof(buf));
      else if (i == prayer::TERBIT) strlcpy(buf, ":matahari: Matahari terbit", sizeof(buf));
      else snprintf(buf, sizeof(buf), ":masjid: Waktu sholat %s  %02d:%02d", prName(i, n), nowMin / 60, nowMin % 60);
      startAlert(buf, cfg.pdur, PAT(PAT_PRAYER), true, false);
      return;
    }
    if (cfg.prem && i != prayer::IMSAK && i != prayer::TERBIT && ptimes[i] - cfg.prem == nowMin) {
      snprintf(buf, sizeof(buf), "%d menit lagi %s", cfg.prem, prName(i, n));
      startAlert(buf, 12, PAT(PAT_REMIND), false, false);
      return;
    }
  }
}

// ---------------------------------------------------------------- tombol
uint32_t btnT = 0;
bool btnPrev = false;

void buttonLoop() {
#if PIN_BUTTON >= 0
  bool pressed = digitalRead(PIN_BUTTON) == LOW;
  if (pressed && !btnPrev && millis() - btnT > 300) {
    btnT = millis();
    if (alertActive) stopAlert();
    else if (cfg.prEn) { buildPrayerList(textBuf, sizeof(textBuf)); showMessage(textBuf); }
  }
  btnPrev = pressed;
#endif
}

uint32_t lastOtaDraw = 0;

void runPlayer() {
  if (otaActive || restartAt) {           // sedang update firmware: tampilkan persen
    if (millis() - lastOtaDraw > 300) {
      lastOtaDraw = millis();
      int pct = otaSize ? (int)(100ULL * otaWritten / otaSize) : 0;
      if (restartAt) strlcpy(textBuf, "OK!", sizeof(textBuf));
      else snprintf(textBuf, sizeof(textBuf), "UPD%3d%%", pct);
      P.setTextAlignment(PA_CENTER);
      P.write(textBuf);              // tampil langsung (PA_PRINT)
    }
    return;
  }
  if (alertActive) {
    if (P.displayAnimate()) P.displayReset();
    if (millis() - alertStart >= alertDur) stopAlert();
    return;
  }
  if (msgActive) {
    if (P.displayAnimate()) {
      msgActive = false;
      if (cur) startSlot(cur); else nextSlot();
    }
    return;
  }
  if (!cur) { nextSlot(); return; }
  uint32_t el = millis() - slotStart;
  switch (cur->type) {
    case S_CLOCK:
      if (millis() - lastFrame >= 100) { lastFrame = millis(); renderClock(); }
      if (el >= cur->dur * 1000UL) nextSlot();
      break;
    case S_DATE:
    case S_TEXT:
    case S_PRAYLIST:
    case S_PRAYNEXT:
      if (P.displayAnimate()) {
        if (++reps >= (cur->dur < 1 ? 1 : cur->dur)) nextSlot();
        else P.displayReset();
      }
      break;
    case S_ANIM:
      if (millis() - lastFrame >= cur->speed) { lastFrame = millis(); animStep(cur->anim); }
      if (el >= cur->dur * 1000UL) nextSlot();
      break;
  }
}

// ---------------------------------------------------------------- BLE (Nordic UART)
#define SVC_UUID "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
#define RX_UUID  "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
#define TX_UUID  "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"

#define OTA_UUID "6E400004-B5A3-F393-E0A9-E50E24DCCA9E"   // data firmware dari aplikasi

BLECharacteristic *txChar = nullptr;
volatile bool bleConnected = false;
QueueHandle_t lineQ;
String rxAcc;

class ServerCB : public BLEServerCallbacks {
  void onConnect(BLEServer *s) override {
    bleConnected = true;
    // tetap memancarkan sinyal walau sudah tersambung (misal HP terlanjur
    // menyambung lewat menu Bluetooth), supaya aplikasi tetap bisa menemukan jam
    BLEDevice::startAdvertising();
  }
  void onDisconnect(BLEServer *s) override {
    bleConnected = false;
    if (otaActive) { Update.abort(); otaActive = false; }   // koneksi putus saat update

    BLEDevice::startAdvertising();
  }
};

class RxCB : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    rxAcc += String(c->getValue().c_str());
    int nl;
    while ((nl = rxAcc.indexOf('\n')) >= 0) {
      String line = rxAcc.substring(0, nl);
      rxAcc.remove(0, nl + 1);
      char *p = strdup(line.c_str());
      if (p && xQueueSend(lineQ, &p, 0) != pdTRUE) free(p);
    }
    if (rxAcc.length() > 8192) rxAcc = "";
  }
};

class OtaCB : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic *c) override {
    if (!otaActive || otaError) return;
    size_t n = c->getLength();
    if (Update.write(c->getData(), n) != n) otaError = true;
    otaWritten += n;
  }
};

void bleSend(const String &s) {
  if (!bleConnected || !txChar) return;
  const char *d = s.c_str();
  size_t len = s.length();
  for (size_t i = 0; i < len; i += 20) {
    size_t n = min((size_t)20, len - i);
    txChar->setValue((uint8_t *)(d + i), n);
    txChar->notify();
    delay(8);
  }
}

void sendJson(JsonDocument &d) {
  String out; serializeJson(d, out); out += '\n';
  bleSend(out);
}

void sendOk(const char *cmd) {
  JDOC(d); d["ok"] = true; d["cmd"] = cmd; sendJson(d);
}

void handleLine(const char *line) {
  JDOC(d);
  if (deserializeJson(d, line)) {
    JDOC(e); e["ok"] = false; e["err"] = "json"; sendJson(e); return;
  }
  String cmd = d["cmd"] | "";

  if (cmd == "get") {
    JDOC(r); r["type"] = "cfg"; cfgToJson(r);
    DateTime n = nowTime();
    char buf[24];
    snprintf(buf, sizeof(buf), "%04d-%02d-%02d %02d:%02d:%02d",
             n.year(), n.month(), n.day(), n.hour(), n.minute(), n.second());
    r["now"] = timeValid ? buf : "belum diatur"; r["rtc"] = rtcOk; r["tv"] = timeValid;
    r["board"] = BOARD_NAME;
    r["fw"] = FW_VERSION;
    r["ota"] = true;
    if (cfg.prEn && timeValid) {
      updatePrayer(n);
      JsonArray pt = r.createNestedArray("pt");
      for (int i = 0; i < prayer::COUNT; i++) pt.add(ptimes[i]);
    }
    sendJson(r);
  } else if (cmd == "set") {
    cfgFromJson(d.as<JsonVariantConst>());
    saveCfg();
    invalidatePrayer();
    applyBrightness();
    curIdx = -1; msgActive = false; nextSlot();
    sendOk("set");
  } else if (cmd == "time") {
    setTime(DateTime(d["y"] | 2026, d["mo"] | 1, d["d"] | 1, d["h"] | 0, d["mi"] | 0, d["s"] | 0));
    if (!d["tz"].isNull()) {                 // zona waktu HP (menit)
      int tz = clampi(d["tz"] | 420, -720, 840);
      if (tz != cfg.tz) { cfg.tz = tz; saveCfg(); }
    }
    invalidatePrayer();
    applyBrightness();
    sendOk("time");
  } else if (cmd == "msg") {
    showMessage(d["s"] | "");
    sendOk("msg");
  } else if (cmd == "ota_begin") {
    uint32_t size = d["size"] | 0;
    const char *md5 = d["md5"] | "";
    stopAlert(); msgActive = false;
    if (otaActive) Update.abort();
    otaError = false; otaWritten = 0; otaSize = size;
    if (size > 0 && Update.begin(size)) {
      if (strlen(md5) == 32) Update.setMD5(md5);
      otaActive = true;
      sendOk("ota_begin");
    } else {
      JDOC(e); e["ok"] = false; e["err"] = Update.errorString(); sendJson(e);
    }
  } else if (cmd == "ota_end") {
    bool ok = otaActive && !otaError && otaWritten == otaSize && Update.end();
    otaActive = false;
    if (ok) { sendOk("ota_end"); restartAt = millis() + 1500; }
    else {
      JDOC(e); e["ok"] = false;
      e["err"] = otaError ? "tulis gagal" : (otaWritten != otaSize ? "data kurang" : Update.errorString());
      sendJson(e); Update.abort();
      curIdx = -1; nextSlot();
    }
  } else if (cmd == "ota_abort") {
    if (otaActive) Update.abort();
    otaActive = false; curIdx = -1; nextSlot();
    sendOk("ota_abort");
  } else if (cmd == "stop") {
    stopAlert(); buzzStop();
    sendOk("stop");
  } else if (cmd == "buzz") {
    startAlert("Tes buzzer", 3, PAT(PAT_ALARM), true, true);
    sendOk("buzz");
  } else if (cmd == "show") {
    int i = d["i"] | 0;
    if (i >= 0 && i < cfg.nSlots) { stopAlert(); msgActive = false; curIdx = i; startSlot(&cfg.slots[i]); }
    sendOk("show");
  } else {
    JDOC(e); e["ok"] = false; e["err"] = "cmd"; sendJson(e);
  }
}

void setupBle() {
  lineQ = xQueueCreate(8, sizeof(char *));
  BLEDevice::init(BLE_NAME);
  BLEDevice::setMTU(247);
  BLEServer *srv = BLEDevice::createServer();
  srv->setCallbacks(new ServerCB());
  BLEService *svc = srv->createService(SVC_UUID);
  txChar = svc->createCharacteristic(TX_UUID, BLECharacteristic::PROPERTY_NOTIFY);
  txChar->addDescriptor(new BLE2902());
  BLECharacteristic *rx = svc->createCharacteristic(
      RX_UUID, BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  rx->setCallbacks(new RxCB());
  BLECharacteristic *ota = svc->createCharacteristic(
      OTA_UUID, BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  ota->setCallbacks(new OtaCB());
  svc->start();
  BLEAdvertising *adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(SVC_UUID);
  adv->setScanResponse(true);
  BLEDevice::startAdvertising();
}

// ---------------------------------------------------------------- setup & loop
void setup() {
  Serial.begin(115200);
  randomSeed(esp_random());
#if !BUZZER_PASSIVE
  pinMode(PIN_BUZZER, OUTPUT);
#endif
  buzzerOut(false);
#if PIN_BUTTON >= 0
  pinMode(PIN_BUTTON, INPUT_PULLUP);
#endif

  P.begin();
  mx = P.getGraphicObject();
  buildEmojiFont();                          // emoji LED 8x8 (lihat emoji.h)
  for (uint8_t i = 0; i < N_EMOJI; i++) P.addChar(EMOJI_BASE + i, emojiData[i]);
  P.setIntensity(4);
  P.displayClear();

  Wire.begin(PIN_SDA, PIN_SCL);
  rtcOk = rtcPresent() && rtc.begin();
  if (rtcOk) {
    if (!rtc.isrunning()) rtc.adjust(DateTime(__DATE__, __TIME__));
    timeValid = true;
  } else {
    // Tanpa RTC: jam berjalan dari millis(), menunggu waktu dikirim HP via Bluetooth
    timeValid = false;
  }
  Serial.printf("Board: %s\n", BOARD_NAME);
  Serial.printf("RTC %s\n", rtcOk ? "OK" : "TIDAK TERDETEKSI");

  prefs.begin("jam", false);
  loadCfg();
  applyBrightness();
  setupBle();

  showMessage(rtcOk ? "Jam Matriks" : "Tanpa RTC - sambungkan HP");
}

uint32_t lastCheck = 0, lastRtcRetry = 0;
bool lastNightClock = false;

void loop() {
  char *line;
  while (xQueueReceive(lineQ, &line, 0) == pdTRUE) { handleLine(line); free(line); }

  if (!rtcOk && millis() - lastRtcRetry > 30000) { lastRtcRetry = millis(); retryRtc(); }

  if (millis() - lastCheck > 1000) {
    lastCheck = millis();
    if (!alertActive) applyBrightness();
    // masuk/keluar mode malam "jam saja"
    bool nightClock = isNight() && cfg.nightClockOnly;
    if (nightClock != lastNightClock) {
      lastNightClock = nightClock;
      if (!msgActive && !alertActive) nextSlot();
    }
    if (!otaActive) checkEvents();
  }
  if (restartAt && millis() > restartAt) ESP.restart();   // firmware baru siap
  buzzLoop();
  buttonLoop();
  runPlayer();
}
