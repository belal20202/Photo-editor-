#!/usr/bin/env bash
set -e

# 1) MainActivity مع كود الحفظ في مجلد التحميلات
MAIN=$(find android/app/src/main -name MainActivity.kt | head -n1)
PKG=$(grep -m1 '^package ' "$MAIN" | awk '{print $2}')
sed "s/__PACKAGE__/$PKG/" tools/MainActivity.kt.template > "$MAIN"
echo "MainActivity patched: $MAIN (package $PKG)"

MANIFEST=android/app/src/main/AndroidManifest.xml

# 2) اسم التطبيق
sed -i 's/android:label="[^"]*"/android:label="استوديو الصور"/' "$MANIFEST"

# 3) صلاحية الإنترنت (لتحميل الخطوط من Google Fonts أول مرة فقط)
if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  sed -i 's|<application|<uses-permission android:name="android.permission.INTERNET"/>\n    <application|' "$MANIFEST"
fi

# 4) حذف اختبار القالب الافتراضي
rm -f test/widget_test.dart
