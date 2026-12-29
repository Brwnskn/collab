#!/usr/bin/env bash
# Tries only sound and video on the pretend phone. Run from the app folder.
flutter test integration_test/android_test.dart -d emulator-5554 --plain-name 'sounds are opened' --dart-define=PRACTICE=true
said=$?
adb logcat -d -s CollabRater:V
exit $said
