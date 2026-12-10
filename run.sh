#!/usr/bin/env bash
# G29 Beacon Defense — Linux desktop launcher (one command after git clone).
#
#   ./run.sh                          build the binary if missing, then launch
#   ./run.sh --headless -- --smoke    headless smoke run (server/CI verification)
#
# Launches the exported desktop binary at build/linux/beacon-defense.x86_64.
# If it isn't present (e.g. a source-only checkout), the binary is built first
# via ./build-linux.sh (which needs a Godot 4.7.2 binary on PATH).
set -euo pipefail
cd "$(dirname "$0")"

BIN="build/linux/beacon-defense.x86_64"

if [[ ! -x "$BIN" ]]; then
    echo ">> $BIN not found — building the Linux export first."
    ./build-linux.sh
fi

exec "$BIN" "$@"
