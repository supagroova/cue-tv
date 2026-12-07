# showRSS sources in Cue TV

Status: proposed implementation plan, 7 December 2026. Start from the first
branch containing the standalone playback stack and [add-on
management](ADDON-MANAGEMENT.md). This extends [stages 4–6 of the existing
plan](IMPLEMENTATION-PLAN.md) and follows the [PRD](PRD.md) requirements for
standalone playback, explicit episode and source selection, and resume.

## What users should be able to do

Add a public show feed or a personal showRSS feed from **Add-ons & sources**.
Open a supported episode in Cue TV and choose a release under **showRSS** on
the existing source screen. A **Recently released** row provides another way to
reach those episodes. Playback, seeking and resume use the same embedded torrent
engine, player and Stremio title/video identity as other sources. Feed fetching,
matching and playback run on Apple TV.

Feed subscriptions and refresh are local to Cue TV. Existing Stremio metadata,
library and watched progress still work for episodes that resolve to an exact
Stremio identity. The optional hosted add-on below covers reuse in other Stremio
clients. Public-feed support ships before personal feeds. Generic RSS, arbitrary
indexers, season-pack automation and background downloading are outside this
increment.

## Evidence and matching rules

The investigation sampled 43 public feeds, including 24 randomly selected
across different show ID ranges. One feed was empty. Across the 42 populated
feeds, 40 distinct external IDs resolved to the corresponding TVmaze show or
show family and exposed an IMDb ID. The feed leaves the ID provider unnamed.
In the original 37-feed batch, all 1,281 items declared enclosure length zero.
This sample supports trying TVmaze first and treating release size as unknown.
It provides no evidence about the shape of an actual personal feed.

