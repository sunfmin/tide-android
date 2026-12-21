#!/usr/bin/env bash
# Local tests only. No phone, package installs or Android SDK required.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=$PWD
source host/device.sh
sandbox=$(mktemp -d "${TMPDIR:-/tmp}/tide-android.device.XXXXXXXX")
trap 'rm -rf "$sandbox"' EXIT
die() { printf '%s\n' "$*" >&2; exit 1; }
fail() { echo "Expected failure: $*" >&2; exit 1; }
cd "$sandbox"
mkdir snapshot reference result assets partial
cp "$repo/template/assets/app.json" assets/
javac -encoding UTF-8 -d . "$repo/host/Frames.java"
read_frames() { java -Djava.awt.headless=true -cp . Frames "$@"; }
# Deliberately split one PNG across several Binder-sized messages.
{
    base64 < "$repo/docs/preview.png" | tr -d '\n' | fold -w 16000 | awk '{print "INSTRUMENTATION_STATUS: tide_png=" $0}'
    echo 'INSTRUMENTATION_STATUS: tide_frame=1'
    echo 'INSTRUMENTATION_RESULT: tide_pass=1'
    echo 'INSTRUMENTATION_CODE: -1'
} > wire
read_frames reference '' 1 < wire > first
cmp reference/001.png "$repo/docs/preview.png"
read_frames snapshot reference 1 < wire | jq -e '.differentPixels == 0 and .blank == false' >/dev/null
# Change a single pixel to test exact comparison without an Android install.
cat > Change.java <<'JAVA'
import javax.imageio.ImageIO;
import java.io.File;
class Change {
    public static void main(String[] args) throws Exception {
        File file = new File(args[0]);
        var image = ImageIO.read(file);
        image.setRGB(30, 50, image.getRGB(30, 50) ^ 1);
        ImageIO.write(image,"png",file);
    }
}
JAVA
java -Djava.awt.headless=true Change.java reference/001.png
if read_frames result reference 1 <wire > changed 2> problem; then fail "changed pixel"; fi
jq -e '.differentPixels == 1' changed >/dev/null
grep -q '001.png: 1 pixel differs' problem
if read_frames partial '' 2 <wire > partial.log 2>problem; then fail "truncated run"; fi
grep -q 'Incomplete test result' problem
if read_frames result '' 1 <<< 'INSTRUMENTATION_RESULT: tide_error=case step 2: wrong scene' 2>problem; then fail "UI error"; fi
grep -q 'case step 2' problem
if read_frames result '' 1 <<< 'INSTRUMENTATION_STATUS: tide_frame=1' 2>problem; then fail "empty frame"; fi
grep -q 'Invalid PNG' problem
jq -s '{package:"org.example.demo",expected:1,passed:false,error:"<script>boom</script>",baseline:"reference",
  frames:[.[0]+{scenario:"<case>",caseIndex:0,scene:"home",tap:null,step:0}]}' changed >result/report.json
gallery result .
grep -q 'data:image/png;base64,iVBOR' result/index.html
grep -q '&lt;case&gt;' result/index.html
grep -q '&lt;script&gt;' result/index.html
grep -q 'Δ 1 px' result/index.html
jq '. + {ui:"compose", variant:"large"}' result/report.json > result/large.json
mv result/large.json result/report.json
gallery result .
grep -q 'Jetpack Compose · 大字号 150%' result/index.html
# Only the explicitly selected serial may receive a command, and never use an offline target.
cat > adb <<'STUB'
#!/bin/sh
case "$*" in
    devices) printf 'List of devices attached\nfirst device\nsecond device\nthird offline\n' ;;
    '-s second shell am get-current-user') echo 0 ;;
    '-s second install -r --user 0 sample.apk') echo "adb: failed to install sample.apk: ${DETAIL:-}"; exit 1 ;;
    '-s second wait-for-device') exit 0 ;;
    '-s second shell pm path --user 0 org.example.sample') echo 'package:/data/app/~~aA91==/org.example.sample-_/base.apk' ;;
    '-s second shell sha256sum /data/app/~~aA91==/org.example.sample-_/base.apk') sha256sum installed.apk ;;
    *) echo "Unexpected command $*" >&2; exit 99 ;;
