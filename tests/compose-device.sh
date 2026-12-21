#!/usr/bin/env bash
# Opt-in hardware regression. Creates a new fixture and installs its two debug APKs.
set -euo pipefail
if [[ $# != 4 ]]; then
    echo "Usage: $0 CLI NEW_DIRECTORY DEDICATED_APP_ID ADB_SERIAL" >&2
    exit 2
fi
cli=$1
project=$2
"$cli" new "$project" --ui compose --id "$3"
# Both buttons start below the viewport. The three paths require both choices.
app="$project/assets/app.json"
jq '.scenes.home.body = (([range(1;10) |
    "第\(.)段　从车站向东，穿过松林，在远处的山坡上可以看到灯塔和小渔港。"
] | join("\n")) + "\n" + .scenes.home.body)' "$app" > "$project/long.json"
mv "$project/long.json" "$app"
"$cli" device "$project" --serial "$4" --variant large > "$project/build-result.json" || {
    cat "$project/build-result.json" >&2
    exit 1
}
report=$(jq -er .report "$project/build-result.json")
jq -e '.passed and .ui == "compose" and .variant == "large" and
    (.frames | length) == 13 and ([.frames[].tap] | contains(["sea","hill"]))' "$report" >/dev/null
cat "$project/build-result.json"
