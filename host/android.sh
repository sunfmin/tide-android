#!/usr/bin/env bash
# Invoked from the embedded bundle, with the project as the working directory.
set -euo pipefail
umask 077
die() { printf '%s\n' "$*" >&2; exit 1; }
data=${XDG_DATA_HOME:-$HOME/.local/share}/tide-android
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
tools=${TIDE_ANDROID_TOOLS:-$data/tools}

if [[ -n ${TIDE_ANDROID_TOOLS:-} || ( -z $sdk && -d $tools ) ]]; then
    # Extracted ARM64 bundle for Linux on Android.
    export JAVA_HOME="$tools/usr/lib/jvm/java-17-openjdk"
    export PATH="$JAVA_HOME/bin:$tools/usr/bin:$PATH"
    lib="$tools/usr/lib/aarch64-linux-gnu"
    export LD_LIBRARY_PATH="$lib/android:$lib:$tools/usr/lib/7zip:$tools/usr/lib"
    android="$tools/android-34/android.jar"
    [[ -f $tools/dx.jar && -d $tools/usr/share/java ]] || die "Missing dx.jar or signer libraries in $tools"
    apksigner() { java -cp "$tools/usr/share/java/*" com.android.apksigner.ApkSignerTool "$@"; }
    dex=dx
else
    [[ -n $sdk ]] || die 'Set ANDROID_HOME to an Android SDK with platform 34 and build-tools, or set TIDE_ANDROID_TOOLS.'
    android="$sdk/platforms/android-34/android.jar"
    build_tools=${TIDE_ANDROID_BUILD_TOOLS:-$sdk/build-tools/34.0.0}
    [[ -d $build_tools ]] || die "Install build-tools 34.0.0 or set TIDE_ANDROID_BUILD_TOOLS to a build-tools directory."
    export PATH="$build_tools:$PATH"
    dex=d8
fi
[[ -r $android ]] || die "Missing platform: $android"
for tool in javac java keytool jar aapt aapt2 zipalign apksigner; do
    command -v "$tool" >/dev/null || die "Missing $tool"
done
if [[ $dex == d8 ]]; then command -v d8 >/dev/null || die "Missing d8"; fi
[[ $1 == doctor ]] && exit 0
if [[ $1 == device ]]; then device_prepare "$2" "$3"; fi

[[ -f AndroidManifest.xml && -f src/MainActivity.java ]] || die "Missing AndroidManifest.xml or src/MainActivity.java"
[[ ! -L build ]] || die "Refusing symlink build/"
mkdir -p build
work=$(mktemp -d "$PWD/build/.tide.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/classes" "$work/gen"
aapt2 compile --dir res -o "$work/res.zip"
aapt2 link -I "$android" --manifest AndroidManifest.xml --custom-package dev.tide.walk \
    --java "$work/gen" -A assets -o "$work/base.apk" "$work/res.zip"
javac -proc:none -encoding UTF-8 -bootclasspath "$android" -source 8 -target 8 \
    -d "$work/classes" "$work/gen/dev/tide/walk/R.java" src/*.java
# Local debug key only. Never read the user's release key or write a key into the project.
mkdir -p "$data"
key="$data/debug.p12"
if [[ ! -f $key ]]; then
    keytool -genkeypair -keystore "$key" -storetype PKCS12 -storepass android \
        -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
        -dname 'CN=Android Debug,O=Android,C=US' -noprompt
fi

pack_apk() {
    local stage=$1
    if [[ $dex == dx ]]; then
        java -cp "$tools/dx.jar" com.android.dx.command.Main --dex --min-sdk-version=26 \
            --output="$stage/classes.dex" "$stage/classes"
    else
        jar cf "$stage/code.jar" -C "$stage/classes" .
        d8 --min-api 26 --lib "$android" --output "$stage" "$stage/code.jar"
    fi
    (cd "$stage" && aapt add base.apk classes.dex) >&2
    zipalign -f 4 "$stage/base.apk" "$stage/aligned.apk"
    apksigner sign --ks "$key" --ks-key-alias androiddebugkey --ks-pass pass:android \
        --out "$stage/debug.apk" "$stage/aligned.apk"
    apksigner verify "$stage/debug.apk"
    zipalign -c 4 "$stage/debug.apk"
    mv -f "$stage/debug.apk" "$2"
}
pack_apk "$work" build/app-debug.apk
if [[ $1 == device ]]; then device_test "$3" "$4" "$5"; fi
