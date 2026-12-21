---
name: tide-android
description: Scaffold and iterate on scene-based Android Views prototypes, check button transitions, preview in Omalauncher and run Android instrumentation tests with screenshots.
---

# tide-android

Read `tide-android --help` and the relevant command's `--help`. Use `doctor` to check the SDK before building. An SDK finding still allows generating and replaying projects.

Use `new` once per project. Edit the project's `assets/app.json` and `scenarios.json`, then run `check` and `replay`. Treat an unexpected path as a behavior change to investigate. On Omalauncher, `preview` replaces the shared Tide snapshot. Review the reported screenshot. Use `build` for native Java and resource edits. For authorized device tests use `device` with the intended serial. It installs two APKs, restarts the target task and captures its window. Read the result and inspect the gallery before choosing a reference for `--baseline`. Preserve reviewed baselines when investigating failures.
