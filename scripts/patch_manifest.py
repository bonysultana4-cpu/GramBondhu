from pathlib import Path
import re

p = Path("android/app/src/main/AndroidManifest.xml")
s = p.read_text(encoding="utf-8")

names = [
    "ACCESS_WIFI_STATE",
    "CHANGE_WIFI_STATE",
    "BLUETOOTH",
    "BLUETOOTH_ADMIN",
    "ACCESS_COARSE_LOCATION",
    "ACCESS_FINE_LOCATION",
    "BLUETOOTH_ADVERTISE",
    "BLUETOOTH_CONNECT",
    "BLUETOOTH_SCAN",
    "NEARBY_WIFI_DEVICES",
]

for name in names:
    pattern = (
        r'\s*<uses-permission\b'
        r'(?=[^>]*android:name="android\.permission\.'
        + re.escape(name) +
        r'")[^>]*/>'
    )
    s = re.sub(pattern, '', s)

permissions = [
    '<uses-permission android:name="android.permission.ACCESS_WIFI_STATE" />',
    '<uses-permission android:name="android.permission.CHANGE_WIFI_STATE" />',
    '<uses-permission android:maxSdkVersion="30" android:name="android.permission.BLUETOOTH" />',
    '<uses-permission android:maxSdkVersion="30" android:name="android.permission.BLUETOOTH_ADMIN" />',
    '<uses-permission android:maxSdkVersion="32" android:name="android.permission.ACCESS_COARSE_LOCATION" />',
    '<uses-permission android:maxSdkVersion="32" android:name="android.permission.ACCESS_FINE_LOCATION" />',
    '<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE" />',
    '<uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />',
    '<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />',
    '<uses-permission android:name="android.permission.NEARBY_WIFI_DEVICES" android:usesPermissionFlags="neverForLocation" />',
]

marker = "<application"
if marker not in s:
    raise SystemExit("ERROR: application tag পাওয়া যায়নি")

s = s.replace(
    marker,
    "\n".join(permissions) + "\n    " + marker,
    1
)

p.write_text(s, encoding="utf-8")
print("Manifest permission script corrected.")
