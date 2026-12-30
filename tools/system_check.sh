#!/usr/bin/env bash
# Uses the real app on this Mac (mac), on this Linux computer (linux), or on a pretend iPhone or iPad (phone). Run from the app folder.
set -euo pipefail
kind=$1 device=$2 pictures=$3
python3 ../tools/system_pictures.py "$pictures" "$kind" &
helper=$!
trap 'kill $helper 2>/dev/null || true; python3 ../tools/show_pictures.py "$pictures" || true' EXIT
fixture="${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-0}-$$"
flutter test integration_test/system_test.dart -d "$device" --dart-define=PRACTICE=true --dart-define=KEYS=true --dart-define=TEST_FAKE_AI=true "--dart-define=CI_TEST_RUN=$fixture" --dart-define=PICTURES=http://127.0.0.1:9999
