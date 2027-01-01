#!/usr/bin/env bash
# Uses the real app on a pretend phone, then installs the finished copy and opens it. Run from the app folder.
set -euo pipefail
pictures=${1:?a folder for the pictures}
app=com.bsquared.collabrater.test
# No word to the phone may wait for ever, not even a small one.
adb() { timeout --kill-after=30s "${LIMIT:-5m}" adb "$@"; }
python3 ../tools/android_check.py "$pictures" &
helper=$!
# Dec 31, 2026: with every voice inside, the first copy for these three tests was 1.1 GB, and Android 9 never finished putting it on. It stood still for 48 minutes.
# The three tests only use the English ear and the shared voice, so the other voices wait outside. The finished copy further down has them all.
voice=assets/voice
aside=$(mktemp -d)
voices_back() { find "$aside" -type f -exec mv {} "$voice/" \; ; }
# A test that stands still ends after 20 minutes and shows what the phone said.
try() { timeout --kill-after=30s 20m "$@"; }
# The copy goes to the phone first and is put on from there.
put_on() {
  LIMIT=15m adb push "$1" /data/local/tmp/copy.apk
  LIMIT=15m adb shell pm install -r /data/local/tmp/copy.apk | tee /tmp/put-on.txt
  grep -q '^Success' /tmp/put-on.txt
  adb shell rm /data/local/tmp/copy.apk
}
cleanup() {
  local rc=$?
  if [ "$rc" -ne 0 ]; then
    adb logcat -d | tail -n 120 || true
  fi
  adb shell am force-stop "$app" 2>/dev/null || true
  kill "$helper" 2>/dev/null || true
  wait "$helper" 2>/dev/null || true
  voices_back
  return "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
adb shell settings put secure show_ime_with_hard_keyboard 0
adb shell df -h /data
find "$voice" -maxdepth 1 -type f \( -name 'world-*' -o -name 'bengali-*' -o -name 'voice-bn*' -o -name 'voice-ga*' -o -name 'voice-mt*' -o -name 'voice-zh*' \) -exec mv {} "$aside/" \;
du -sh "$voice" "$aside"

try flutter test integration_test/storage_mode_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=false
try flutter test integration_test/storage_mode_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=true
fixture="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-0}-$$"
try flutter test integration_test/android_test.dart -d emulator-5554 --dart-define=PRACTICE=true --dart-define=KEYS=true --dart-define=TEST_FAKE_AI=true "--dart-define=CI_TEST_RUN=$fixture" --dart-define=PICTURES=http://10.0.2.2:9999 || { adb logcat -d -s CollabRater:V | tail -20; exit 1; }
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
put_on "$copy"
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
put_on "$copy"