| Observed input | Implementation rule |
|---|---|
| Three [Lioness](https://showrss.info/browse/1952) feeds share TVmaze ID 50415 and IMDb ID `tt13111078`. | Keep feed and release provenance separately. Group by verified Stremio series and video identity. |
| Two Doctor Who runs have similar names and different IDs. | Check TVmaze title or alias and any explicit year against the feed. Accept a user-confirmed mapping for ambiguous cases when that feature is added. |
| Lioness S03E08 has multiple showRSS episode IDs. Looking them up in TVmaze returns unrelated episodes. | Treat `tv:episode_id` as feed data. Match numbered releases using the series identity and season/episode, then adopt the exact video ID returned by Stremio metadata. |
| [The Daily Show](https://showrss.info/browse/60) has date-labelled releases in 2026. Its [TVmaze record](https://www.tvmaze.com/shows/3928/the-daily-show-with-trevor-noah) covers the Trevor Noah era. | An IMDb match can identify a series without resolving a release. Keep date-only releases unresolved until a date match against Stremio metadata has been verified for that series and numbering convention. |
| Some titles say “Special Season” without an episode number. | Hold ambiguous specials for review. A numbered special may match a unique season-zero video through the same metadata check. |
| Several releases can represent the same episode. | Normalize the BitTorrent v1 hash to bytes. Deduplicate identical hashes per episode across feeds, preserve provenance and keep alternate hashes as source choices. Hold conflicting claims about the episode for the same hash. |

Use the [TVmaze API](https://www.tvmaze.com/api) to resolve show identity, then
compare against the metadata Cue TV already loads. Avoid inferring a video ID
by concatenating IMDb, season and episode. A missing, conflicting or duplicated
metadata match yields an unresolved release. Publication time orders a feed
and never stands in for airdate. An empty successful feed and an unavailable
feed have distinct states.

The [Stremio RSS Catalog manifest](https://github.com/Aerya/stremio-rss-catalog/blob/f88707a1c9b85fb610a64276f59b7edcd59cae13/src/addon.js#L26-L37)
exposes catalogue and limited metadata resources. Its [RSS
parser](https://github.com/Aerya/stremio-rss-catalog/blob/f88707a1c9b85fb610a64276f59b7edcd59cae13/src/rss-parser.js#L423-L444)
extracts hashes for indexing. Cue TV should adopt the separation between
shows, releases and source provenance, plus retryable unmatched entries. Write
the adapter in the existing Swift and Rust codebase, using the GPL-3.0 project
as a design reference. Preserve validated magnet tracker hints for playback.

## Ownership and data flow

| Owner | Contract |
|---|---|
| Swift feed client and parser | Fetch and parse bounded RSS responses off the main actor. Produce release records with feed identity, show data, an episode hint, publication date, optional size and a validated torrent candidate. |
| Swift feed coordinator | Own subscriptions, TVmaze resolution, last successful refresh, cancellation and sanitized status. Store personal feed URLs locally in Keychain. Store bounded normalized results in app-private storage with a schema version. |
| Native Core session | Match incoming candidates against the current ready Stremio series/video, validate torrent data again and bind source choices to the current session generation and snapshot revision. Retain the selected source through the existing prepare/claim/close playback contract. |
| SwiftUI | Collect the feed URL, show source status and provenance, and present choices. Render only summaries and opaque row identifiers. |

One device-local subscription list fits the personal single-profile app.
Signing in or out replaces Core and invalidates outstanding results for that
session. Subscriptions remain on the device until removed in the feed manager.
Feed URLs, tracker query strings and magnets stay out of public snapshots,
console output, account add-on collections, and diagnostic attachments.

## Stages and acceptance

### 1. Parse and resolve one public feed

Build the task specified below. Use sanitized RSS conforming to the observed
schema and owned/mock metadata. Exercise a public request separately with
playback disabled. Exit when the parser preserves alternate Lioness-style
releases, produces one candidate per distinct hash, and leaves uncertain items
unresolved with a reason. No UI, storage or FFI changes are needed for this slice.

### 2. Prove the existing playback handoff in the simulator

Use a fixture feed whose release points to the existing owned multi-file
torrent. Load fixture metadata through Core, choose a numbered episode, and
deliver the matching source to the same preparation path used for add-ons.
Add a test seam in the existing journey fixture before wiring public UI.

- Use the current series and exact video identity from Core. Capture session,
  video ID and source generation before loading feed candidates. Apply the
  result only if all three still match. Native rechecks ready metadata,
  revision/generation and bounded torrent payloads before accepting a source.
- In `native/cue-core/src/sources.rs`, give listing, paging and prepare a
  shared source lookup across local and add-on rows. In `session.rs`, retain
  the selection used to build the prepared request. Reuse the versioned bridge
  and bounded payload conventions in `ffi.rs`, `include/cue_core.h` and
  `NativeCoreService.swift`. No feed network I/O on the native session owner.
- Prove that the pinned Core Player can account for that episode with a
  local source. `player.rs` currently uses both a ready metadata request
  and the stream resource path for watched state and resume. Preserve those
  identities with a local-only selection if the fixture supports it. If that
  representation fails, record the failing invariant and settle the identity
  change before building screens. Avoid masquerading as an installed add-on
  or submitting local source requests to the network.
- Leave file index unset when the feed provides none. Show the real file
  candidates from torrent metadata and require a choice for ambiguous packs.
  Keep the existing playback owner responsible for seek, stop, cache and
  cleanup.

Exit when the owned fixture reaches a first frame on the correct file, seeks,
closes and resumes the same episode after relaunch. Repeat selection and stop
to check duplicate effects and cleanup. Prove late feed results cannot replace
another episode’s sources. Keep the fixture playback journey opt-in via
`scripts/fixtures/check-journey.sh`. Lightweight parser and bridge tests run
in the existing push checks.

### 3. Add public feeds to normal navigation

Extend `AddonManagerView.swift` with **showRSS feeds** and a form for
preview, add, refresh and remove. Route both Home and the empty-source
shortcut into it. Add a showRSS source group in `StandaloneHome.swift` and
keep add-on sources usable while the feed loads or fails. After adding a feed
from an episode, return focus to that flow and make refreshed choices
available without reopening the app.

Persist public subscriptions and bounded last-good results. Distinguish stale
results with the last successful refresh time. A feed's rolling window must
not erase all prior results on each successful fetch. Use bounded retention
and source provenance so removal can clear releases exclusive to that feed.
Use manual refresh and foreground refresh when due, initially guided by the
feed TTL. Coalesce concurrent refreshes. Record last attempt, last success and
sanitized failure. A fetch completing after removal must not recreate the feed.

Exit when Siri Remote navigation covers empty-source entry, preview, confirm,
refresh and return to the exact episode. Verify the saved feed survives app
relaunch, removal persists, and a second refresh yields no duplicate rows.

### 4. Add personal feeds and a recent releases row

Inspect a redacted or explicitly provided personal feed before locking its URL
shape and item schema. Test a synthetic multi-show feed with quality variants,
duplicates across subscriptions, missing IDs and an empty response. Preserve
feed filter query parameters locally. Test that saved URLs and feed payloads
do not leak into logs, snapshots or Stremio add-on sync, and that deleting a
feed clears its saved URL and source-specific history. Exercise schema v1
reopen and migration behavior without touching existing library state.

Show **Recently released** from the local index, ordered by publication date.
Open matched entries in the existing Stremio details and source flow. Show
unresolved entries and reasons in the feed manager. Add explicit date or
special matching only when representative fixtures establish a unique mapping.
Verify signed-in and guest flows with synthetic profiles.

### 5. Verify the complete journey

Run the existing native suite, unsigned tvOS build, simulator suite and an
opt-in fixture journey. Use a short remote-navigation test for adding a feed
and finding the resulting source. Keep live requests opt-in and out of the
push CI critical path. Public feeds establish live import; owned media
establishes playback, seek and resume. Record exact commands, revision,
outcomes and artifact locations with `scripts/agent/task.py`.

Physical qualification stays pending for the full UI session on the user's
Apple TV. Include personal-feed import, first frame, seek, resume, file
selection and cleanup with the Mac and DietPi unavailable. Simulator results
are development evidence; the device report records release qualification.

### Optional follow-up. Expose a conventional Stremio add-on

If playback choices need to appear in other Stremio clients, expose a hosted
HTTPS manifest with a `stream` resource for the exact Stremio video IDs. Return
valid `infoHash` and supported tracker hints using the [Stremio stream
format](https://github.com/Stremio/stremio-addon-sdk/blob/master/docs/api/responses/stream.md).
A catalogue can be added independently. Verify metadata mapping and file
selection in each supported client before exposing ambiguous multi-file
torrents. Treat feed credential storage and service access as a separate
deployment decision. The built-in Cue TV path remains independent of that
service.

## First task. Public feed to verified episode candidates

### Goal and acceptance

Given a permitted public showRSS URL or fixture bytes, parse RSS 2.0 and match
numbered releases to a unique canonical Stremio video. The decisive fixture has
three releases for one episode, two distinct hashes, and a second episode
whose video ID would be wrong if synthesized. Assert the exact returned IDs,
the retained alternatives and the unresolved cases. Run the same import twice
and compare episode and source identities.

### Scope and interfaces

- Own new files `apple-tv/Sources/Core/ShowRSSFeed.swift`,
  `apple-tv/Sources/Core/ShowRSSEpisodeMatcher.swift` and
  `apple-tv/Tests/ShowRSSFeedTests.swift`. Use inline or generated fixture
  bytes initially. Existing source selection, networking and playback code
  stay in place.
- Start with `ShowRSSFeed.parse(_ data: Data) throws -> [ShowRSSRelease]` and
  `ShowRSSEpisodeMatcher.match(_ release: ShowRSSRelease, in series: ShowRSSSeries) -> ShowRSSMatch`.
  The matcher receives a verified show mapping plus metadata video records
  containing ID, season and episode. `ShowRSSMatch` carries a matched video ID
  or a reason such as insufficient identity, unmapped episode or ambiguous
  episode. Model the dated and special hints even while leaving them unresolved.
  The batch result groups matched candidates by video ID and normalized hash
  and retains each release's feed-local identifier for provenance. For the
  first proof, supply the independently verified Lioness mapping to the live
  probe. Wire the general TVmaze lookup and its cache into public-feed setup.
- Add `ShowRSSFeed.loadPublic(_ url: URL) async throws -> [ShowRSSRelease]` for
  the opt-in probe. Use Foundation's XML parser and ephemeral URLSession.
  Bound input at 2 MiB while reading, allow 1,024 items and cap retained text
  fields. Validate HTTPS and the exact showRSS host/public feed path, preserve
  the query, deny redirects, reject DTDs and disable external entity resolution.
  Parse the `tv` namespace by URI. Prefer the enclosure magnet with link as
  fallback. Reject conflicting hashes and unsupported schemes. Bound trackers
  and magnet size consistently with the native receiver. Zero size becomes nil.
- The client owns the request and buffered bytes until completion. Parse on a
  worker off the main actor. Check cancellation while reading and before
  publication. UI, credentials, persistent cache and native buffers enter in
  later stages. No dependency addition anticipated. Pin and lock any later
  dependency explicitly.

### Execution and evidence

1. Establish fixture expectations before implementing the parser and matcher.
   Cover namespaced fields, zero size, malformed XML, rejected external
   entities, invalid/conflicting hashes, bounds and cancelled fetch.
2. Verify unique numbered matches, alias feeds, competing releases, missing
   mapping, duplicate metadata episode matches and date-only/special inputs.
   Use expected values independent of the matcher and stub networking at the
   transport boundary. Capture the initial failing seam and green receipt.
3. Use `make check`, `make apple-build` and
   `scripts/fixtures/check-simulator.sh "$SIMULATOR_DESTINATION"` with the
   pinned tools. Record the direct public-feed check separately and save only
   redacted counts and identifiers. Note platform or live failures as observed.
4. Roll back this slice by reverting its isolated change. It creates no
   persisted application state. Later feed storage uses a separate versioned
   file and is removable without affecting Core profile or library storage.
