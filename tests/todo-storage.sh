#!/usr/bin/env bash
# Run against the test-only instrumentation installed by device on a Todo starter.
set -euo pipefail
if [[ $# != 2 || ! $1 =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$ ]]; then
    echo "Usage: $0 TODO_APP_ID ADB_SERIAL" >&2
    exit 2
fi
for phase in write read; do
    result=$(timeout 30 adb -s "$2" shell am instrument -w -r -e tide_storage "$phase" "$1.tidetest/dev.tide.test.TodoRunner")
    echo "$result"
    grep -q "INSTRUMENTATION_RESULT: tide_storage=$phase" <<< "$result"
    grep -q 'INSTRUMENTATION_CODE: -1' <<< "$result"
done
