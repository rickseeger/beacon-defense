# Building the Android APK

Beacon Defense is a Godot 4.7.2 project. This documents how to reproduce the
signed, installable debug APK from a clean checkout on Ubuntu.

The produced APK is signed with the Android debug key (a per-developer secret,
NOT committed). APK signature schemes v2 + v3 are applied by `apksigner`.

## 1. Toolchain (one-time)

Exact engine version is pinned by `project.godot` (`config_version=5`,
features `4.3`) and by the export templates tag below: **Godot 4.7.2 stable**.

Required:

- Godot 4.7.2 stable (Linux x86_64 editor/binary)
- OpenJDK 17
- Android SDK command-line tools (latest)
- Godot Android export templates `4.7.2.stable`

### 1a. Install Godot + JDK 17 (Ubuntu)

    # Godot binary (4.7.2 stable, Linux x86_64)
    sudo curl -sSL -o /usr/local/bin/godot \
      https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64
    sudo chmod +x /usr/local/bin/godot

    # JDK 17 (provides java + keytool)
    sudo apt-get update
    sudo apt-get install -y openjdk-17-jdk-headless

### 1b. Install Android SDK + accept licenses

    export ANDROID_HOME=/opt/android-sdk
    mkdir -p "$ANDROID_HOME/cmdline-tools"
    curl -sSL -o /tmp/cmdline-tools.zip \
      https://dl.google.com/android/repository/commandlinetools-linux-9862592_latest.zip
    unzip -q -o /tmp/cmdline-tools.zip -d "$ANDROID_HOME/cmdline-tools"
    mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest"

    "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" --licenses < /dev/null
    "$ANDROID_HOME/cmdline-tools/latest/bin/sdkmanager" \
      "platform-tools" \
      "platforms;android-34" \
      "platforms;android-35" \
      "build-tools;34.0.0" \
      "build-tools;35.0.1"

(The export actually resolves `apksigner`/`zipalign` from `build-tools;34.0.0`,
which is the version matching the pre-built template's target SDK.)

### 1c. Install Godot Android export templates (4.7.2.stable)

    curl -sSL -o /tmp/templates.tpz \
      https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz
    unzip -q -o /tmp/templates.tpz -d /tmp/tz
    mkdir -p ~/.local/share/godot/export_templates/4.7.2.stable
    cp /tmp/tz/templates/{version.txt,android_debug.apk,android_release.apk,android_source.zip} \
      ~/.local/share/godot/export_templates/4.7.2.stable/

## 2. Debug keystore (per-developer, NOT committed)

    keytool -genkeypair -v \
      -keystore ~/.android/debug.keystore \
      -alias androiddebugkey \
      -keyalg RSA -keysize 2048 -validity 10000 \
      -storepass android -keypass android \
      -dname "CN=Android Debug,O=Android,C=US"

## 3. Configure Godot editor settings

Edit `~/.config/godot/editor_settings-4.7.tres` (generate once with
`godot --headless --editor --quit`), and set:

    export/android/android_sdk_path = "/opt/android-sdk"
    export/android/java_sdk_path = "/usr/lib/jvm/java-17-openjdk-amd64"
    export/android/debug_keystore = "/root/.android/debug.keystore"
    export/android/debug_keystore_pass = "android"

## 4. Export the APK

From the repo root (the `Android` preset is already in `export_presets.cfg`):

    mkdir -p build/android
    export ANDROID_HOME=/opt/android-sdk
    export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$HOME/.android/debug.keystore"
    export GODOT_ANDROID_KEYSTORE_RELEASE_USER=androiddebugkey
    export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=android
    godot --headless --export-release Android

Output: `build/android/beacon-defense.apk` (signed, v2+v3 signatures).

## 5. Verify

    /opt/android-sdk/build-tools/34.0.0/apksigner verify --print-certs \
      build/android/beacon-defense.apk   # -> "Verifies"

## Notes

- `project.godot` sets `textures/vram_compression/import_etc2_astc=true`
  (required for Android export) and uses the `gl_compatibility` renderer.
- `export_presets.cfg` builds `arm64-v8a` + `armeabi-v7a` using the
  pre-built templates (no Gradle build), package `com.gseeger.beacondefense`.
- The debug keystore is intentionally left out of git; the release signing
  path is injected at export time via `GODOT_ANDROID_KEYSTORE_RELEASE_*`
  environment variables, so the committed `export_presets.cfg` stays portable.
