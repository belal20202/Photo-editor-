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

# 5) تعطيل فحص lint أثناء بناء النسخة النهائية (يتعطل داخل مكتبات الإضافات ولا يؤثر على التطبيق)
if [ -f android/build.gradle.kts ]; then
  cat >> android/build.gradle.kts <<'KTS'

subprojects {
    tasks.configureEach {
        if (name.startsWith("lintVital") || name == "lintAnalyzeRelease") {
            enabled = false
        }
    }
}
KTS
  echo "lint disabled (kts)"
elif [ -f android/build.gradle ]; then
  cat >> android/build.gradle <<'GRADLE'

subprojects {
    tasks.configureEach { task ->
        if (task.name.startsWith('lintVital') || task.name == 'lintAnalyzeRelease') {
            task.enabled = false
        }
    }
}
GRADLE
  echo "lint disabled (groovy)"
fi
