# Loaded ahead of android.sh for the device command. Reserve stdout for its result.
device_prepare() {
    local serial=${1:-${ANDROID_SERIAL:-}} baseline=$2 devices
    for tool in adb jq timeout base64; do
        command -v "$tool" >/dev/null || die "Missing $tool"
    done
    devices=$(timeout 15 adb devices)
    if [[ -z $serial ]]; then
        serial=$(awk '$2=="device" {print $1}' <<< "$devices")
        [[ -n $serial ]] || die "No authorized device. Check adb devices."
        [[ $serial != *$'\n'* ]] || die "Multiple devices. Select one with --serial."
    fi
    awk -v s="$serial" '$1==s && $2=="device" {found=1} END {exit !found}' <<< "$devices" ||
        die "Selected device is unavailable or unauthorized. Check adb devices."
    target=(adb -s "$serial")
    phone_user=$(timeout 10 "${target[@]}" shell am get-current-user | tr -d '\r')
    [[ $phone_user =~ ^[0-9]+$ ]] || die "Cannot determine active Android user"
    if [[ -n $baseline ]]; then
        [[ -f $baseline/report.json ]] || die "Missing baseline report.json"
        jq -e '.passed == true' "$baseline/report.json" >/dev/null || die "Baseline must be a passing run"
        jq -e --arg variant "${variant:-system}" --arg ui "${ui:-views}" '
            (.variant // "system") == $variant and (.ui // "views") == $ui
        ' "$baseline/report.json" >/dev/null || die "Baseline toolkit or display variant differs"
    fi
}

device_test() {
    local baseline=$1 runner=DeviceRunner package test_pkg
    local apk=build/app-debug.apk
    package=$(aapt2 dump badging "$apk" | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
    [[ $package =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$ ]] || die "Invalid project application ID"
    test_pkg=$package.tidetest
    if [[ $ui == compose ]]; then
        runner=ComposeRunner
        if [[ -f test/TodoRunner.kt ]]; then runner=TodoRunner; fi
    else
        views_test_apk "$test_pkg" "$package"
    fi
    run_device "$baseline" "$package" "$test_pkg" "$runner" "$apk"
}

views_test_apk() {
    local test_pkg=$1 package=$2
    mkdir "$work/test"
    cat > "$work/AndroidManifest.xml" <<MANIFEST
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="$test_pkg">
  <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34"/>
  <application android:label="Tide UI Test" android:testOnly="true" android:allowBackup="false"/>
  <instrumentation android:name="dev.tide.test.DeviceRunner" android:targetPackage="$package"/>
</manifest>
MANIFEST
    aapt2 link -I "$android" --manifest "$work/AndroidManifest.xml" -A "$work/spec" -o "$work/test/base.apk"
    mkdir "$work/test/classes"
    javac -encoding UTF-8 -proc:none -bootclasspath "$android" -source 8 -target 8 \
        -d "$work/test/classes" "$work/testsrc/DeviceRunner.java"
    pack_apk "$work/test" build/tide-test.apk
}

# Some devices briefly disconnect after the user accepts a new package.
# Recover only an empty transport error, and only if the exact APK is present.
install_apk() {
    local apk=$1 package=$2 result remote local_sum phone_sum
    local opts=(-r --user "$phone_user")
    if [[ $apk == build/tide-test.apk ]]; then opts+=(-t); fi
    if result=$(timeout 180 "${target[@]}" install "${opts[@]}" "$apk" 2>&1); then
        return 0
    fi
    printf '%s\n' "$result" >&2
    local interrupted='failed to install [^:]+:[[:space:]]*(error: protocol fault \(status [0-9A-Fa-f ?!]+\))?[[:space:]]*$'
    [[ $result =~ $interrupted ]] || return 1
    command -v sha256sum >/dev/null || return 1
    timeout 12 "${target[@]}" wait-for-device >/dev/null || return 1
    remote=$(timeout 10 "${target[@]}" shell pm path --user "$phone_user" "$package" | tr -d '\r') || return 1
    [[ $remote =~ ^package:/data/app/[a-zA-Z0-9._=~+/-]+/base\.apk$ ]] || return 1
    local_sum=$(sha256sum "$apk") || return 1
    phone_sum=$(timeout 15 "${target[@]}" shell sha256sum "${remote#package:}") || return 1
    [[ ${local_sum%% *} == "${phone_sum%% *}" ]]
}

run_device() {
    local baseline=$1 package=$2 test_pkg=$3 runner=$4 apk=$5 run expected rc
    javac -encoding UTF-8 -proc:none -d "$work" "$work/Frames.java"
    jq -n --slurpfile cases "$work/spec/scenarios.json" --slurpfile app assets/app.json '
        [$cases[0] | to_entries[] | .key as $index | .value as $case |
         ([{expect:(if $app[0].kind == "todo" then $case.start else $app[0].start end),tap:null}] + $case.steps) | to_entries[] |
         {scenario:$case.name,caseIndex:$index,step:.key,tap:.value.tap,scene:.value.expect}]
    ' > "$work/plan"
    expected=$(jq length "$work/plan")
    local displays=("$variant") display source n image
    if [[ $variant == all ]]; then displays=(light dark large); fi
    # Check every reference before either install. A partially valid set cannot
    # silently turn one mode into an unreviewed capture.
    if [[ -n $baseline ]]; then
        jq -e --arg package "$package" '.package == $package' "$baseline/report.json" >/dev/null ||
            die "Baseline package differs"
        for display in "${displays[@]}"; do
            source=$baseline
            if [[ $variant == all ]]; then source="$baseline/$display"; fi
            jq -e --arg package "$package" --arg ui "$ui" --arg variant "$display" --slurpfile plan "$work/plan" '
                .passed == true and .package == $package and (.ui // "views") == $ui and
                (.variant // "system") == $variant and ([.frames[]|{scenario,caseIndex,step,tap,scene}] == $plan[0])
            ' "$source/report.json" >/dev/null || die "Baseline package, variant or scenario paths differ for $display"
            for ((n=1; n<=expected; n++)); do
                printf -v image '%03d.png' "$n"
                [[ -s $source/$image ]] || die "Missing baseline image for $display: $image"
            done
        done
    fi
    [[ ! -L build/device ]] || die "Refusing symlink build/device"
    mkdir -p build/device
    install_apk "$apk" "$package" || die "Failed to install $apk"
    install_apk build/tide-test.apk "$test_pkg" || die "Failed to install build/tide-test.apk"
    run=$(mktemp -d build/device/run.XXXXXXXX)
    local output
    for display in "${displays[@]}"; do
        source=$baseline
        output=$run
        if [[ $variant == all ]]; then
            if [[ -n $source ]]; then source="$baseline/$display"; fi
            output="$run/$display"
            mkdir "$output"
        fi
        rc=0
        timeout "$((60+expected*15))" "${target[@]}" shell am instrument --user "$phone_user" -w -r \
            -e tide_variant "$display" -e tide_orientation "${orientation:-system}" \
            "$test_pkg/dev.tide.test.$runner" > "$work/wire" || rc=$?
        finish_run "$output" "$package" "$source" "$expected" "$rc" "$display"
    done
    if [[ $variant == all ]]; then
        combine_runs "$run" "$baseline"
    fi
    if ! jq -e '.passed' "$run/report.json" >/dev/null; then
        jq -c --arg report "$run/report.json" '{report:$report,error}' "$run/report.json"
        exit 3
    fi
    jq -c --arg report "$run/report.json" --arg gallery "$run/index.html" \
        '{report:$report,gallery:$gallery,frames:(.frames|length)}' "$run/report.json"
}

combine_runs() {
    local run=$1 baseline=$2
    # List the three versions of each step side by side, even on partial runs.
    jq -s --arg baseline "$baseline" '
        {package:.[0].package,ui:.[0].ui,orientation:.[0].orientation,variant:"all",passed:all(.passed),
         error:([.[]|select(.passed==false)|"\(.variant): \(.error)"]|join(" · ")),
         baseline:$baseline,expected:(map(.expected)|add),
         runs:map({variant,passed,expected,frames:(.frames|length),error,
                   report:(.variant+"/report.json"),gallery:(.variant+"/index.html")}),
         frames:([to_entries[]|.key as $rank|.value|.variant as $display|.frames[]|
                  . + {variant:$display,png:($display+"/"+.png),rank:$rank}]
                 |sort_by(.caseIndex,.step,.rank)|map(del(.rank)))}
    ' "$run/light/report.json" "$run/dark/report.json" "$run/large/report.json" > "$run/report.json"
    gallery "$run" "$work"
}

finish_run() {
    local run=$1 package=$2 baseline=$3 expected=$4 rc=$5 variant=$6 message
    if ! java -Djava.awt.headless=true -cp "$work" Frames "$run" "$baseline" "$expected" \
        < "$work/wire" > "$work/frames" 2> "$work/problem"; then
        rc=1
    fi
    message=$(head -c 1200 "$work/problem")
    if [[ $rc != 0 && -z $message ]]; then message="ADB instrumentation stopped ($rc)"; fi
    jq -n --arg package "$package" --arg baseline "$baseline" --arg message "$message" \
        --arg ui "$ui" --arg variant "$variant" --arg orientation "${orientation:-system}" \
        --slurpfile plan "$work/plan" --slurpfile frames "$work/frames" '
        {package:$package,ui:$ui,variant:$variant,orientation:$orientation,passed:($message==""),error:$message,baseline:$baseline,
         expected:($plan[0]|length),frames:[$frames|to_entries[]|$plan[0][.key]+.value]}
    ' > "$run/report.json"
    gallery "$run" "$work"
}

# Keep the gallery portable. Android content URIs cannot always open sibling PNGs.
gallery() {
    local run=$1 tmp=$2 image
    : > "$tmp/encoded"
    while IFS= read -r image; do
        base64 < "$run/$image" | tr -d '\n' >> "$tmp/encoded"
        printf '\n' >> "$tmp/encoded"
    done < <(jq -r '.frames[].png' "$run/report.json")
    cat > "$run/index.html" <<'HTML'
<!doctype html>
<html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'">
<title>Tide Android · 真机回放</title>
<style>
*{box-sizing:border-box}body{font:16px/1.55 system-ui,sans-serif;margin:0 auto;max-width:1280px;padding:28px 5%;background:#f3f6f4;color:#183c36}
header{border-bottom:1px solid #c9d8d3;padding-bottom:20px}small{font:600 13px monospace;color:#326d62}
h1,h2,p{margin:.35em 0;overflow-wrap:anywhere}h1{font-size:clamp(25px,4vw,36px)}h2{font-size:20px;margin-top:32px}
b{color:#066957}strong{color:#ac3719}section{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,215px),1fr));gap:18px;margin-top:14px}
figure{margin:0;max-width:340px;position:relative}figcaption{margin:8px 0;overflow-wrap:anywhere;font-size:14px}
img{display:block;width:100%;border-radius:14px;box-shadow:0 1px 6px #1d393523;cursor:zoom-in}
.matrix{grid-template-columns:repeat(3,minmax(0,1fr));gap:clamp(6px,2vw,24px);margin:22px 0}
.matrix figure{max-width:100%}.matrix small{font-family:system-ui,sans-serif}
.matrix .light{grid-column:1}.matrix .dark{grid-column:2}.matrix .large{grid-column:3}
@media (max-width:640px){.matrix figcaption{font-size:12px}.matrix img{border-radius:7px}}
input{position:absolute;opacity:0}input:focus-visible+img{outline:3px solid teal}
input:checked+img{position:fixed;inset:0;z-index:2;margin:auto;height:100dvh;object-fit:contain;background:#0d2523ed;cursor:zoom-out;border-radius:0}
</style>
<header><small>TIDE ANDROID &nbsp; / &nbsp; DEVICE</small>
HTML
    jq -r --slurpfile app assets/app.json --rawfile images "$tmp/encoded" '
        ($images|split("\n")) as $png |
        {system:"跟随系统",light:"浅色",dark:"深色",large:"大字号 150%",all:"浅色 · 深色 · 大字号 150%"} as $themes |
        $themes[.variant // "system"] as $theme |
        (.variant == "all") as $combined |
        "<h1>\($app[0].name|@html) · 真机回放</h1>",
        (if .ui == "compose" then "<p>Jetpack Compose · \($theme|@html)</p>" else empty end),
        (if .frames[0].width then "<p>\(if .frames[0].width>.frames[0].height then "横屏" else "竖屏" end) · \(.frames[0].width) × \(.frames[0].height)</p>" else empty end),
        "<p>\(if .passed then "<b>通过</b>" else "<strong>未通过</strong>" end)　\(.frames|length) / \(.expected) 张截图　\(.package|@html)</p>",
        (if .baseline != "" then "<p>逐像素对比 · 共 \(([.frames[].differentPixels]|add)//0) 个像素不同</p>" else empty end),
        (.runs[]? | "<p>\($themes[.variant])　\(if .passed then "<b>通过</b>" else "<strong>未通过</strong>" end)　\(.frames) / \(.expected)</p>"),
        "<strong>\(.error|@html)</strong></header>",
        (.frames | to_entries | group_by(.value.caseIndex)[] |
         "<h2>\(.[0].value.scenario|@html)</h2>",
         ((if $combined then group_by(.value.step) else [.] end)[] |
         (if $combined then "<section class=\"matrix\">" else "<section>" end),
         (.[] | .key as $i | .value |
          (if $combined then "<figure class=\"\(.variant|@html)\">" else "<figure>" end),
          "<label><input type=\"checkbox\" aria-label=\"缩放截图 \($i+1)\"><img loading=\"lazy\" alt=\"\(.scene|@html)\" src=\"data:image/png;base64,\($png[$i])\"></label>",
          "<figcaption>",
          (if $combined then "<b>\($themes[.variant])</b><br>" else empty end),
          "<small>\(.step) · \((.tap // "START")|@html) → \(.scene|@html)</small><br>\($app[0].scenes[.scene].title|@html)",
          (if .differentPixels>0 then "<strong> Δ \(.differentPixels) px</strong>" else empty end),
          "</figcaption></figure>"),
         "</section>")),
        "</html>"
    ' "$run/report.json" >> "$run/index.html"
}
