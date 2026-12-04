# Simulator-first development merge

## Decision — 4 December 2026

The user asked to finish simulator testing and prepare the entire phase PR stack
for merging, with physical Apple TV testing deferred until the full UI is available
to inspect and use. This supersedes older statements that an unpaired device or an
unrun physical matrix makes the development PRs unmergeable. It does not declare
the personal release qualified, change the direct-torrent architecture, or erase
failed/not-run evidence.

The stack order is #3 → #4 → #5 → #6 → #7 → #8 → #13 → #15 → #16.
Each PR targets the preceding branch; merge in that order and recheck bases/checks
as GitHub retargets the remaining stack. No merge to main has been performed.

## What the UI contains

The normal app entry is `StandaloneHome`, not the Playback Lab or Android pairing.
It provides guest/account state, add-on installation, catalogue search and title
lists, details and season/episode choice, library/watched controls, source selection,
in-app VLC playback, Resume/Restart, account recovery and help. The current design
uses text lists and native tvOS focus; it is a functional interface, not a finished
poster-based visual redesign.

The owned-fixture tour injects a local add-on into the real Core and renders the
same production views. The peer sends generated H.264/AAC video; episode two has
green pixels, independently checked by the UI test. Synthetic names/video and the
Mac-hosted fixture are test inputs, not a proposed production dependency. Screenshots
are attached to the simulator result, including home, titles, episodes, sources and
actual decoded playback. Private account data is not used.

## Try the UI locally

From this checkout, with the same pinned toolchain used for tests:

```sh
xcrun simctl list devices available
bash scripts/fixtures/preview-simulator.sh <Apple-TV-simulator-UDID>
```

This builds/installs the Debug simulator app and opens Simulator. The script was
verified through successful build, installation and process launch on 4 December;
foreground inspection was unavailable because the Mac was locked. Keep the terminal
running while browsing. Use Simulator's tvOS remote/keyboard controls to navigate
Owned series → Owned series 2 → S2 E2 → Owned peer fixture. The second episode is
green generated video; use Back to stop and return. Ctrl-C stops the preview's
fixture processes. Guest data is in memory; no personal account is loaded. Do not
run this while automated simulator tests are using the same fixture ports.

## Merge evidence

The 4 December qualification found and fixed two concrete integration failures:

- Cinemeta's catalogue uses an HTTPS CDN redirect. Core previously rejected it.
  Resource GET/HEAD requests now follow at most three redirects, forbid HTTPS
  downgrades, credential-bearing targets and cross-origin cleartext redirects,
  and omit Referer. Account writes still never follow redirects. Pinned reqwest
  strips sensitive headers when the destination origin changes. Four real-socket
  regression cases and the complete 123-test native Core suite pass.
- External plain WebVTT rendered initially but disappeared after Off → On within
  a long cue. Plain timed-text cues are now normalized to SubRip for the pinned
  player, preserving times, overlap and text. Rich WebVTT is retained unchanged;
  its styling/positioning/reselection is not newly qualified. The simulator
  caption-on/off/reselect journey passes without weakening its pixel assertions.
  The pixel helper also stopped downsampling away thin caption strokes.

| Check | Result and local task receipt |
| --- | --- |
| Fifteen standalone UI journeys | Initial run `7a17fb1d46974aa6b35e71d0d6dca8de`: fourteen passed, subtitle case failed. Retained as failure evidence. |
| Subtitle regression after fixes | `b07bc8d355544911bc5dabdf9a57a302`: passes, including visible captions, Off, reselection and preserved playback position. |
| Live Cinemeta through simulator Core | `8f81a85197e94e199b9e1c8a5da3b24a`: public manifest, catalogue and matching metadata pass; no account or media download. |
| Final complete playback journey | `2bd89c85a3994e4abab63bec50deb952`: all 15 pass in 515.654 seconds on `1f608e83b0c0fa0c967b39663c7559fdeed4af43`, with identical source digest before/after. Includes actual peer playback, subtitle off/on, Home interruption, process relaunch and abrupt termination. |
| Simulator unit suite | `9c6bc8e3e53e4dfda97bfdc1fa25f872`: 86 tests pass with the owned fixture peer; identical source digest before/after. |
| Account UI journey | `387afbba8a454150b265c1d466b674af`: all four synthetic account scenarios pass. |
| Native Core suite | `e007042a1cbd4925ab930210a1c0125a`: 123 tests pass; final socket-fixture header parsing also passes in `a00fa9fc3da84d7292ef01c5b69799e0`. |

Task receipts and raw logs are local under `.agent-work/tasks/simulator-merge-readiness/`.
The initial journey run includes documentation/new opt-in-file edits during execution;
its production sources did not change. Later receipts record exact source digests.
The earlier Mac command-line live probe failure is retained, but is no longer the
only platform evidence: the actual simulator app now passes the live Core test.
No firewall rule or TLS certificate-validation setting was changed.

Routine CI retains all existing assertions; the broader journey and live checks
remain explicit local/opt-in checks. Final simulator and GitHub results are also
recorded in the PR validation notes.

Run from the checkout with the pinned Rust/XcodeGen toolchain on PATH:

```sh
bash scripts/fixtures/check-journey.sh 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)'
bash scripts/fixtures/check-account-journey.sh 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)'
bash scripts/fixtures/check-simulator.sh 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)'
```

The optional live metadata probe uses a separate XcodeGen specification and test
target, absent from routine CI. It contacts public Cinemeta through the app's native
Core, with no credentials, torrents or media downloads:

```sh
CUE_LIVE_ADDON_PROBE=1 bash scripts/fixtures/check-live-addon.sh 'platform=tvOS Simulator,name=Apple TV 4K (3rd generation)'
```

The simulator wrapper starts and stops its owned peer automatically; add `unit`
as its second argument to run only the unit target. Calling `make apple-test`
directly requires an already-running fixture seeder, just as in CI.

Do not run simulator/build commands concurrently in one checkout. The live script
restores normal project generation on exit. A network failure must remain a failed
observation; fixture success is not a live-service claim.

## Pending personal-release work

- All A2737 device rows Q01–Q18 in [phase 6](PHASE-6.md), including isolated tracker/
  DHT tests, media compatibility, measured budgets, real sleep/suspension, remote/
  accessibility, independence with the Mac/Pi unavailable, and signed install/upgrade.
- Actual device OS/build and toolchain compatibility, signing identity and renewal.
- Live account qualification with user-provided access; synthetic account integration
  proves the local protocol/state handling, not the user's real account.
- Complete corresponding source/build materials and combined-binary notices for the
  pinned prebuilt VLC package before claiming a complete personal-release handover.
  Existing exact pins, hashes, source patches and partial inventory remain retained.
- Broader native fault/timeout, playback-save failure UI and console-privacy
  qualification described in [phase 5](PHASE-5.md). Existing coverage must not be
  represented as exhaustive fault injection.

These limitations stay visible when the development PRs leave draft. No signed
binary is being distributed or described as release-ready by this merge decision.
