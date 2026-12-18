// Perhitungan jadwal sholat (metode Kemenag RI: Subuh 20°, Isya 18°, Ashar Syafi'i)
// Dihitung di jam sendiri, jadi tetap jalan tiap hari tanpa HP.
#pragma once
#include <math.h>

namespace prayer {

enum { IMSAK = 0, SUBUH, TERBIT, DZUHUR, ASHAR, MAGHRIB, ISYA, COUNT };

static const double PI_ = 3.14159265358979323846;
inline double d2r(double d) { return d * PI_ / 180.0; }
inline double r2d(double r) { return r * 180.0 / PI_; }
inline double dsin(double d) { return sin(d2r(d)); }
inline double dcos(double d) { return cos(d2r(d)); }
inline double dtan(double d) { return tan(d2r(d)); }
inline double darcsin(double x) { return r2d(asin(x)); }
inline double darccos(double x) { if (x > 1) x = 1; if (x < -1) x = -1; return r2d(acos(x)); }
inline double darctan2(double y, double x) { return r2d(atan2(y, x)); }
inline double darccot(double x) { return r2d(atan(1.0 / x)); }
inline double fixAngle(double a) { return a - 360.0 * floor(a / 360.0); }
inline double fixHour(double a) { return a - 24.0 * floor(a / 24.0); }

inline double julian(int y, int m, int d) {
  if (m <= 2) { y -= 1; m += 12; }
  double A = floor(y / 100.0);
  double B = 2 - A + floor(A / 4.0);
  return floor(365.25 * (y + 4716)) + floor(30.6001 * (m + 1)) + d + B - 1524.5;
}

struct Calc {
  double lat, lon, jd;

  void sunPos(double j, double &decl, double &eqt) const {
    double D = j - 2451545.0;
    double g = fixAngle(357.529 + 0.98560028 * D);
    double q = fixAngle(280.459 + 0.98564736 * D);
    double L = fixAngle(q + 1.915 * dsin(g) + 0.020 * dsin(2 * g));
    double e = 23.439 - 0.00000036 * D;
    double RA = darctan2(dcos(e) * dsin(L), dcos(L)) / 15.0;
    eqt = q / 15.0 - fixHour(RA);
    decl = darcsin(dsin(e) * dsin(L));
  }
  double midDay(double t) const {
    double decl, eqt; sunPos(jd + t, decl, eqt);
    return fixHour(12 - eqt);
  }
  double sunAngleTime(double angle, double t, bool ccw) const {
    double decl, eqt; sunPos(jd + t, decl, eqt);
    double noon = midDay(t);
    double x = 1.0 / 15.0 * darccos((-dsin(angle) - dsin(decl) * dsin(lat)) / (dcos(decl) * dcos(lat)));
    return noon + (ccw ? -x : x);
  }
  double asrTime(double factor, double t) const {
    double decl, eqt; sunPos(jd + t, decl, eqt);
    double angle = -darccot(factor + dtan(fabs(lat - decl)));
    return sunAngleTime(angle, t, false);
  }
};

// Hasil: menit sejak 00:00 waktu lokal untuk tiap waktu (IMSAK..ISYA).
// tzMinutes: zona waktu (WIB = 420). ihtiyat: menit pengaman (Kemenag = 2).
// adj: koreksi manual per waktu (boleh nullptr).
inline void compute(int y, int m, int d, double lat, double lon, int tzMinutes,
                    int ihtiyat, const int *adj, int out[COUNT]) {
  Calc c; c.lat = lat; c.lon = lon;
  c.jd = julian(y, m, d) - lon / (15.0 * 24.0);

  // perkiraan awal (jam), lalu 2 kali iterasi agar presisi
  double t[7] = {5, 5, 6, 12, 13, 18, 18};
  for (int it = 0; it < 2; it++) {
    double p[7]; for (int i = 0; i < 7; i++) p[i] = t[i] / 24.0;
    t[SUBUH]   = c.sunAngleTime(20.0, p[SUBUH], true);
    t[TERBIT]  = c.sunAngleTime(0.833, p[TERBIT], true);
    t[DZUHUR]  = c.midDay(p[DZUHUR]);
    t[ASHAR]   = c.asrTime(1, p[ASHAR]);
    t[MAGHRIB] = c.sunAngleTime(0.833, p[MAGHRIB], false);
    t[ISYA]    = c.sunAngleTime(18.0, p[ISYA], false);
  }
  double shift = tzMinutes / 60.0 - lon / 15.0;
  for (int i = SUBUH; i < COUNT; i++) {
    double mins = (t[i] + shift) * 60.0;
    if (i != TERBIT) mins += ihtiyat;
    else mins -= ihtiyat;
    if (i == DZUHUR || i == MAGHRIB) mins += 1;   // disamakan dengan tabel Kemenag
    if (adj) mins += adj[i];
    int v = (int)ceil(mins - 0.0001);        // dibulatkan ke atas seperti jadwal Kemenag
    out[i] = ((v % 1440) + 1440) % 1440;
  }
  out[IMSAK] = ((out[SUBUH] - 10 + (adj ? adj[IMSAK] : 0)) % 1440 + 1440) % 1440;
}

} // namespace prayer
