#!/bin/bash
# Records the raw scenes for the App Store previews in a simulator of its own,
# one .mp4 per test in GravityUITests/StoreVideoTests.swift.
#
# usage: scripts/record-store-videos.sh iphone|ipad de|en [scene ...]
#        scripts/record-store-videos.sh iphone de supernova comets
set -euo pipefail
cd "$(dirname "$0")/.."

kind=$1 language=$2
shift 2
case $kind in
  iphone) model="iPhone 17 Pro Max" ;;
  ipad)   model="iPad Pro 13-inch (M5)" ;;
  *) echo "unknown device: $kind" >&2; exit 1 ;;
esac
model=${BYPASS_DEVICE:-$model}
scenes=("$@")
if [ ${#scenes[@]} -eq 0 ]; then
  scenes=($(sed -n 's/.*func test_\([A-Za-z]*\)().*/\1/p' GravityUITests/StoreVideoTests.swift))
fi

name="By-Pass Video $kind"
device=$(xcrun simctl list devices available | sed -n "s/^ *$name (\([0-9A-F-]*\)).*/\1/p" | head -1)
[ -n "$device" ] || device=$(xcrun simctl create "$name" "$model")
xcrun simctl bootstatus "$device" -b >/dev/null

# SYMROOT and OBJROOT: a custom build location in the Xcode settings would
# otherwise win over -derivedDataPath and mix the products with other checkouts
data=$PWD/build/videos-dd/$kind
run() {
  TEST_RUNNER_BYPASS_VIDEOS=1 TEST_RUNNER_BYPASS_LANGUAGE=$language xcodebuild \
    -project By-Pass.xcodeproj -scheme By-Pass -destination "id=$device" -derivedDataPath "$data" \
    SYMROOT="$data/Build/Products" OBJROOT="$data/Build/Intermediates.noindex" "$@"
}
mkdir -p "build/videos/$kind-$language"
run build-for-testing >"build/videos/build-$kind.log" 2>&1 || { grep -E "error:|FAILED" "build/videos/build-$kind.log"; exit 1; }

failed=()
recorder=
# an aborted run must not leave a recording behind
trap '[ -z "$recorder" ] || kill -INT $recorder 2>/dev/null || true' EXIT
trap 'exit 130' INT TERM
for scene in "${scenes[@]}"; do
  base="build/videos/$kind-$language/$scene"
  # effectsMenu stores the effect it switches on; every scene starts clean
  xcrun simctl uninstall "$device" de.appnoe.by-pass.debug
  xcrun simctl io "$device" recordVideo --codec h264 --force "$base.mp4" >"$base.recorder.log" 2>&1 &
  recorder=$!
  if run test-without-building -parallel-testing-enabled NO \
      -only-testing:"GravityUITests/StoreVideoTests/test_$scene" >"$base.log" 2>&1
  then echo "ok      $scene"
  else echo "FAILED  $scene (see $base.log)"; failed+=("$scene")
  fi
  kill -INT $recorder 2>/dev/null || true
  # e.g. "Resource busy" while an aborted recording still blocks the simulator
  wait $recorder || { echo "FAILED  $scene (no recording, see $base.recorder.log)"; failed+=("$scene"); }
done
[ ${#failed[@]} -eq 0 ]
