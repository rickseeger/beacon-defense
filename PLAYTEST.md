# Beacon Defense — Playtest (final release build)

This build is the **final release slice**: grimdark storybook art (12 AI-painted
sprites), dark-cinematic audio (10 curated WAVs + looping ambient bed), and the
tuned balance sweep — all baked into the committed artifacts below, rebuilt from
HEAD (`f4d5cc0`).

## Play on Linux desktop (one command)

    git clone git@github.com:rickseeger/beacon-defense.git
    cd beacon-defense
    ./run.sh

`./run.sh` launches the pre-built desktop binary directly — no Godot install, no
build step. (If the binary is missing it builds it first via `./build-linux.sh`.)

## Sideload on Android (one command)

    adb install build/android/beacon-defense.apk

The APK lives at the exact path `build/android/beacon-defense.apk`
(package `com.gseeger.beacondefense`, min SDK 24, signed debug build with
v2 + v3 signature schemes).

## What's in this build

- **Art:** 12 grimdark storybook sprites (terrain, core, 4 tower types, 5 enemy
  roles, blocker soldier) — see `art/CHARACTER_SHEET.md`.
- **Audio:** dark-cinematic SFX + a looping ambient drone bed — see
  `audio/ATTRIBUTION.md` for sources.
- **Balance:** the tuned default economy (kill gold down, artillery build cost
  down) with four difficulty-curve criteria passing.

## Build / verification (reproduce)

    ./build-linux.sh                    # Linux binary + .pck
    ./smoke_test_linux.sh               # headless 20-wave victory (no display)
    godot --headless --path . --script res://tests/test_runner.gd   # main suite
    # ...plus test_balance_harness.gd, test_balance_metrics.gd, test_bot_strategies.gd

Android export: `godot --headless --export-release Android` (see
`BUILD-ANDROID.md`).
