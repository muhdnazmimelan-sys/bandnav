#!/bin/bash
# Runs the app in an iPhone simulator: plans a real route in Muar, then "drives" along it.
# Also plans trips across Malaysia, including Sabah and Sarawak.
# Fails if no route is found or if the app crashes. Leaves screenshots in shots/.
set -euo pipefail
APP="$1"
ID=my.bandnav.app
FROM="2.0442,102.5689"
TO="2.0640,102.5830"
mkdir -p shots
step() { echo "[${SECONDS}s] $*"; }

SIM=$(xcrun simctl list devices available -j | python3 -c "
import json, sys
d = json.load(sys.stdin)['devices']
print(next(x['udid'] for r in sorted(d, reverse=True) if 'iOS' in r for x in d[r] if x['name'].startswith('iPhone')))")
step "Booting $SIM"
xcrun simctl boot "$SIM"
xcrun simctl bootstatus "$SIM" -b
step "Installing"
xcrun simctl install "$SIM" "$APP"
xcrun simctl privacy "$SIM" grant location "$ID"
xcrun simctl location "$SIM" set "$FROM"
DOCS="$(xcrun simctl get_app_container "$SIM" "$ID" data)/Documents"

launch() { SIMCTL_CHILD_BANDNAV_DEMO="$TO" SIMCTL_CHILD_BANDNAV_START="$1" \
  xcrun simctl launch --terminate-running-process "$SIM" "$ID"; }
alive() { xcrun simctl spawn "$SIM" launchctl list | grep -q "$ID" || { echo "::error::App crashed: $1"; exit 1; }; }
wait_route() {
  for _ in $(seq 45); do [ -f "$DOCS/route.txt" ] && return; sleep 1; done
  xcrun simctl io "$SIM" screenshot shots/no-route.png
  echo "::error::No route after 45 s"; exit 1
}

step "Planning a route"
launch 0
wait_route
echo "::notice title=Route::$(python3 -c "import sys; print(open(sys.argv[1]).read().replace('%','%25').replace('\n','%0A'))" "$DOCS/route.txt")"
if grep -q '^FAILED' "$DOCS/route.txt"; then echo "::error::Routing failed"; exit 1; fi
step "Preview"
sleep 12
alive preview
xcrun simctl io "$SIM" screenshot shots/1-preview.png

cp "$DOCS/path.txt" path.txt
rm "$DOCS/route.txt"
step "Driving"
launch 1
wait_route
head -300 path.txt | xcrun simctl location "$SIM" start --speed=14 --interval=1 -
sleep 20
alive driving
xcrun simctl io "$SIM" screenshot shots/2-driving.png
sleep 20
alive driving
xcrun simctl io "$SIM" screenshot shots/3-driving.png
echo "::notice title=Drive::$(python3 -c "import sys; print(open(sys.argv[1]).read().replace('\n','%0A'))" "$DOCS/drive.txt")"

step "Trips across Malaysia"
SIMCTL_CHILD_BANDNAV_MALAYSIA=1 xcrun simctl launch --terminate-running-process "$SIM" "$ID"
for _ in $(seq 60); do [ -f "$DOCS/malaysia.txt" ] && break; sleep 1; done
[ -f "$DOCS/malaysia.txt" ] || { echo "::error::Malaysia trips did not finish"; exit 1; }
echo "::notice title=Malaysia::$(python3 -c "import sys; print(open(sys.argv[1]).read().replace('%','%25').replace('\n','%0A'))" "$DOCS/malaysia.txt")"
if grep -q '^FAILED' "$DOCS/malaysia.txt"; then echo "::error::A Malaysia trip failed"; exit 1; fi
