# An explicit session in the installed Todo debug app. Only its private
# recording directory is ever listed or read. No device-wide input capture.
record_flow() {
    local mode=$1 fixture=$2 take=$3 package names available file id
    [[ -s build/app-debug.apk && -f src/Recording.kt ]] ||
        die "Run device on a recording-enabled Todo project first"
    package=$(aapt2 dump badging build/app-debug.apk | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
    [[ $package =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$ ]] || die "Invalid app ID"
    local access=(run-as "$package" --user "$phone_user")
    timeout 12 "${target[@]}" shell -T "${access[@]}" id -u >/dev/null ||
        die "The Todo debug app must be installed and support run-as"
    if [[ $mode == start ]]; then
        case "$fixture" in sample|empty|loadError) ;; *) die "Invalid fixture" ;; esac
        local status
        status=$(timeout 30 "${target[@]}" shell am start -W --user "$phone_user" \
            -n "$package/dev.tide.todo.MainActivity" --ez dev.tide.test.RECORD true \
            --es dev.tide.test.FIXTURE "$fixture")
        grep -q '^Status: ok' <<< "$status" || die "Could not open the recording activity"
        jq -cn --arg app "$package" '{applicationId:$app,recordings:[]}'
        return
    fi
    names=$(timeout 15 "${target[@]}" shell -T "run-as $package --user $phone_user sh -c 'if [ -d files/tide-recordings ]; then ls -1 files/tide-recordings; fi'")
    available=$(printf '%s\n' "$names" | tr -d '\r' | jq -Rsc '
        split("\n") | map(select(test("^r[0-9]{13}-[0-9a-f]{8}[.]json$"))|rtrimstr(".json")) | sort | reverse')
    if [[ $mode == list ]]; then
        jq -cn --arg app "$package" --argjson ids "$available" '{applicationId:$app,recordings:$ids}'
        return
    fi
    [[ $mode == import ]] || die "Invalid recording mode"
    id=${take:-$(jq -r '.[0] // ""' <<< "$available")}
    [[ $id =~ ^r[0-9]{13}-[0-9a-f]{8}$ ]] || die "No matching saved recording"
    jq -e --arg id "$id" 'index($id) != null' <<< "$available" >/dev/null || die "Recording not found"
    file="files/tide-recordings/$id.json"
    # Preserve duplicate keys until the strict JSON decoder has checked the file.
    timeout 15 "${target[@]}" shell -T "${access[@]}" cat "$file" |
        jq -Rcs --arg app "$package" --arg id "$id" '
            {applicationId:$app,recordings:[$id],payload:.}'
}
