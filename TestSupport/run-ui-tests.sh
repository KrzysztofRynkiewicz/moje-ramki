#!/bin/bash
# Runs the UI tests in the simulator against stand-in frames on this Mac. Needs
# Go. Photos the frames receive end up in TestSupport/fakeframe/.work/received.
#
#   TestSupport/run-ui-tests.sh ["iPhone 17"] [extra xcodebuild arguments]
set -euo pipefail
cd "$(dirname "$0")/.."

device=${1:-iPhone 17}
shift || true

fakeframe=$(TestSupport/fakeframe/build.sh)
work=$(dirname "$fakeframe")
rm -rf "$work/received" "$work/port"
"$fakeframe" -out "$work/received" -port-file "$work/port" 2>&1 | tee "$work/log" &
trap 'pkill -P "$(pgrep -f "$fakeframe" | tr "\n" ",")0" dns-sd; pkill -f "$fakeframe"' EXIT
until [ -s "$work/port" ]; do sleep 0.2; done

TEST_RUNNER_MOJERAMKI_GRID_PORT=$(cat "$work/port") xcodebuild test \
    -project MojeRamki.xcodeproj -scheme MojeRamki \
    -destination "platform=iOS Simulator,name=$device" \
    -only-testing:MojeRamkiUITests "$@"
