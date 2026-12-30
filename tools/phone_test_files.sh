#!/usr/bin/env bash
# Makes the two files Google's Test Lab needs, and leaves them on a branch of their own. Run from the app folder,
# after `flutter build apk`. GitHub refuses files over 100 MB, so each is cut into pieces; `cat name.apk.part-* > name.apk` joins them.
set -euo pipefail
# Where to push. Without it, the two files stay in build/phones.
to=${1:-}
defines=$(for d in PRACTICE=true KEYS=true TEST_FAKE_AI=true "CI_TEST_RUN=${GITHUB_RUN_ID:-phones}" PICTURES=none; do printf '%s' "$d" | base64 | tr -d '\n'; echo; done | paste -sd, -)
test=$PWD/integration_test/phones_test.dart
# Puts the test helper back in; a finished copy leaves it out.
flutter build apk --debug --config-only --target "$test"
(
  cd android
  ./gradlew --no-daemon app:assembleDebug app:assembleDebugAndroidTest \
    -Ptarget="$test" -Pdart-defines="$defines" -Ptarget-platform=android-arm64
)
cd build/app/outputs
if [ -z "$to" ]; then
  mkdir -p ../../phones
  cp apk/debug/app-debug.apk ../../phones/CollabRater-for-Google-phones.apk
  cp apk/androidTest/debug/app-debug-androidTest.apk ../../phones/CollabRater-phone-test.apk
  exit
fi
out=$(mktemp -d)
split -b 90m apk/debug/app-debug.apk "$out/CollabRater-for-Google-phones.apk.part-"
split -b 90m apk/androidTest/debug/app-debug-androidTest.apk "$out/CollabRater-phone-test.apk.part-"
ls -l "$out"
cd "$out"
git init -q -b android-phone-test
git add . && git -c user.name=Claude -c user.email=noreply@anthropic.com commit -qm "Files for Google's Test Lab, from ${GITHUB_SHA::7}"
git push -qf "$to" android-phone-test
