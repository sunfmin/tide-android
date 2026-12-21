#!/usr/bin/env bash
# Exercise the published command contract in a new disposable workspace.
set -euo pipefail
cli=${1:-tide-android}
work=$(mktemp -d "${TMPDIR:-/tmp}/tide-android.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
project="$work/Two words"
refuse() {
    local expected=$1
    shift
    if "$cli" "$@" > "$work/response.json"; then
        echo "Unexpected success: $*" >&2
        exit 1
    fi
    grep -F "$expected" "$work/response.json"
}
"$cli" new "$project" --id org.example.tide
grep -q 'package="org.example.tide"' "$project/AndroidManifest.xml"
"$cli" check "$project"
"$cli" replay "$project" | grep -F '["home","coast","home","forest","byhill","home"]'
compose="$work/Compose project"
"$cli" new "$compose" --ui compose --id org.example.compose
test -f "$compose/src/MainActivity.kt"
test ! -e "$compose/src/MainActivity.java"
test -f "$compose/src/WalkTheme.kt"
test -f "$compose/res/drawable/bay_night.xml"
grep -q 'androidx.compose.material3:material3:' "$compose/build.gradle"
grep -q "applicationId 'org.example.compose'" "$compose/build.gradle"
cmp "$compose/assets/app.json" "$project/assets/app.json"
cmp "$compose/scenarios.json" "$project/scenarios.json"
cmp <("$cli" replay "$compose") <("$cli" replay "$project")
"$cli" new "$work/default" --ui compose
grep -q "applicationId 'local.tide.compose'" "$work/default/build.gradle"
refuse 'usage' new "$work/unknown" --ui unknown
test ! -e "$work/unknown"
refuse 'invalid application ID' new "$work/bad-compose" --ui compose --id 'bad.package!'
test ! -e "$work/bad-compose"
"$cli" doctor --ui compose | grep -F '"findings"'
refuse 'Display overrides require a Compose project' device "$project" --variant dark
refuse 'usage' device "$compose" --variant unknown
refuse 'Already exists' new "$project"
refuse 'invalid application ID' new "$work/bad" --id 'a...b'
test ! -e "$work/bad"
cp "$project/scenarios.json" "$work/good.json"
sed 's/"expect": "bysea"/"expect": "byhill"/' "$work/good.json" > "$project/scenarios.json"
refuse 'coast-round-trip step 2: coast.choose expected byhill, got bysea' replay "$project"
refuse 'replay_failed' build "$project"
refuse 'replay_failed' device "$project" --serial nonexistent
refuse 'replay_failed' device "$project" --baseline missing
test ! -e "$project/build/app-debug.apk"
printf '[{"name":"a","name":"b","steps":[]}]\n' > "$project/scenarios.json"
refuse 'invalid_project' check "$project"
cp "$work/good.json" "$project/scenarios.json"
if [[ ${2:-} == --apk || ${2:-} == --compose-apk ]]; then
    "$cli" build "$project"
    test -s "$project/build/app-debug.apk"
fi
if [[ ${2:-} == --compose-apk ]]; then
    "$cli" build "$compose"
    test -s "$compose/build/app-debug.apk"
    test ! -e "$compose/build/tide-test.apk"
fi
