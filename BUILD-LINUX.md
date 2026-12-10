# Building and running the Linux desktop build

Beacon Defense is a Godot 4.7.2 project. The Linux desktop build is exported
with the committed `Linux` preset in `export_presets.cfg`, producing a
`build/linux/beacon-defense.x86_64` engine binary plus
`build/linux/beacon-defense.pck` (game resources, shipped uncompressed beside
the binary).

The exported binary + .pck are committed to the repo, so a playtester can
launch the game with a single command after `git clone` — no Godot install, no
checksum/wget ceremony.

## Play (one command)

    git clone git@github.com:rickseeger/beacon-defense.git
    cd beacon-defense
    ./run.sh

`./run.sh` launches the pre-built desktop binary directly. If the binary is
absent (e.g. a source-only checkout), it builds it first via `./build-linux.sh`.

## Reproduce the binary

Requires a Godot 4.7.2 binary on PATH. If the Linux export templates
(`4.7.2.stable`) are missing, the script downloads and installs them
automatically.

    ./build-linux.sh

Outputs:

    build/linux/beacon-defense.x86_64   # 73 MB engine binary (x86_64, gl_compatibility renderer)
    build/linux/beacon-defense.pck      # game resources

## Automated smoke test (no display)

Verifies the exported binary headlessly — clean startup, a full 20-wave loop to
victory, and a valid .pck header — without any human visual inspection:

    ./smoke_test_linux.sh            # 20 waves (default)
    SMOKE_WAVES=8 ./smoke_test_linux.sh

The smoke test drives the exported binary's built-in `--smoke` mode
(`scripts/main.gd` `_run_smoke_test`): a deterministic auto-place/upgrade
strategy plays every wave headlessly and prints one `SMOKE END state=...`
summary line that the script asserts against (state=3 victory, no leaks).

## The Linux export preset

`export_presets.cfg` preset `Linux` (id `preset.1`):

- platform `Linux`, architecture `x86_64`
- `binary_format/embed_pck=false` — the .pck ships alongside the binary
- renderer `gl_compatibility` (same as the project), textures `s3tc_bptc`

## Notes

- Requires a 64-bit x86_64 Linux with a graphics stack (the project uses the
  `gl_compatibility` renderer). Built and smoke-tested on Ubuntu-based Linux
  (Pop!_OS is the target laptop).
- Placeholder art/sound only: this build's purpose is balance/feel playtest;
  visual/audio polish awaits separate art/sound decisions.
- The Android APK pipeline is documented separately in `BUILD-ANDROID.md`.
