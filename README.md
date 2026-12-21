# tide-android

Build small Android prototypes from a scene graph. A MoonBit CLI generates a Java Views or Kotlin Jetpack Compose project, checks its navigation, replays scenarios offline and runs native UI tests with screenshot comparison. Inspired by [tide-xcode](https://github.com/sunfmin/tide-xcode).

默认示例「山海一日」演示页面跳转，加上 `--ui compose` 可以生成 Kotlin 和 Jetpack Compose 工程。`--template todo` 会创建可直接使用的 Android 待办应用，支持输入、编辑、勾选、筛选、删除确认和失败重试。命令行能离线验证预期状态，再用手机实际操作每个控件。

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

## Todo starter

<img src="docs/todo.png" width="900" alt="Tide Todo on Android with a task list, an editable title and a completed task filter">

```sh
tide-android new todo-tide-android --template todo
tide-android check todo-tide-android
tide-android replay todo-tide-android
tide-android build todo-tide-android
tide-android device todo-tide-android
```

This template selects Compose automatically and uses `local.tide.todo` by default. Tap the circle to complete or reopen a task. Tap its title to edit or delete. Normal launches start empty and store tasks in private app preferences. Uninstalling or clearing app data removes that list. There is no account or network sync.

The [fixture file](templates/todo/assets/app.json) supplies independent test data. Each [scenario](templates/todo/scenarios.json) begins with the sample list, an empty list or a simulated load error. The MoonBit [model](graph/todo.mbt) predicts the UI after every action. Instrumentation then sets text using Compose semantics, dispatches touches within the activity, and checks the visible order, titles, completion state, progress, active filter, editor text, save button and deletion target. The seven starter scenarios capture 30 frames. [Read the Todo test format](docs/todo.md).

### Record and replay

调试版首页点「录制」进入示例清单，操作后点录制栏的「完成」。命令行会把这次操作转成可编辑的测试，先离线校验，再追加到 `scenarios.json`。录制会保存输入的标题，请使用示例文字。[查看录制步骤与隐私说明](docs/todo.md#record-a-scenario-on-the-phone)。

```sh
tide-android record todo-tide-android --mode list
tide-android record todo-tide-android --mode import --name add-task
tide-android device todo-tide-android
```

## Kotlin, Jetpack Compose and Material 3

<img src="docs/compose.png" width="900" alt="The same Android home screen in light mode, dark mode and at 150 percent font scale">

Real device captures of the same scene in light mode, dark mode and at 150% font scale.

```sh
tide-android doctor --ui compose
tide-android new Coast --ui compose --id org.example.coast
tide-android replay Coast
tide-android build Coast
tide-android device Coast
```

Both Walk templates use identical JSON files. To try another UI, create a fresh Walk project with a distinct app ID, copy over `assets/app.json` and `scenarios.json`, then rerun `check` and `replay`. The default app IDs are `local.tide.walk` for Views and `local.tide.compose` for Compose. Existing Java projects keep their original build path.

The Compose starter follows the system theme and font scale. Edit [WalkTheme.kt](templates/compose/src/WalkTheme.kt) for its Material 3 color schemes and typography, and [MainActivity.kt](templates/compose/src/MainActivity.kt) for the layout. The app uses separate day and night artwork, scrollable text, and Material buttons that can grow with their labels.

The [single-module Compose project](templates/compose/build.gradle) uses JDK 17, Gradle 8.7, Android Gradle Plugin 8.5.2, Kotlin 1.9.24, Compose compiler 1.5.14 and SDK 34. Set `ANDROID_HOME` and put `gradle` on PATH or set `TIDE_ANDROID_GRADLE` to its executable. The first build downloads dependencies. After a successful device build, set `TIDE_ANDROID_OFFLINE=1` for cached Gradle builds. Only run `build` and `device` on projects you trust, as Gradle executes their build scripts.

On ARM Linux, the CLI can also use `gradle-8.7/bin/gradle` and `sdk/` under `$XDG_DATA_HOME/tide-android` (default `~/.local/share/tide-android`). Combine a complete SDK with the ARM bundle described below for a native `aapt2`. The CLI copies verified outputs to the same paths for both toolkits.

## Run on Android

- **Omalauncher** — Run `tide-android preview Walk` in the launcher's Linux terminal. Open **Tide 预览**. This replaces one generated preview slot and runs `owl-check`. Run the command again after editing. The snapshot uses the starter layout and artwork. It shares the scene data with the APK and does not execute Java or Kotlin.
- **Standalone APK** — Run `tide-android build Walk`. The output is `Walk/build/app-debug.apk` for Android 8.0 and up. The builder checks alignment and signature. Installation and distribution are separate steps. Edit `src/MainActivity.java` or `src/MainActivity.kt`, `res/` and the launcher label in `AndroidManifest.xml` for native customization.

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

The [Compose runner](host/ComposeRunner.kt) reads the merged semantics tree inside the activity. Keep the `tide.scene:<scene ID>` tag on the scrollable page and `tide.action:<action ID>` tags on enabled buttons in JSON order. Keep the heading, kicker, body and labels accessible to the runner. A tap scrolls the requested button into view if needed and dispatches a touch inside the app window.

### Check appearance and text scaling

在 Compose 项目中，`device --variant` 只改变测试期间应用内的显示效果。日常启动时应用跟随系统。各模式分别生成一份离线图册，可以逐步放大查看。

```sh
tide-android device Coast --variant light
tide-android device Coast --variant dark
tide-android device Coast --variant large
tide-android device Coast --variant all
```

| Variant | Colors | Text size |
| --- | --- | --- |
| `system` (default) | System | System |
| `light` | Light | System |
| `dark` | Dark | System |
| `large` | System | 150% |
| `all` | Light, dark, then system | System, system, then 150% |

Save one install with `--variant all`. The command builds a single pair of APKs and installs each once. It runs the same scenarios in light, dark and large-text modes on the selected device. The combined offline gallery lines up all three images for each step. Tap an image to zoom. A Todo starter produces 90 frames, a Compose Walk starter 39.

```sh
tide-android device Coast --variant all > batch.json
jq -r .gallery batch.json
# After reviewing that run, compare all three modes against it.
ref=$(dirname "$(jq -r .report batch.json)")
tide-android device Coast --variant all --baseline "$ref"
```

The combined report lists the result of each mode under `runs`. The `light/`, `dark/` and `large/` subdirectories contain normal single-mode reports, images and galleries. Pass the combined directory as the baseline for `all`, or one subdirectory for its matching mode. The builder checks all reference paths before installing either APK. If a test or pixel comparison fails in one mode, the other modes still run and the overall command reports a failure.

### Check orientation

```sh
tide-android device Tasks --variant all --orientation portrait
tide-android device Tasks --variant all --orientation landscape
```

The default `system` follows the phone. A requested orientation applies to the visible test activity. The runner checks the actual window dimensions and keeps the screen awake while testing. It does not modify system rotation or timeout preferences. Keep a separate baseline for each orientation, including the direction the phone faces. The Todo starter uses two columns for a wide landscape window.

Only the debug Compose starter accepts display overrides. They affect the activity's Material color scheme, artwork, system bar styling and Compose font scale. They leave device preferences intact. Keep the `tide.theme:<tone>:<font scale>` tag so the runner can verify the rendered configuration. Reports include `ui` and `variant`. Compare runs with the same toolkit and variant, and review screenshots for clipping or unexpected wrapping. Reports from earlier Views projects default to `views` and `system`.

## Live preview and Moonlight

运行 `device` 后，在连接手机的电脑上运行 `tide-android live Tasks`，用浏览器打开输出的本机地址。点击画面中的按钮，输入示例标题，或跳转到已有测试的某一步。手机需要保持解锁，测试应用保持前台。预览使用独立的测试会话，退出时会移除临时连接。

```sh
tide-android new Tasks --template todo
tide-android device Tasks
tide-android live Tasks
```

The Compose test APK serves isolated scenes to a local viewer or a Moonlight client. The CLI announces a temporary WebDriver endpoint on 127.0.0.1 and closes it when stdin closes or after ten minutes without a scene request. The app needs no network permission. [Read about the client, available commands and session limits](docs/live.md).

<img src="docs/live.png" width="820" alt="Local browser preview showing an Android Todo test session and its controls">

## Scope and tests

Walk supports fixed scenes and button transitions. Todo adds a reference model for list operations. Replay checks the model in memory. Use `device` to exercise native event handlers and compare screenshots. For in-place interactions, the runner waits for matching frames after the touch animation. Continuously changing content can still prevent exact comparison. The Omalauncher snapshot preview supports Walk. Todo uses its native editor on Android.

```sh
moon fmt --check
moon check --deny-warn --target native
moon prove
moon test --target native
tests/smoke.sh "$(command -v tide-android)"  # add --apk for Views or --compose-apk for both builds
tests/device.sh  # JDK 17 on PATH, jq, base64 and timeout. No phone required.
tests/record.sh "$(command -v tide-android)"  # simulated phone and isolated recording files
```

For an opt-in hardware regression, `tests/compose-device.sh` takes the CLI path, a new directory, a dedicated app ID and an authorized device serial. It creates a long-text fixture, installs the app and its instrumentation APK, and exercises the offscreen buttons at 150% font scale. Both APKs stay installed. Keep this ID separate from your regular app.

```sh
tests/compose-device.sh "$(command -v tide-android)" LongWalk org.example.tide.longwalk "$ANDROID_SERIAL"
```

The CLI follows the [tide-cli](https://github.com/sunfmin/tide-cli) command structure. Use `tide-android --help` for the command index and `tide-android <command> --help` for details. Commands return JSON, including structured errors. [Agent instructions](skills/tide-android/SKILL.md) describe the workflow.
