#!/usr/bin/env bash
# Opt-in public Cinemeta metadata test in the actual tvOS simulator app process.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ "${CUE_LIVE_ADDON_PROBE:-}" != 1 ]]; then
  echo 'Set CUE_LIVE_ADDON_PROBE=1 to contact public Cinemeta (no account or media download).' >&2
  exit 2
fi
trap 'xcodegen generate --spec apple-tv/project.yml >/dev/null' EXIT
xcodegen generate --spec apple-tv/project-live.yml
xcodebuild -project apple-tv/SittingRoomTV.xcodeproj -scheme CueTVLive -configuration Debug -derivedDataPath .agent-work/DerivedData CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= AppIdentifierPrefix=CueTVSimulator. -destination "${1:-platform=tvOS Simulator,name=Apple TV 4K (3rd generation)}" -only-testing:SittingRoomTVLiveTests test
