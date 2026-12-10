#!/usr/bin/env bash
# G29 Beacon Defense — reproduce the Linux desktop binary.
#
# Exports the project with the committed `Linux` preset (export_presets.cfg)
# and, if the Godot 4.7.2 Linux export templates are missing, downloads and
# installs them. Requires a Godot 4.7.2 binary on PATH.
#
# Output:
#   build/linux/beacon-defense.x86_64   engine binary (x86_64)
#   build/linux/beacon-defense.pck      game resources
set -euo pipefail
cd "$(dirname "$0")"

GODOT_VERSION="4.7.2"
TPL_VERSION="4.7.2.stable"
TPL_DIR="${HOME}/.local/share/godot/export_templates/${TPL_VERSION}"

GODOT_BIN="$(command -v godot || command -v godot4 || true)"
if [[ -z "$GODOT_BIN" ]]; then
    echo "ERROR: 'godot' not found on PATH. Install Godot ${GODOT_VERSION} and retry." >&2
    echo "  e.g. sudo curl -sSL -o /usr/local/bin/godot \\" >&2
    echo "    https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64 && sudo chmod +x /usr/local/bin/godot" >&2
    exit 1
fi

if [[ ! -f "${TPL_DIR}/linux_release.x86_64" || ! -f "${TPL_DIR}/linux_debug.x86_64" ]]; then
    echo ">> Linux export templates missing — installing Godot ${GODOT_VERSION} templates."
    TMP="$(mktemp -d)"
    trap 'rm -rf "$TMP"' EXIT
    curl -fL -o "$TMP/templates.tpz" \
        "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_export_templates.tpz"
    unzip -q -o "$TMP/templates.tpz" -d "$TMP/tz"
    mkdir -p "$TPL_DIR"
    cp "$TMP/tz/templates/version.txt" "$TPL_DIR/"
    cp "$TMP/tz/templates/linux_debug.x86_64" "$TPL_DIR/"
    cp "$TMP/tz/templates/linux_release.x86_64" "$TPL_DIR/"
fi

echo ">> Exporting with ${GODOT_BIN}..."
"$GODOT_BIN" --headless --path . --import >/dev/null 2>&1 || true
mkdir -p build/linux
"$GODOT_BIN" --headless --path . --export-release "Linux"

echo ">> Built:"
ls -la build/linux/beacon-defense.x86_64 build/linux/beacon-defense.pck
