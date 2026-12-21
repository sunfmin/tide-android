# tide-android

Build small Android prototypes from a scene graph. A MoonBit CLI generates a Java project, checks its navigation, replays scenarios offline and runs native UI tests with screenshot comparison. Inspired by [tide-xcode](https://github.com/sunfmin/tide-xcode).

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

## Test on a device

`tide-android device Walk` 会重新构建并安装应用及独立的测试 APK，按场景执行点击，检查页面、文字和按钮，再为每一步生成截图。返回的 `gallery` 是可独立打开的离线 HTML。首次查看并认可截图后，可将那次运行目录作为 `--baseline`，对比下一版。

Connect an authorized, unlocked Android 8+ device. Use a dedicated app ID. The command uses the build toolchain above plus `adb`, `jq`, `base64` and `timeout`. Specify `--serial` or `ANDROID_SERIAL` if several devices are available.

```sh
adb devices -l
tide-android device Walk > run.json
jq -r .gallery run.json
# Review the gallery, then compare on the same device with the same display settings.
baseline=$(dirname "$(jq -r .report run.json)")
tide-android device Walk --baseline "$PWD/$baseline"
```

Offline replay must pass first. The command replaces the app and a test-only APK named `<app ID>.tidetest` with the same local debug signature, for the active user. Both remain installed. Each scenario restarts the app's task without clearing stored data. The [runner](host/DeviceRunner.java) sends touch events inside the activity, checks the scene tag, text and enabled buttons, and uses PixelCopy on that window's content area. The normal APK contains no instrumentation. Earlier starter projects without scene tags require distinct titles. For duplicate titles, set `page.setTag("tide.scene:" + id)` in `show`, as in the current template.

A successful run returns paths to `report.json` and a self-contained `index.html`, plus the frame count. A fresh directory under `Walk/build/device/` contains one PNG per starting screen and per step. The starter covers five screens in three scenarios with ten taps and thirteen captures. The report lists **expected** destinations alongside each image. A missing frame, incorrect UI, blank image or any pixel difference fails the command. For a failed run, open the report named in `faults[0].fix` and its sibling gallery. The reference directory must be a previous passing run with the same app ID and paths. Baselines are never updated automatically.

## Scope and tests

The first version handles fixed screens and explicit button transitions. Replay checks the graph in memory. It cannot detect rendering issues or changes made only to native event handlers. Use `device` to test those handlers and compare static screens. Animated or changing content can introduce pixel differences. There is no Gradle, Compose, remote driver or store publishing step.

```sh
moon fmt --check
moon check --deny-warn --target native
moon prove
moon test --target native
tests/smoke.sh "$(command -v tide-android)"  # append --apk for the local build test
tests/device.sh  # JDK 17 on PATH, jq, base64 and timeout. No phone required.
```

The CLI follows the [tide-cli](https://github.com/sunfmin/tide-cli) command structure. Use `tide-android --help` for the command index and `tide-android <command> --help` for details. Commands return JSON, including structured errors. [Agent instructions](skills/tide-android/SKILL.md) describe the workflow.
