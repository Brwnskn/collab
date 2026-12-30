#!/usr/bin/env bash
# Uses the real app on a pretend phone, then installs the finished copy and opens it. Run from the app folder.
set -euo pipefail
pictures=${1:?a folder for the pictures}
app=com.bsquared.collabrater.test
python3 ../tools/android_check.py "$pictures" &
helper=$!
cleanup() {
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    adb logcat -d | tail -n 120 || true
  fi
  adb shell am force-stop "$app" 2>/dev/null || true
  kill "$helper" 2>/dev/null || true
  wait "$helper" 2>/dev/null || true
  return "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
adb shell settings put secure show_ime_with_hard_keyboard 0

flutter test integration_test/storage_mode_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=false
flutter test integration_test/storage_mode_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=true
fixture="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-0}-$$"
flutter test integration_test/android_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=true --dart-define=TEST_FAKE_AI=true "--dart-define=CI_TEST_RUN=$fixture" --dart-define=PICTURES=http://10.0.2.2:9999 || { adb logcat -d -s CollabRater:V | tail -20; exit 1; }
adb logcat -d -s CollabRater:V | tail -20
# Old Android has no Documents folder, and says so with an error.
pkill -f 'GradleDaemon|KotlinCompileDaemon' || true

# Android 10 and newer get the app's own folder. Older phones ask where to save.
if [ "$(adb shell getprop ro.build.version.sdk | tr -d '\r')" -ge 29 ]; then
  adb shell 'ls -l /sdcard/Download/CollabRater/Documents' | grep -i "test plan.*pdf"
else
  adb shell 'ls -l /sdcard/Download /sdcard/Documents 2>/dev/null || true' | grep -i "test plan.*pdf"
fi

if adb shell pm path "$app" | grep -q "^package:"; then
  adb uninstall "$app"
fi
copy=${COPY:-/tmp/pretend.apk}
adb install -r "$copy"
adb shell pm path "$app" | grep -q "^package:"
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
