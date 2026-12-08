# showRSS in Cue TV

Open **Add-ons & sources → showRSS**. Copy a public show feed or a personal
feed URL from showRSS, enter it on Apple TV and choose **Preview feed**.
Choose **Add feed** to save it. Personal feeds should include magnets and
the showRSS namespace. Cue TV preserves the filters in your feed URL.

Open **Recently released · showRSS** from Home or find the series through
the normal Stremio catalogues. Choose the episode and look for the
**showRSS** source group. When the torrent does not identify a file, Cue TV
asks you to choose one. Existing Stremio identity controls resume and
watched progress.

The feed manager shows the last successful refresh, retains recent saved
releases if a refresh fails, and lets you remove a feed. Entries that
lack a usable show or episode match can be inspected there. Personal
feed URLs stay in the device Keychain. Feed subscriptions are local to
Cue TV and playback uses the embedded torrent engine.

## Verification

Run the public feed check on a disposable guest simulator with no saved
feeds. This check reaches showRSS, TVmaze and Stremio, and stays out of
push CI.

```sh
bash scripts/fixtures/check-showrss-live.sh 'platform=tvOS Simulator,id=SIMULATOR_UUID'
```

The owned playback fixture separately verifies the torrent path including
file choice, seek and resume after relaunch.

```sh
bash scripts/fixtures/check-journey.sh 'platform=tvOS Simulator,id=SIMULATOR_UUID' \
  StandaloneJourneyTests/testShowRSSReleasePlaysAndResumes
```

See the [implementation plan](SHOWRSS-IMPLEMENTATION-PLAN.md) for identity
rules and scope. Live personal feed compatibility and playback on physical
Apple TV remain pending.
