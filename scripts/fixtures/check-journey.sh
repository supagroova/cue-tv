#!/usr/bin/env bash
# Opt-in real Core/add-on navigation proof, kept out of short automatic CI.
set -euo pipefail
cd "$(dirname "$0")/../.."
journey_pid=""
peer_pid=""
search_pid=""
multiple_pid=""
recovery_pid=""
delayed_pid=""
shelf_pid=""
seasons_pid=""
journey_test="${2:-StandaloneJourneyTests}"
journey_dir=$(mktemp -d "$PWD/.agent-work/journey.XXXXXX")
cleanup() {
  [[ -z "$seasons_pid" ]] || kill "$seasons_pid" 2>/dev/null || true
  [[ -z "$shelf_pid" ]] || kill "$shelf_pid" 2>/dev/null || true
  [[ -z "$delayed_pid" ]] || kill "$delayed_pid" 2>/dev/null || true
  [[ -z "$recovery_pid" ]] || kill "$recovery_pid" 2>/dev/null || true
  [[ -z "$multiple_pid" ]] || kill "$multiple_pid" 2>/dev/null || true
  [[ -z "$search_pid" ]] || kill "$search_pid" 2>/dev/null || true
  [[ -z "$journey_pid" ]] || kill "$journey_pid" 2>/dev/null || true
  [[ -z "$peer_pid" ]] || kill "$peer_pid" 2>/dev/null || true
  [[ -z "$peer_pid" ]] || wait "$peer_pid" 2>/dev/null || true
  rm -rf -- "$journey_dir"
}
trap cleanup EXIT
wait_for_addon() {
  local port="$1" pid="$2"
  local endpoint="http://127.0.0.1:$port/manifest.json"
  for _ in {1..20}; do
    kill -0 "$pid"
    if curl --fail --silent "$endpoint" >/dev/null; then return; fi
    sleep 0.1
  done
  curl --fail --silent "$endpoint" >/dev/null
}

python3 scripts/fixtures/generate-journey.py "$journey_dir"
cargo +1.100.0 build --locked --manifest-path native/cue-torrent/Cargo.toml --example journey_seed --target-dir .agent-work/native-target
.agent-work/native-target/debug/examples/journey_seed "$journey_dir" >"$journey_dir/peer.log" 2>&1 &
peer_pid=$!
for _ in {1..50}; do
  kill -0 "$peer_pid"
  if rg -q 'Journey peer ready' "$journey_dir/peer.log"; then break; fi
  sleep 0.1
done
rg -q 'Journey peer ready' "$journey_dir/peer.log"
python3 scripts/fixtures/serve-addon.py --fixture-manifest "$journey_dir/manifest.json" &
journey_pid=$!
wait_for_addon 42427 "$journey_pid"
case "$journey_test" in
  StandaloneJourneyTests|StandaloneJourneyTests/testSearchBadgesOnlyTheExactSavedFeedMatch|StandaloneJourneyTests/testSourceFilterFindsAReleaseBeyondTheFirstPage)
    python3 scripts/fixtures/serve-addon.py --port 42527 &
    search_pid=$!
    wait_for_addon 42527 "$search_pid"
    ;;
esac
case "$journey_test" in
  StandaloneJourneyTests|StandaloneJourneyTests/testMovieWithSeveralSourcesOffersAChoice)
    python3 scripts/fixtures/serve-addon.py --port 42529 --multiple-film-sources &
    multiple_pid=$!
    wait_for_addon 42529 "$multiple_pid"
    ;;
esac
case "$journey_test" in
  ShowRSSDirectPlaybackTests|ShowRSSDirectPlaybackTests/testInstallSourceAndPlayTheSameEpisode|StandaloneJourneyTests|StandaloneJourneyTests/testProviderFailureOffersRetry|StandaloneJourneyTests/testUnsupportedSourcesHaveTheirOwnExplanation|StandaloneJourneyTests/testPlayableSourceOnLaterPageDoesNotShowAMiss|StandaloneJourneyTests/testPlayableProviderSurvivesAnotherProviderFailure)
    python3 scripts/fixtures/serve-addon.py --port 42531 --source-outcomes --fixture-manifest "$journey_dir/manifest.json" &
    recovery_pid=$!
    wait_for_addon 42531 "$recovery_pid"
    ;;
esac
case "$journey_test" in
  StandaloneJourneyTests|StandaloneJourneyTests/testBackDuringSourceLookupNeverStartsPlayback|StandaloneJourneyTests/testHomeDuringSourceLookupNeverStartsPlayback)
    python3 scripts/fixtures/serve-addon.py --port 42533 --delay-film-sources --multiple-film-sources &
    delayed_pid=$!
    wait_for_addon 42533 "$delayed_pid"
    ;;
esac
case "$journey_test" in
  ShowRSSDirectPlaybackTests|ShowRSSDirectPlaybackTests/testHomeShelfFocusReachesBothEdgesWithoutOpeningAShow)
    python3 scripts/fixtures/serve-addon.py --port 42535 &
    shelf_pid=$!
    wait_for_addon 42535 "$shelf_pid"
    ;;
esac
case "$journey_test" in
  ShowRSSDirectPlaybackTests|ShowRSSDirectPlaybackTests/testSourceFilterStaysSelectedInAnUnmatchedSeason)
    python3 scripts/fixtures/serve-addon.py --port 42537 &
    seasons_pid=$!
    wait_for_addon 42537 "$seasons_pid"
    ;;
esac
xcodegen generate --spec apple-tv/project.yml
xcodebuild -project apple-tv/SittingRoomTV.xcodeproj -scheme SittingRoomTV -configuration Debug -derivedDataPath .agent-work/DerivedData CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= AppIdentifierPrefix=CueTVSimulator. -destination "${1:-platform=tvOS Simulator,name=Apple TV 4K (3rd generation)}" "-only-testing:SittingRoomTVUITests/$journey_test" test

if [[ -n "$search_pid" ]]; then
  curl --fail --silent http://127.0.0.1:42527/request-counts |
    python3 -c 'import json, sys; counts = json.load(sys.stdin); assert counts == {"stream": 0, "announce": 0}, counts; print("Search made zero stream and tracker requests.")'
fi
if [[ -n "$multiple_pid" ]]; then
  curl --fail --silent http://127.0.0.1:42529/request-counts |
    python3 -c 'import json, sys; counts = json.load(sys.stdin); assert counts == {"stream": 1, "announce": 0}, counts; print("The film source picker made one lookup and no tracker requests.")'
fi
if [[ -n "$delayed_pid" ]]; then
  expected_lookups=2
  [[ "$journey_test" != StandaloneJourneyTests ]] || expected_lookups=4
  curl --fail --silent http://127.0.0.1:42533/request-counts |
    python3 -c 'import json, sys; counts = json.load(sys.stdin); assert counts == {"stream": int(sys.argv[1]), "announce": 0}, counts; print("Reopening sources made a fresh lookup and no tracker request.")' "$expected_lookups"
fi
if [[ -n "$shelf_pid" ]]; then
  curl --fail --silent http://127.0.0.1:42535/request-counts |
    python3 -c 'import json, sys; counts = json.load(sys.stdin); assert counts == {"stream": 0, "announce": 0}, counts; print("Shelf focus made zero stream and tracker requests.")'
fi
if [[ -n "$seasons_pid" ]]; then
  curl --fail --silent http://127.0.0.1:42537/request-counts |
    python3 -c 'import json, sys; counts = json.load(sys.stdin); assert counts == {"stream": 0, "announce": 0}, counts; print("Switching seasons made zero stream and tracker requests.")'
fi
