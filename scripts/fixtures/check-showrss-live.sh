#!/usr/bin/env bash
# Opt-in live import on a disposable guest simulator with no showRSS feeds.
set -euo pipefail
cd "$(dirname "$0")/../.."
destination=${1:?Usage: check-showrss-live.sh 'platform=tvOS Simulator,id=SIMULATOR_UUID'}
xcodegen generate --spec apple-tv/project.yml
TEST_RUNNER_CUE_SHOWRSS_LIVE=1 xcodebuild -project apple-tv/SittingRoomTV.xcodeproj \
  -scheme SittingRoomTV -configuration Debug -derivedDataPath .agent-work/DerivedData \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= \
  AppIdentifierPrefix=CueTVSimulator. -destination "$destination" \
  -only-testing:SittingRoomTVUITests/ShowRSSLiveTests test
