"""Dipanggil oleh GitHub Actions setelah `flutter create`.
Menambahkan izin Bluetooth, nama aplikasi, dan minSdk ke proyek Android."""
import pathlib
import re
import shutil
import sys

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")

manifest = root / "android/app/src/main/AndroidManifest.xml"
text = manifest.read_text()
perms = """
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
    <uses-feature android:name="android.hardware.bluetooth_le" android:required="true" />
    <uses-permission android:name="android.permission.INTERNET" />
"""
if "BLUETOOTH_SCAN" not in text:
    text = text.replace("<application", perms + "    <application", 1)
text = re.sub(r'android:label="[^"]*"', 'android:label="Jam Matriks"', text, count=1)
manifest.write_text(text)

for name in ("build.gradle", "build.gradle.kts"):
    gradle = root / "android/app" / name
    if gradle.exists():
        g = gradle.read_text().replace("flutter.minSdkVersion", "21")
        gradle.write_text(g)

# Ikon aplikasi (biru-putih) -> timpa ikon bawaan Flutter
icons = root / "assets/android_res"
if icons.exists():
    shutil.copytree(icons, root / "android/app/src/main/res", dirs_exist_ok=True)

print("Android project patched")
