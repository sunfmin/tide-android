#!/usr/bin/env bash
# End-to-end CLI import with a simulated device. No SDK or phone needed.
set -euo pipefail
cli=${1:-tide-android}
work=$(mktemp -d "${TMPDIR:-/tmp}/tide-record.XXXXXXXX")
trap 'find "$work" -depth -delete' EXIT
export ANDROID_HOME=$work/sdk TIDE_ANDROID_TOOLS='' ANDROID_SERIAL=phone
export TIDE_ANDROID_GRADLE=$work/gradle RECORD_TMP=$work
unset TIDE_ANDROID_BUILD_TOOLS
bin=$ANDROID_HOME/build-tools/34.0.0
mkdir -p "$bin" "$ANDROID_HOME/platforms/android-34" "$ANDROID_HOME/platform-tools"
touch "$ANDROID_HOME/platforms/android-34/android.jar"
for tool in java javac zipalign keytool apksigner; do ln -s /bin/false "$bin/$tool"; done
ln -s /bin/false "$work/gradle"
cat >"$bin/aapt2" <<'STUB'
#!/bin/sh
test "$*" = 'dump badging build/app-debug.apk' || exit 1
echo "package: name='org.example.tasks' versionCode='1'"
STUB
cat >"$ANDROID_HOME/platform-tools/adb" <<'STUB'
#!/bin/sh
case "$*" in
    devices) echo "phone device" ;;
    '-s phone shell am get-current-user') echo 10 ;;
    '-s phone shell -T run-as org.example.tasks --user 10 id -u') echo 100123 ;;
    '-s phone shell am start -W --user 10 -n org.example.tasks/dev.tide.todo.MainActivity --ez dev.tide.test.RECORD true --es dev.tide.test.FIXTURE empty') echo 'Status: ok' ;;
    '-s phone shell -T run-as org.example.tasks --user 10 sh -c '*)
        printf '%s\n' partial.new r1720000000000-aabbccdd.json r1720000000001-00112233.json r17.json r1720000000001-deadbeef.json.bak ;;
    '-s phone shell -T run-as org.example.tasks --user 10 cat files/tide-recordings/r1720000000001-00112233.json')
        cat "$RECORD_TMP/latest.json" ;;
    '-s phone shell -T run-as org.example.tasks --user 10 cat files/tide-recordings/r1720000000000-aabbccdd.json')
        cat "$RECORD_TMP/first.json" ;;
    *) echo "Unexpected command $*" >&2; exit 99 ;;
esac
STUB
chmod +x "$bin/aapt2" "$ANDROID_HOME/platform-tools/adb"
proj="$work/Tasks with spaces"
"$cli" new "$proj" --template todo --id org.example.tasks > /dev/null
mkdir "$proj/build"
echo stub > "$proj/build/app-debug.apk"
record() { "$cli" record "$proj" "$@"; }
record --fixture empty | jq -e '.mode=="start"' >/dev/null
record --mode list | jq -e '.recordings==["r1720000000001-00112233","r1720000000000-aabbccdd"]' >/dev/null
echo '{"version":1,"kind":"todo","fixture":"empty","steps":[{"tap":"add","expect":"create"}]}' > "$work/first.json"
echo '{"version":1,"kind":"todo","fixture":"loadError","steps":[{"tap":"retry","expect":"list"}]}' > "$work/latest.json"
record --mode import --name 失败重试 | jq -e '.scenario=="失败重试" and .steps == 1' >/dev/null
record --mode import --take r1720000000000-aabbccdd | jq -e '.scenario=="r1720000000000-aabbccdd"' >/dev/null
"$cli" replay "$proj" | jq -e '(.paths|length)==9 and .paths[-2].visited==["error","list"] and .paths[-1].visited==["list","create"]' >/dev/null
cp "$proj/scenarios.json" "$work/expected"
refuse() {
    if record --mode import "$@" > "$work/result"; then echo "Unexpected import: $*" >&2; exit 1; fi
    jq -e '.faults | length > 0' "$work/result" >/dev/null
    cmp "$work/expected" "$proj/scenarios.json"
}
refuse --name 失败重试
refuse --take '../../personal'
refuse --take r1720000000000-f0000000
sed 's/"expect":"create"/"expect":"list"/' "$work/first.json" > "$work/latest.json"
refuse
sed 's/"version"/"version":0,"version"/' "$work/first.json" > "$work/latest.json"
refuse
jq '.steps = [range(101) as $i | .steps[0]]' "$work/first.json" > "$work/latest.json"
refuse
cp "$work/first.json" "$work/latest.json"
mv "$proj/scenarios.json" "$work/scenarios"
ln -s "$work/scenarios" "$proj/scenarios.json"
refuse
test -L "$proj/scenarios.json"
echo 'Recording start, list, explicit and latest imports, validation and file preservation passed.'
