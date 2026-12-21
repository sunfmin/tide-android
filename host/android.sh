#!/usr/bin/env bash
# Invoked from the embedded bundle, with the project as the working directory.
set -euo pipefail
umask 077
die() { printf '%s\n' "$*" >&2; exit 1; }
data=${XDG_DATA_HOME:-$HOME/.local/share}/tide-android
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
tools=${TIDE_ANDROID_TOOLS:-$data/tools}
ui=views
if [[ $1 == doctor ]]; then
    ui=${2:-views}
elif [[ -f build.gradle && -f src/MainActivity.kt ]]; then
    ui=compose
elif [[ ! -f src/MainActivity.java ]]; then
    die "Expected src/MainActivity.java or src/MainActivity.kt with build.gradle"
fi

if [[ -n ${TIDE_ANDROID_TOOLS:-} || ( ( -z $sdk || $sdk == "$data/sdk" ) && -d $tools ) ]]; then
    # Extracted ARM64 bundle for Linux on Android.
    export JAVA_HOME="$tools/usr/lib/jvm/java-17-openjdk"
    export PATH="$JAVA_HOME/bin:$tools/usr/bin:$PATH"
    lib="$tools/usr/lib/aarch64-linux-gnu"
    export LD_LIBRARY_PATH="$lib/android:$lib:$tools/usr/lib/7zip:$tools/usr/lib"
    android="$tools/android-34/android.jar"
    [[ $ui == compose || -f $tools/dx.jar ]] || die "Missing dx.jar in $tools"
    [[ -d $tools/usr/share/java ]] || die "Missing signer libraries in $tools"
    apksigner() { java -cp "$tools/usr/share/java/*" com.android.apksigner.ApkSignerTool "$@"; }
    dex=dx
else
    [[ -n $sdk ]] || die 'Set ANDROID_HOME to an Android SDK with platform 34 and build-tools, or set TIDE_ANDROID_TOOLS.'
    android="$sdk/platforms/android-34/android.jar"
    build_tools=${TIDE_ANDROID_BUILD_TOOLS:-$sdk/build-tools/34.0.0}
    [[ -d $build_tools ]] || die "Install build-tools 34.0.0 or set TIDE_ANDROID_BUILD_TOOLS to a build-tools directory."
    export PATH="$build_tools:$sdk/platform-tools:$PATH"
    dex=d8
fi
commands=(javac java keytool aapt2 zipalign apksigner)
if [[ $ui == compose ]]; then
    sdk=${sdk:-$data/sdk}
    export ANDROID_HOME="$sdk"
    android="$sdk/platforms/android-34/android.jar"
    [[ -d $sdk/build-tools/34.0.0 ]] || die "Compose requires Android SDK build-tools 34.0.0 under $sdk"
    gradle_cmd=${TIDE_ANDROID_GRADLE:-gradle}
    if [[ -z ${TIDE_ANDROID_GRADLE:-} && -x $data/gradle-8.7/bin/gradle ]]; then
        gradle_cmd="$data/gradle-8.7/bin/gradle"
    fi
    command -v "$gradle_cmd" >/dev/null || die "Install Gradle 8.7 on PATH or set TIDE_ANDROID_GRADLE to its executable"
else
    commands+=(jar aapt)
    if [[ $dex == d8 ]]; then commands+=(d8); fi
fi
[[ -r $android ]] || die "Missing platform: $android"
for tool in "${commands[@]}"; do
    command -v "$tool" >/dev/null || die "Missing $tool"
done
[[ $1 == doctor ]] && exit 0
[[ -f AndroidManifest.xml ]] || die "Missing AndroidManifest.xml"
if [[ $1 == live ]]; then
    device_prepare "$2" "" </dev/null
    live_prepare
    exit 0
fi
if [[ $1 == record ]]; then
    device_prepare "$2" "" </dev/null
    record_flow "$3" "$4" "$5"
    exit 0
fi
if [[ $1 == device ]]; then
    variant=${7:-system}
    orientation=${9:-system}
    case "$orientation" in system|portrait|landscape) ;; *) die "Unknown orientation" ;; esac
    case "$variant" in
        system) ;;
        light|dark|large|all) [[ $ui == compose ]] || die "Display overrides require Compose" ;;
        *) die "Unknown display variant" ;;
    esac
    device_prepare "$2" "$3" </dev/null
fi
[[ ! -L build ]] || die "Refusing symlink build/"
mkdir -p build
work=$(mktemp -d "$PWD/build/.tide.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
if [[ $1 == device ]]; then
    mkdir "$work/spec" "$work/testsrc"
    cat > "$work/spec/scenarios.json"
    jq -e 'type == "array" and length > 0' "$work/spec/scenarios.json" >/dev/null || die "No device scenarios"
    printf '%s\n' "$4" > "$work/testsrc/DeviceRunner.java"
    printf '%s\n' "$5" > "$work/Frames.java"
    if [[ $ui == compose ]]; then
        printf '%s\n' "$6" > "$work/testsrc/ComposeRunner.kt"
        printf '%s\n' "$8" > "$work/testsrc/Live.kt"
        printf '1\n' > "$work/spec/tide-live-v1"
    fi
fi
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

copy_verified() {
    apksigner verify "$1"
    zipalign -c 4 "$1"
    cp "$1" "$work/verified.apk"
    mv -f "$work/verified.apk" "$2"
}

build_compose() {
    local args=(--no-daemon --console=plain --quiet
        "-Pandroid.injected.signing.store.file=$key" -Pandroid.injected.signing.store.password=android
        -Pandroid.injected.signing.key.alias=androiddebugkey -Pandroid.injected.signing.key.password=android)
    local tasks=(assembleDebug)
    if [[ $dex == dx ]]; then
        # The SDK's Linux binaries are x86_64. Use the host's native aapt2 on ARM.
        args+=("-Pandroid.aapt2FromMavenOverride=$(command -v aapt2)")
        export GRADLE_OPTS="${GRADLE_OPTS:-} -Dorg.gradle.vfs.watch=false -Dorg.gradle.internal.instrumentation.agent=false -Djava.net.preferIPv4Stack=true -XX:ActiveProcessorCount=2"
    fi
    if [[ ${TIDE_ANDROID_OFFLINE:-} == 1 ]]; then args+=(--offline); fi
    if [[ $1 == device ]]; then
        args+=("-PtideTestDir=$work")
        tasks+=(assembleDebugAndroidTest)
    fi
    "$gradle_cmd" "${args[@]}" "${tasks[@]}" >&2
    copy_verified build/outputs/apk/debug/tide-debug.apk build/app-debug.apk
    if [[ $1 == device ]]; then
        copy_verified build/outputs/apk/androidTest/debug/tide-debug-androidTest.apk build/tide-test.apk
    fi
}

if [[ $ui == compose ]]; then
    build_compose "$1"
else
    mkdir "$work/classes" "$work/gen"
    aapt2 compile --dir res -o "$work/res.zip"
    aapt2 link -I "$android" --manifest AndroidManifest.xml --custom-package dev.tide.walk \
        --java "$work/gen" -A assets -o "$work/base.apk" "$work/res.zip"
    javac -proc:none -encoding UTF-8 -bootclasspath "$android" -source 8 -target 8 \
        -d "$work/classes" "$work/gen/dev/tide/walk/R.java" src/*.java
    pack_apk "$work" build/app-debug.apk
fi
if [[ $1 == device ]]; then device_test "$3"; fi
