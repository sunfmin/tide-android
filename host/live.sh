# A live session can run only the local pair previously installed by device.
live_prepare() {
    local package nonce runner=ComposeRunner binary path actual expected id
    [[ $ui == compose && -s build/app-debug.apk && -s build/tide-test.apk ]] ||
        die "Run device on a Compose project before live"
    jar tf build/tide-test.apk | grep -Fx assets/tide-live-v1 >/dev/null ||
        die "Re-run device to install a live-enabled test APK"
    package=$(aapt2 dump badging build/app-debug.apk | sed -n "s/^package: name='\([^']*\)'.*/\1/p")
    [[ $package =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$ ]] || die "Invalid application ID"
    for binary in build/app-debug.apk build/tide-test.apk; do
        id=$package
        if [[ $binary == build/tide-test.apk ]]; then id=$package.tidetest; fi
        path=$(timeout 10 "${target[@]}" shell pm path --user "$phone_user" "$id" | tr -d '\r')
        [[ $path =~ ^package:/data/app/[a-zA-Z0-9._=~+/-]+/base\.apk$ ]] || die "Missing single APK for $id"
        actual=$(timeout 15 "${target[@]}" shell sha256sum "${path#package:}")
        expected=$(sha256sum "$binary")
        [[ ${actual%% *} == "${expected%% *}" ]] || die "Installed $id differs. Run device first."
    done
    if [[ -f test/TodoRunner.kt ]]; then runner=TodoRunner; fi
    nonce=$(od -An -N32 -tx1 /dev/urandom | tr -d ' \n')
    [[ $nonce =~ ^[0-9a-f]{64}$ ]] || die "Cannot create live session"
    # Do not forward Git credentials. Unpublished starters point at the template.
    local origin root=""
    origin=$(git config --get remote.origin.url 2>/dev/null || :)
    if [[ $origin =~ ^https://github\.com/[a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+$ ]]; then
        root=$(git rev-parse --show-toplevel)
    else
        origin=https://github.com/sunfmin/tide-android.git
    fi
    jq -cn --arg serial "${target[2]}" --arg user "$phone_user" --arg nonce "$nonce" \
        --arg component "$package.tidetest/dev.tide.test.$runner" --arg origin "$origin" --arg root "$root" \
        --arg project "${PWD##*/}" --arg started "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
        '{serial:$serial,user:$user,nonce:$nonce,started:$started,component:$component,
          app:{origin:$origin,root:$root,project:$project}}'
}
