---
name: tide-android
description: Scaffold and iterate on scene-based Android Views or Jetpack Compose prototypes, check button transitions, preview in Omalauncher and run Android instrumentation tests with screenshots.
---

# tide-android

Read `tide-android --help` and the relevant command's `--help`. Use `doctor` to check the SDK before building. An SDK finding still allows generating and replaying projects.

Use `new` once per project. Choose `--ui compose` on `doctor` and `new` for Kotlin and Jetpack Compose. The default is Java Views. Pick a distinct app ID for each installable project. Edit the project's `assets/app.json` and `scenarios.json`, then run `check` and `replay`. Treat an unexpected path as a behavior change to investigate.

On Omalauncher, `preview` replaces the shared Tide snapshot. Review the reported screenshot. Use `build` for native Java, Kotlin and resource edits. Compose builds run Gradle scripts, so use trusted projects. Preserve the Compose scene and action tags. For authorized device tests use `device` with the intended serial. It installs two APKs, restarts the target task and captures its window. Read the result and inspect the gallery before choosing a reference for `--baseline`. Preserve reviewed baselines when investigating failures.

The Compose template uses Material 3 and follows the system appearance. Use `device --variant all` for light, dark and large-text checks in one installation. Its combined gallery groups each step and its `runs` field reports each mode. Use the combined run as a baseline for `all`, or its `light/`, `dark/` or `large/` subdirectory for a single matching variant. Keep the theme tag and verify the actual rendering in the gallery, especially wrapping and scroll access to actions.

For a stateful starter use `new Tasks --template todo`. It selects Compose. Model changes with stable integer item IDs, one tap or title input per step, an expected page and optional state assertions. Keep real user data out of the fixtures. Device tests isolate sample, empty and failed-load runs from the local personal list. Use the native editor for Todo. The Omalauncher snapshot is for Walk.

Use `record Tasks` to open a dedicated Todo sample session on an authorized phone. Recording stores entered titles when the user taps 完成. Use invented titles. Select a saved session with `record Tasks --mode list`, then `record Tasks --mode import --take ID --name NAME`. Review the appended scenario and run `replay` before testing with `device`.

For local live review of a Compose starter, run `device`, then `live` with the same serial. Keep the phone unlocked and the test window in front. The loopback URL supports a browser viewer or a local Moonlight client. Use example text. Stop the command by closing stdin when finished. Rebuild with `device` after source edits.

Use `device --orientation portrait` or `--orientation landscape` to test rotation without changing the phone's settings. Keep one baseline for each display direction.
