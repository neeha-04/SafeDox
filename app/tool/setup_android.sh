#!/usr/bin/env bash
# Run once after `flutter create --org com.safedox --project-name safedox_app --platforms=android .`
# Adds: INTERNET permission, app name, launcher icon, and native screenshot blocking (FLAG_SECURE).
set -euo pipefail
cd "$(dirname "$0")/.."

# 0. `flutter create` adds a stock test/widget_test.dart that refers to a MyApp class this project does not have;
#    it would make `flutter analyze` and `flutter test` fail, so remove it.
rm -f test/widget_test.dart

MANIFEST=android/app/src/main/AndroidManifest.xml
[ -f "$MANIFEST" ] || { echo "Run 'flutter create' first (see README)."; exit 1; }

# 1. internet permission (the default release manifest does not include it)
if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  sed -i 's#<application#<uses-permission android:name="android.permission.INTERNET"/>\n    <application#' "$MANIFEST"
fi

# 2. app name
sed -i 's#android:label="[^"]*"#android:label="SafeDox"#' "$MANIFEST"

# 3. screenshot / screen-recording blocking
KT=$(find android/app/src/main -name MainActivity.kt | head -n1)
[ -n "$KT" ] || { echo "MainActivity.kt not found"; exit 1; }
PKG=$(grep -m1 '^package ' "$KT" | sed 's/package //')
cat > "$KT" <<KOTLIN
package $PKG

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "safedox/secure").setMethodCallHandler { call, result ->
            when (call.method) {
                "enable" -> { window.addFlags(WindowManager.LayoutParams.FLAG_SECURE); result.success(true) }
                "disable" -> { window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE); result.success(true) }
                else -> result.notImplemented()
            }
        }
    }
}
KOTLIN

# 4. launcher icon from the web app's icon (needs Python + Pillow; skipped quietly if unavailable)
ICON=../web/icons/icon-512.png
if [ -f "$ICON" ] && python3 -c "import PIL" 2>/dev/null; then
  python3 - <<'PY'
from PIL import Image
src = Image.open("../web/icons/icon-512.png").convert("RGBA")
for d, s in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
    src.resize((s, s), Image.LANCZOS).save(f"android/app/src/main/res/mipmap-{d}/ic_launcher.png")
print("launcher icons written")
PY
else
  echo "Skipping launcher icon (Pillow not installed: pip install pillow)"
fi
echo "Android project ready."
