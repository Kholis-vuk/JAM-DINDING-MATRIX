// ===================== KONFIGURASI HARDWARE =====================
// Mendukung:  ESP32-C3 SuperMini  &  ESP32 DevKit (ESP32-WROOM-32 / DOIT DevKit V1)
// Papan dideteksi OTOMATIS dari board yang dipilih saat compile.
#pragma once

// Versi firmware (diisi otomatis oleh GitHub Actions dari nama tag, mis. v1.2)
#ifndef FW_VERSION
#define FW_VERSION "dev"
#endif

#if defined(CONFIG_IDF_TARGET_ESP32C3)
  // ---------------- ESP32-C3 SuperMini ----------------
  #define BOARD_NAME "ESP32-C3 SuperMini"
  #define PIN_DIN   6    // MAX7219 DIN
  #define PIN_CLK   4    // MAX7219 CLK
  #define PIN_CS    7    // MAX7219 CS
  #define PIN_SDA   8    // DS1307 SDA
  #define PIN_SCL   9    // DS1307 SCL
  #define PIN_BUZZER 3   // Buzzer (+)
  #define PIN_BUTTON 10  // Tombol ke GND (opsional): matikan alarm / lihat jadwal

#elif defined(CONFIG_IDF_TARGET_ESP32)
  // ---------------- ESP32 DevKit (klasik) ----------------
  #define BOARD_NAME "ESP32 DevKit"
  #define PIN_DIN   23   // MAX7219 DIN  (pin MOSI standar)
  #define PIN_CLK   18   // MAX7219 CLK  (pin SCK standar)
  #define PIN_CS    5    // MAX7219 CS   (pin SS standar)
  #define PIN_SDA   21   // DS1307 SDA   (I2C standar)
  #define PIN_SCL   22   // DS1307 SCL   (I2C standar)
  #define PIN_BUZZER 25  // Buzzer (+)
  #define PIN_BUTTON 0   // Tombol BOOT bawaan board: matikan alarm / lihat jadwal

#else
  #error "Board belum didukung. Pilih ESP32 Dev Module atau ESP32C3 Dev Module, atau tambahkan pin di config.h"
#endif

#define MAX_DEVICES 4  // jumlah modul 8x8 (4-in-1 = 4)

// Jenis modul. Modul 4-in-1 biru yang umum dijual = FC16_HW.
// Kalau tampilan acak/terbalik, coba: MD_MAX72XX::GENERIC_HW / PAROLA_HW / ICSTATION_HW
#define HARDWARE_TYPE MD_MAX72XX::FC16_HW

// Balik arah gambar jam & animasi bila terlihat terbalik/cermin (0 / 1)
#define MIRROR_X 0
#define MIRROR_Y 0

// ---- Buzzer ----
// 0 = buzzer AKTIF (modul buzzer biasa, bunyi bila diberi tegangan)
// 1 = buzzer PASIF (perlu sinyal nada)
#define BUZZER_PASSIVE 0
#define BUZZER_FREQ    2700   // frekuensi nada untuk buzzer pasif (Hz)
#define BUZZER_ON_LEVEL HIGH  // ganti LOW jika modul buzzer "low level trigger"

// ---- Bluetooth (BLE, dipakai di kedua board agar aplikasi sama) ----
#define BLE_NAME  "JamMatriks"

// ---- Batasan ----
#define MAX_SLOTS 10   // jumlah maksimal item playlist
#define MAX_TEXT  120  // panjang maksimal teks berjalan
#define MAX_ALARMS 6   // jumlah alarm
