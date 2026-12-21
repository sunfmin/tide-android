# tide-android

Build small Android prototypes from a scene graph. A MoonBit CLI generates a Java project, checks its navigation, replays scenarios offline and builds a debug APK. Inspired by [tide-xcode](https://github.com/sunfmin/tide-xcode).

用一份场景文件描述界面和按钮跳转。示例「山海一日」可以选择海岸线或山林线，查看详情，确认或重选。命令行可以离线验证这些流程，Omalauncher 可以直接预览，独立 APK 使用 Android 原生 Views。

<img src="docs/preview.png" width="255" alt="Omalauncher preview of 山海一日 with two route choices">

## Try it

With a recent native MoonBit toolchain, a C compiler and a POSIX shell, run from this checkout. The Android SDK is optional until the APK step.

```sh
moon build --target native --release cmd/main
mkdir -p "$HOME/.local/bin"
install -m 755 _build/native/release/build/cmd/main/main.exe "$HOME/.local/bin/tide-android"
export PATH="$HOME/.local/bin:$PATH"

tide-android doctor
tide-android new Walk --id org.example.walk
tide-android check Walk
tide-android replay Walk
```

The starter has five scenes and three scenarios. Edit [assets/app.json](template/assets/app.json) in the generated project to change the screen text and destinations. Each action has a stable ID, a visible label and a target. Change the corresponding steps in [scenarios.json](template/scenarios.json) when the intended behavior changes. Every scenario starts at the initial scene.

For example, change the first scenario's second expectation from `bysea` to `byhill`. Replay will report `coast-round-trip step 2: coast.choose expected byhill, got bysea`. Build stops before compilation on any such failure. Restore the expectation before continuing.

## Run on Android

- **Omalauncher** — Run `tide-android preview Walk` in the launcher's Linux terminal. Open **Tide 预览**. This replaces one generated preview slot and runs `owl-check`. Run the command again after editing. The snapshot uses the starter layout and artwork. It shares the scene data with the APK and does not execute Java.
- **Standalone APK** — Run `tide-android build Walk`. The output is `Walk/build/app-debug.apk` for Android 8.0 and up. The builder checks alignment and signature. Installation and distribution are separate steps. Edit `src/MainActivity.java`, `res/` and the launcher label in `AndroidManifest.xml` for native customization.

The SDK build path uses Bash, JDK 17, `ANDROID_HOME`, platform 34 and build-tools 34.0.0. Set `TIDE_ANDROID_BUILD_TOOLS` to use a different build-tools directory. On ARM Linux inside Android, [the build adapter](host/android.sh) also supports an extracted local bundle via `TIDE_ANDROID_TOOLS` with OpenJDK 17, Android tools and libraries under `usr/`, plus `android-34/android.jar` and `dx.jar`. No SDK, signing keys or prebuilt binaries are included.

The local debug key is created in `$XDG_DATA_HOME/tide-android/debug.p12` (default `~/.local/share/tide-android/debug.p12`). Use it for development only.

## Scope and tests

The first version handles fixed screens and explicit button transitions. Replay checks the graph in memory. It cannot detect rendering issues or changes made only to native event handlers. There is no Gradle, Compose, remote driver or store publishing step.

```sh
moon fmt --check
moon check --deny-warn --target native
moon prove
moon test --target native
tests/smoke.sh "$(command -v tide-android)"  # append --apk for the local build test
```

The CLI follows the [tide-cli](https://github.com/sunfmin/tide-cli) command structure. Use `tide-android --help` for the command index and `tide-android <command> --help` for details. Commands return JSON, including structured errors. [Agent instructions](skills/tide-android/SKILL.md) describe the workflow.
