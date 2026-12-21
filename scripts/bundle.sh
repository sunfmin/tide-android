#!/bin/sh
# Embed the explicit starter files and host adapters into the native binary.
set -eu
out=service/bundle.mbt
tmp=$out.$$
trap 'rm -f "$tmp"' EXIT
literal() {
    printf '  (\n'
    sed 's/^/    #|/'
    printf '    #|\n  )'
}
files() {
    printf '///|\nlet %s : Array[(String, String)] = [\n' "$1"
    dir=$2
    shift 2
    for file do
        printf '  ("%s",\n' "$file"
        literal < "$dir/$file"
        printf '),\n'
    done
    printf ']\n'
}
{
    printf '///|\nlet live_version : String = "tide-android/%s"\n' "$(sed -n 's/^version = "\(.*\)"$/\1/p' moon.mod)"
    files common_files template assets/app.json scenarios.json \
        res/drawable/bay.xml res/drawable/icon.xml res/values/styles.xml
    files views_files template .gitignore AndroidManifest.xml src/MainActivity.java
    files gradle_files templates/compose .gitignore TestManifest.xml gradle.properties settings.gradle build.gradle
    files compose_files templates/compose AndroidManifest.xml src/MainActivity.kt \
        src/WalkTheme.kt res/drawable/bay_night.xml res/values-night/styles.xml
    files todo_files templates/todo AndroidManifest.xml test/TodoRunner.kt assets/app.json scenarios.json \
        src/MainActivity.kt src/TodoModel.kt src/TodoTheme.kt src/Recording.kt res/drawable/icon.xml \
        res/drawable/harbor.xml res/values/styles.xml res/values-night/styles.xml
    printf '///|\nlet android_script : String =\n'
    literal < host/android.sh
    printf '\n///|\nlet device_script : String =\n'
    literal < host/device.sh
    printf '\n///|\nlet record_script : String =\n'
    literal < host/record.sh
    printf '\n///|\nlet live_script : String =\n'
    literal < host/live.sh
    printf '\n///|\nlet live_runner_source : String =\n'
    literal < host/Live.kt
    printf '\n///|\nlet live_viewer : String =\n'
    literal < host/live.html
    printf '\n///|\nlet runner_source : String =\n'
    literal < host/DeviceRunner.java
    printf '\n///|\nlet compose_runner_source : String =\n'
    literal < host/ComposeRunner.kt
    printf '\n///|\nlet frames_source : String =\n'
    literal < host/Frames.java
    printf '\n///|\nlet preview_template : String =\n'
    literal < host/preview.owl
    printf '\n///|\nlet artwork : String =\n'
    # This starter vector uses only flat filled paths in a 360 x 228 viewport.
    sed -e '1c\
<svg xmlns="http://www.w3.org/2000/svg" width="360" height="228" viewBox="0 0 360 228">' \
        -e 's/android:fillColor=/fill=/g;s/android:pathData=/d=/g;s|</vector>|</svg>|' \
        template/res/drawable/bay.xml | literal
    printf '\n'
} > "$tmp"
if ! cmp -s "$tmp" "$out"; then mv "$tmp" "$out"; fi
