#!/usr/bin/env bash
# Interactive preview of the production UI with owned synthetic catalogue/media.
# Keep this terminal open; Ctrl-C stops only this preview's fixture processes.
set -euo pipefail
cd "$(dirname "$0")/../.."
preview_device=${1:?Usage: bash scripts/fixtures/preview-simulator.sh SIMULATOR_UDID}
preview_pid=""
preview_peer_pid=""
mkdir -p .agent-work
preview_dir=$(mktemp -d "$PWD/.agent-work/preview.XXXXXX")
cleanup() {
  [[ -z "$preview_pid" ]] || kill "$preview_pid" 2>/dev/null || true
  [[ -z "$preview_peer_pid" ]] || kill "$preview_peer_pid" 2>/dev/null || true
  [[ -z "$preview_pid" ]] || wait "$preview_pid" 2>/dev/null || true
  [[ -z "$preview_peer_pid" ]] || wait "$preview_peer_pid" 2>/dev/null || true
  rm -rf -- "$preview_dir"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
python3 scripts/fixtures/generate-journey.py "$preview_dir"
cargo +1.100.0 build --locked --manifest-path native/cue-torrent/Cargo.toml --example journey_seed --target-dir .agent-work/native-target
.agent-work/native-target/debug/examples/journey_seed "$preview_dir" >"$preview_dir/peer.log" 2>&1 &
preview_peer_pid=$!
for _ in {1..50}; do
  kill -0 "$preview_peer_pid"
  if rg -q 'Journey peer ready' "$preview_dir/peer.log"; then break; fi
  sleep 0.1
done
rg -q 'Journey peer ready' "$preview_dir/peer.log"
python3 scripts/fixtures/serve-addon.py --fixture-manifest "$preview_dir/manifest.json" &
preview_pid=$!
sleep 0.2
kill -0 "$preview_pid"
curl --fail --silent http://127.0.0.1:42427/manifest.json >/dev/null
xcodegen generate --spec apple-tv/project.yml
xcodebuild -project apple-tv/SittingRoomTV.xcodeproj -scheme SittingRoomTV -configuration Debug -derivedDataPath .agent-work/DerivedData CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= AppIdentifierPrefix=CueTVSimulator. -destination "platform=tvOS Simulator,id=$preview_device" build >"$preview_dir/build.log" 2>&1 || { cat "$preview_dir/build.log"; exit 1; }
xcrun simctl bootstatus "$preview_device" -b
xcrun simctl install "$preview_device" .agent-work/DerivedData/Build/Products/Debug-appletvsimulator/SittingRoomTV.app
SIMCTL_CHILD_CUE_JOURNEY_FIXTURE=1 xcrun simctl launch --terminate-running-process "$preview_device" com.rupertlaycock.couchtv.appletv
open -a Simulator --args -CurrentDeviceUDID "$preview_device"
printf '%s\n' 'Cue TV preview is running. Browse Owned series → Owned series 2 → S2 E2 → Owned peer fixture.' 'Generated test video is green; no account or external media is used.' 'Keep this terminal open. Ctrl-C stops the fixture; the app can be closed normally.'
while kill -0 "$preview_pid" 2>/dev/null && kill -0 "$preview_peer_pid" 2>/dev/null; do sleep 1; done
exit 1
