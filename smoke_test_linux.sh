#!/usr/bin/env bash
# G29 Beacon Defense — automated Linux desktop smoke test (no display).
#
# Starts the EXPORTED binary (build/linux/beacon-defense.x86_64) headless and
# verifies, without any human visual inspection:
#   1. clean startup   — `--headless --quit` exits 0 with no engine errors
#   2. completed wave  — `--headless -- --smoke` plays a full wave loop to
#      victory (state=3) with no leaks, then exits 0
#   3. valid .pck      — the PCK magic header is "GDPC" (Godot 4 pack)
#
# Run from the repo root after a build:
#   ./smoke_test_linux.sh            # 20 waves (default)
#   SMOKE_WAVES=8 ./smoke_test_linux.sh
set -euo pipefail
cd "$(dirname "$0")"

BIN="build/linux/beacon-defense.x86_64"
PCK="build/linux/beacon-defense.pck"
WAVES="${SMOKE_WAVES:-20}"

fail() { echo "SMOKE FAIL: $*" >&2; exit 1; }

[[ -x "$BIN" ]] || fail "missing $BIN — run ./build-linux.sh first"
[[ -f "$PCK" ]] || fail "missing $PCK — run ./build-linux.sh first"

# 3) valid .pck (magic header)
MAGIC="$(head -c 4 "$PCK")"
[[ "$MAGIC" == "GDPC" ]] || fail "bad .pck magic header: '$MAGIC' (want GDPC)"

# 1) clean startup
echo "--- smoke: clean startup (--headless --quit) ---"
LOG="$(mktemp)"
set +e
"$BIN" --headless --quit >"$LOG" 2>&1
RC=$?
set -e
if [[ $RC -ne 0 ]]; then
    cat "$LOG"; rm -f "$LOG"; fail "clean startup exited non-zero ($RC)"
fi
if grep -qE "SCRIPT ERROR|ERROR:" "$LOG"; then
    cat "$LOG"; rm -f "$LOG"; fail "clean startup logged errors"
fi
rm -f "$LOG"
echo "OK: clean startup (exit 0, no errors)"

# 2) completed wave loop
echo "--- smoke: wave loop (${WAVES} waves) ---"
OUT="$("$BIN" --headless -- --smoke-waves "$WAVES" 2>&1)" || fail "wave loop exited non-zero"
echo "$OUT"
SUMMARY="$(echo "$OUT" | grep 'SMOKE END' || true)"
[[ -n "$SUMMARY" ]] || fail "no SMOKE END summary line"
echo "$SUMMARY" | grep -q "state=3" || fail "wave loop did not reach victory (state != 3)"
echo "$SUMMARY" | grep -q "waves_completed=${WAVES}" || fail "waves_completed != ${WAVES}"
echo "$SUMMARY" | grep -q "leaks=0" || fail "enemies leaked (leaks != 0)"

echo "SMOKE TEST PASSED: clean startup + ${WAVES}-wave victory, no leaks"
