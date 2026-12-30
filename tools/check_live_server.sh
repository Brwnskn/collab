#!/usr/bin/env bash
# Controlled-environment server + app integration only. No real customer accounts.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERVER_LOG="${RUNNER_TEMP:-/tmp}/collabrater-server.log"
mkdir -p "$(dirname "$SERVER_LOG")"
SERVER_PID=""
cleanup() {
  local rc=$?
  if [[ -n "${SERVER_PID:-}" ]]; then
    kill "$SERVER_PID" 2>/dev/null || true
    for ((i=0; i<30; i++)); do
      kill -0 "$SERVER_PID" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$SERVER_PID" 2>/dev/null; then
      kill -KILL "$SERVER_PID" 2>/dev/null || true
    fi
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  return "$rc"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
if curl --silent --connect-timeout 1 --max-time 2 http://127.0.0.1:8787/ >/dev/null; then
  echo "Port 8787 is already in use; refusing to test an unrelated server." >&2
  exit 1
fi
(cd "$ROOT/server" && exec node src/local.js) >"$SERVER_LOG" 2>&1 &
SERVER_PID=$!
ready=false
for ((i=0; i<60; i++)); do
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    cat "$SERVER_LOG" >&2
    exit 1
  fi
  if grep -q 'CollabRater test site:' "$SERVER_LOG" &&
     curl --fail --silent --connect-timeout 1 --max-time 2 http://127.0.0.1:8787/ >/dev/null; then
    ready=true
    break
  fi
  sleep 0.25
done
if [[ "$ready" != true ]]; then
  cat "$SERVER_LOG" >&2
  echo "Server readiness timed out." >&2
  exit 1
fi
cd "$ROOT/app"
SERVER_LOG="$SERVER_LOG" flutter test test_server/live_test.dart || {
  rc=$?
  cat "$SERVER_LOG" >&2
  exit "$rc"
}
