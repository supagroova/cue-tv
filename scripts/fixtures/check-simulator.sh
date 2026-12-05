#!/usr/bin/env bash
# Reproduce the CI simulator lane locally, including its owned torrent peer.
set -euo pipefail
cd "$(dirname "$0")/../.."
fixture_destination=${1:?Usage: check-simulator.sh DESTINATION [ci|unit]}
case "${2:-ci}" in
  ci) fixture_target=apple-ci-test ;;
  unit) fixture_target=apple-test ;;
  *) echo 'Expected ci or unit' >&2; exit 2 ;;
esac
mkdir -p .agent-work
fixture_log=$(mktemp "$PWD/.agent-work/simulator-seeder.XXXXXX")
fixture_pid=""
cleanup() {
  [[ -z "$fixture_pid" ]] || kill "$fixture_pid" 2>/dev/null || true
  [[ -z "$fixture_pid" ]] || wait "$fixture_pid" 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cargo +1.100.0 build --locked --manifest-path native/cue-torrent/Cargo.toml --example seed --target-dir .agent-work/native-target
env -u CUE_LONG_FIXTURE .agent-work/native-target/debug/examples/seed >"$fixture_log" 2>&1 &
fixture_pid=$!
for _ in {1..30}; do
  kill -0 "$fixture_pid" || { cat "$fixture_log"; exit 1; }
  if rg -q 'Fixture peer ready' "$fixture_log"; then break; fi
  sleep 1
done
rg -q 'Fixture peer ready' "$fixture_log" || { cat "$fixture_log"; exit 1; }
make "$fixture_target" DESTINATION="$fixture_destination"
