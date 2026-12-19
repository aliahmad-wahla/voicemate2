#!/usr/bin/env bash
# Builds build/app/outputs/flutter-apk/app-release.apk
# Requires: Flutter SDK (stable) + Android SDK (Android Studio installs both).
set -euo pipefail
cd "$(dirname "$0")"

# 1. Generate the Android runner (only the first time)
if [ ! -d android ]; then
  flutter create --org com.kfueit --project-name voicemate --platforms android .
fi

# 2. Apply VoiceMate's native code + permissions
cp android_overlay/AndroidManifest.xml android/app/src/main/AndroidManifest.xml
KT_DIR="android/app/src/main/kotlin/com/kfueit/voicemate"
mkdir -p "$KT_DIR"
find android/app/src/main -name 'MainActivity.*' -not -path "$KT_DIR/*" -delete
cp android_overlay/MainActivity.kt "$KT_DIR/MainActivity.kt"

# 3. Build
flutter pub get
flutter build apk --release
echo
echo "APK: $(pwd)/build/app/outputs/flutter-apk/app-release.apk"
