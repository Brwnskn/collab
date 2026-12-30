#!/usr/bin/env bash
# Uses the real app on a pretend phone, then installs the finished copy and opens it. Run from the app folder.
set -euo pipefail
pictures=${1:?a folder for the pictures}
app=com.bsquared.collabrater.test
python3 ../tools/android_check.py "$pictures" &
helper=$!
cleanup() {
  local rc=$?
  [ "$rc" -eq 0 ] || adb logcat -d | tail -n 120 || true
  kill "$helper" 2>/dev/null || true
  wait "$helper" 2>/dev/null || true
  python3 ../tools/show_pictures.py "$pictures" || true
  exit "$rc"
}
trap cleanup EXIT
adb shell settings put secure show_ime_with_hard_keyboard 0

for keys in false true; do
  flutter test integration_test/storage_mode_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=$keys
done
flutter test integration_test/android_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=true --dart-define=TEST_FAKE_AI=true "--dart-define=CI_TEST_RUN=${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-0}-$$" --dart-define=PICTURES=http://10.0.2.2:9999 || { adb logcat -d -s CollabRater:V | tail -20; exit 1; }
adb logcat -d -s CollabRater:V | tail -20
# Old Android has no Documents folder, and says so with an error.
pkill -f 'GradleDaemon|KotlinCompileDaemon' || true

# Android 10 and newer get the app's own folder. Older phones ask where to save.
if [ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -ge 29 ]; then
  adb shell 'ls -l /sdcard/Download/CollabRater/Documents' | grep -i "test plan.*pdf"
else
  adb shell 'ls -l /sdcard/Download /sdcard/Documents 2>/dev/null || true' | grep -i "test plan.*pdf"
fi

adb uninstall $app || true
copy=${COPY:-/tmp/pretend.apk}
adb install -r "$copy"
adb logcat -c
adb shell am start -W -n $app/com.bsquared.collabrater.MainActivity
# The opening page comes first.
sleep 1
adb exec-out screencap -p > "$pictures/9-first.png"
sleep 19
adb exec-out screencap -p > "$pictures/9-opened.png"
adb shell pidof $app || { adb logcat -d | tail -150; echo "The app closed by itself"; exit 1; }
! adb logcat -d | grep -A25 "FATAL EXCEPTION" || exit 1
# Installing over an older copy must work, or testers would lose their chats.
adb install -r "$copy"