esac
STUB
chmod +x adb
export PATH="$PWD:$PATH"
unset ANDROID_SERIAL
if (device_prepare "" "") 2>problem; then fail "ambiguous target"; fi
grep -q 'Multiple devices' problem
if (device_prepare third "") 2>problem; then fail "offline target"; fi
grep -q 'unavailable' problem
device_prepare second ""
[[ ${target[*]} == "adb -s second" && $phone_user == 0 ]]
echo '{"passed":true}' > reference/report.json
device_prepare second reference
if (ui=compose variant=dark device_prepare second reference) 2>problem; then fail "wrong baseline"; fi
grep -q 'variant differs' problem
echo '{"passed":true,"variant":"light","ui":"compose"}' > reference/report.json
if (ui=compose variant=dark device_prepare second reference) 2>problem; then fail "wrong color scheme"; fi
ui=compose variant=light device_prepare second reference
if command -v sha256sum >/dev/null; then
    echo expected > sample.apk
    echo stale > installed.apk
    if install_apk sample.apk org.example.sample 2>problem; then fail "stale installed APK"; fi
    cp sample.apk installed.apk
    install_apk sample.apk org.example.sample 2>problem
    DETAIL=$'\nerror: protocol fault (status 17 03 03 00?!)' install_apk sample.apk org.example.sample 2>problem
    if DETAIL='Failure [INSTALL_FAILED_USER_RESTRICTED]' install_apk sample.apk org.example.sample 2>problem; then
        fail "explicitly denied install"
    fi
fi
echo 'Device selection, frame transport, pixel comparison and offline gallery passed.'

# The combined run builds one plan, installs one pair, and uses only the selected phone.
work="$PWD/batch"
mkdir -p "$work/spec" build
cp "$repo/host/Frames.java" "$work/"
echo '[{"name":"a < b","steps":[]}]' > "$work/spec/scenarios.json"
cat > adb <<'STUB'
#!/bin/sh
case "$*" in
    '-s second install -r --user 0 app.apk'|'-s second install -r --user 0 -t build/tide-test.apk')
        echo install >> received ;;
    '-s second shell am instrument --user 0 -w -r -e tide_variant '*)
        case "$*" in
            *'tide_variant light '*) mode=light ;;
            *'tide_variant dark '*) mode=dark ;;
            *'tide_variant large '*) mode=large ;;
            *) exit 98 ;;
        esac
        echo "$mode" >> received
        if [ "${BAD_MODE:-}" = "$mode" ]; then
            echo 'INSTRUMENTATION_RESULT: tide_error=<missing> button'
            echo 'INSTRUMENTATION_CODE: 0'
        else
            cat wire
        fi ;;
    *) echo "Unexpected command $*" >&2; exit 99 ;;
esac
STUB
variant=all
orientation=landscape
ui=compose
batch() { run_device "$1" org.example.sample org.example.sample.tidetest ComposeRunner app.apk; }
batch "" > summary
cmp <(printf '%s\n' install install light dark large) received
combined=$(dirname "$(jq -r .report summary)")
jq -e '.frames==3' summary >/dev/null
jq -e '.passed and .expected==3 and .variant=="all" and .orientation=="landscape" and
    [.frames[].png]==["light/001.png","dark/001.png","large/001.png"]
    and [.runs[].frames]==[1,1,1]' "$combined/report.json" >/dev/null
test "$(grep -c '^<figure' "$combined/index.html")" = 3
grep -q 'a &lt; b' "$combined/index.html"
grep -q '浅色 · 深色 · 大字号 150%' "$combined/index.html"
for part in light dark large; do
    test -s "$combined/$part/index.html"
    cmp "$combined/$part/001.png" "$repo/docs/preview.png"
done
: > received
BAD_MODE=dark; export BAD_MODE
status=0
(batch "$combined") >failed || status=$?
test "$status" = 3
cmp <(printf '%s\n' install install light dark large) received
failed_report=$(jq -r .report failed)
jq -e '.passed==false and [.runs[].passed]==[true,false,true] and
    [.frames[].differentPixels]==[0,0] and .expected==3' "$failed_report" >/dev/null
grep -q 'dark: &lt;missing&gt; button' "$(dirname "$failed_report")/index.html"
grep -q '<figure class="large">' "$(dirname "$failed_report")/index.html"
unset BAD_MODE
: > received
mv "$combined/large/001.png" "$combined/large/old.png"
if (batch "$combined") 2>problem; then fail "missing reference"; fi
grep -q 'Missing baseline image for large' problem
test ! -s received
echo 'Batch capture, single installation, partial reports and baseline checks passed.'
