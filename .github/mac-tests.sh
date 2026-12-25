#!/bin/bash
# Spodrs on the owner's Mac mini: all tests on a normal iPhone, then the screens on a small (light) and a large
# (dark) iPhone. Uses only simulators made here and deletes them at the end.
set -uo pipefail
cd "$(dirname "$0")/.."
OUT="$RESULTS_DIR"; CREATED=(); FAILED=""
cleanup() { for id in "${CREATED[@]:-}"; do [ -n "$id" ] && { xcrun simctl shutdown "$id"; xcrun simctl delete "$id"; } >/dev/null 2>&1; done; }
trap cleanup EXIT
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x.get('platform')=='iOS']; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
newsim() { # label, device types...
  local label=$1; shift; UDID=""
  for t in "$@"; do UDID=$(xcrun simctl create "Spodrs-$label-$$" "com.apple.CoreSimulator.SimDeviceType.$t" "$RT" 2>/dev/null) && { echo "$label: $t $RT" >> "$OUT/devices.txt"; break; }; done
  [ -n "$UDID" ] || { echo "no simulator for $label"; exit 1; }
  CREATED+=("$UDID"); xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 >/dev/null 2>&1
}
run() { # label, test options...
  local label=$1; shift
  xcodebuild test-without-building -project app/Spodrs.xcodeproj -scheme Spodrs -destination "id=$UDID" -derivedDataPath "$DERIVED_DATA" \
    -resultBundlePath "/tmp/spodrs-$$-$label.xcresult" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO "$@" > "$OUT/tests-$label.txt" 2>&1 || FAILED="$FAILED $label"
  xcrun xcresulttool export attachments --path "/tmp/spodrs-$$-$label.xcresult" --output-path "$OUT/screens-$label" >/dev/null 2>&1
  rm -rf "/tmp/spodrs-$$-$label.xcresult"
  grep -E "error:|Executed|PERF|CTA|\*\* TEST" "$OUT/tests-$label.txt" | head -60
}
git rev-parse HEAD | tee "$OUT/commit.txt"
(cd app && xcodegen generate) || exit 1
xcodebuild build-for-testing -project app/Spodrs.xcodeproj -scheme Spodrs -destination "id=$SIMULATOR_ID" -derivedDataPath "$DERIVED_DATA" CODE_SIGNING_ALLOWED=NO > "$OUT/build.txt" 2>&1
grep -E "error:|warning: .*(swift6|deprecated)|\*\* TEST BUILD" "$OUT/build.txt" | sort -u | head -40
grep -qF "** TEST BUILD SUCCEEDED **" "$OUT/build.txt" || exit 1
newsim normal iPhone-17-Pro iPhone-16-Pro; run normal
newsim small iPhone-SE-3rd-generation; run small -only-testing:SpodrsUITests
newsim large iPhone-17-Pro-Max iPhone-16-Pro-Max; xcrun simctl ui "$UDID" appearance dark; run large -only-testing:SpodrsUITests
echo "failed:${FAILED:- none}"; [ -z "$FAILED" ]
