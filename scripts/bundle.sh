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
{
    printf '///|\nlet starter : Array[(String, String)] = [\n'
    for file in .gitignore AndroidManifest.xml assets/app.json scenarios.json src/MainActivity.java \
            res/drawable/bay.xml res/drawable/icon.xml res/values/styles.xml; do
        printf '  ("%s",\n' "$file"
        literal < "template/$file"
        printf '),\n'
    done
    printf ']\n///|\nlet android_script : String =\n'
    literal < host/android.sh
    printf '\n///|\nlet device_script : String =\n'
    literal < host/device.sh
    printf '\n///|\nlet runner_source : String =\n'
    literal < host/DeviceRunner.java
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
