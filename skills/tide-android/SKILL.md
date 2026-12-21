---
name: tide-android
description: Scaffold and iterate on scene-based Android Views prototypes, check button transitions, preview in Omalauncher and build a local debug APK.
---

# tide-android

Read `tide-android --help` and the relevant command's `--help`. Use `doctor` to check the SDK before building. An SDK finding still allows generating and replaying projects.

Use `new` once per project. Edit the project's `assets/app.json` and `scenarios.json`, then run `check` and `replay`. Treat an unexpected path as a behavior change to investigate. On Omalauncher, `preview` replaces the shared Tide snapshot. Review the reported screenshot. Use `build` for native Java and resource edits. Verify the APK separately before claiming behavior on a device.
