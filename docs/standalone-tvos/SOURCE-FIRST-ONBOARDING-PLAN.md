# Source-first onboarding and browsing

**Status** · Implementation plan, 8 December 2026  
**Base** · Standalone Cue TV with the cover-first Home, saved showRSS feeds, and in-app add-on management. The cover-first changes are currently in the local `codex/cover-first-home` worktree. Stack the first implementation change on those changes or start from their merge commit.

This extends [standalone browsing and recovery](IMPLEMENTATION-PLAN.md#stage-4--build-the-standalone-stremio-journey) and reuses the [showRSS matching and playback contracts](SHOWRSS-IMPLEMENTATION-PLAN.md). The [PRD](PRD.md#6-functional-requirements) continues to govern direct torrent playback, source selection, account sync, and resume.

## User flow

1. After sign-in, Cue TV waits for the account's add-on state. If there are no stream add-ons or matched showRSS feeds, it presents **Add a source** with **Add a showRSS feed**, **Set up a Stremio stream add-on**, and **Browse anyway**. Existing users with a source go straight to Home.
2. Home keeps Search easy to reach and puts saved shows in **Your shows**. On a show with known episode matches, **Episodes with sources** is the initial view. **All episodes** is one action away.
3. General search shows catalog results. Cue TV marks known source matches and lets the user check unchecked episodes. If an episode has no supported sources, the user can set one up, return to that episode, and retry with one action.
4. A source badge means a matching candidate exists. Playback still depends on the torrent peers or HTTPS endpoint and the media format. Starting playback remains an explicit user action.

## Source state and evidence

Keep setup readiness separate from per-episode availability. The installed add-on snapshot exposes the declared `stream` capability. A manifest can declare that capability even if a particular episode has no streams. A saved feed can also exist before any release has been matched.

| State | Evidence | UI |
|---|---|---|
| Setup loading or unknown | Account restoration, add-on sync, or incomplete inventory | Leave browsing usable and keep setup accessible. Wait for trustworthy data before showing a zero-source prompt. |
| Setup needed | Loaded account, complete installed inventory with no stream add-on, and no matched showRSS feed | Offer the onboarding choices. |
| Setup present | A stream-capable add-on is installed or a feed contains a resolved series with a numbered release | Use normal Home. Per-title and per-episode checks still apply. |
| Unchecked / checking | No current episode evidence, or its lookup is running | **Check sources** or **Checking sources…**. |
| Source found | Exact showRSS episode match, or a supported candidate returned for the exact Stremio video | Show a source badge and use the existing playback path on Select. |
| No supported sources | A completed, successful lookup found zero supported candidates and no exact feed match. Examine all result pages before reaching this conclusion. | Show setup and retry actions. Unsupported formats get their own explanation. |
| Unavailable or partial | Request failed, timed out, or some providers failed | Show a retryable availability error. A supported result from another provider can still be used. |

A browse result can say **In your feeds** from a resolved series ID. Reserve an episode's **Source found** badge for an exact match against ready metadata. Keep transport URLs, configured manifests, magnets, tracker parameters and credentials outside badges, navigation state, diagnostic reports and saved availability summaries.

## Phase 1 · Source setup after sign-in

**First implementation task.** Prove the route from a signed-in account with a catalog-only add-on to usable browsing or successful source setup. Before editing, reproduce the current baseline with the synthetic account fixture: Home opens, title metadata is visible, and the episode has no source. Record the observed focus and extra navigation.

- **Files.** Own `apple-tv/Sources/Standalone/StandaloneHome.swift`, `apple-tv/Sources/Standalone/AddonManagerView.swift`, and `apple-tv/UITests/AccountJourneyTests.swift`. Adjust `apple-tv/Sources/Standalone/AccountJourneyFixtureView.swift` and `scripts/fixtures/serve-account.py` only if a deterministic catalog-only profile is missing.
- **Inputs.** Use `CoreSnapshot.Model.authenticated`, `installedAddons`, `addonCount`, and settled add-on state, plus `ShowRSSSubscriptions.shows`. Compare the inventory count before concluding it is empty of stream add-ons. Reuse the current account and subscription stores.
- **Interface.** Derive a Swift presentation state such as `loading`, `needsSource`, and `ready`. Give the existing add-on manager an explicit initial tab with its existing Installed tab as the default for other callers. Route the showRSS action to the existing feed manager. Use the existing install receipt and successful feed-add callback to reevaluate readiness.
- **Lifecycle.** Keep **Browse anyway** as an in-memory dismissal for the current authenticated session. Keep **Add-ons & sources** reachable from Home. Clear the dismissal on sign-out or session replacement. Dismissing a source screen returns to the initiating control. A cancelled install, a catalog-only install, and a feed with zero matches leave setup available. Reopening setup stays safe after a failed attempt.
- **Acceptance.** On tvOS Simulator, verify the zero-source prompt, initial focus, both setup entry points, **Browse anyway**, and return focus. Add a matched feed and install a stream-capable add-on in separate runs. Each should open normal Home without another sign-in. Repeat dismissal and setup twice and check for duplicate prompts or subscriptions. Exercise an existing signed-in account, an incomplete inventory, a catalog-only install, and unmatched RSS. Preserve the existing centered signed-out screen.
- **Rollback.** Revert the presentation and manager routing. This phase changes no persistence, parser, FFI, or playback code.

## Phase 2 · Show episodes with known sources

- **Files.** Own `apple-tv/Sources/Core/ShowRSSSubscriptions.swift`, `apple-tv/Sources/Standalone/StandaloneHome.swift`, `apple-tv/Tests/ShowRSSFeedTests.swift`, and `apple-tv/UITests/ShowRSSDirectPlaybackTests.swift`. Extend the owned fixture in `scripts/fixtures/serve-addon.py` when needed.
- **Matching.** Build a per-video availability map from the existing `ShowRSSSubscriptions.sources(for:videoID:)` and `ShowRSSEpisodeMatcher` rules. Reuse the resolved series ID, unique numbered match, canonical Core video ID, and hash deduplication. Use the full saved feed collection rather than the capped Home or Continue Watching list. Leave ambiguous matches in the existing unresolved view.
- **Filtering.** Start in **Episodes with sources** when matches are known for the displayed title. Retain the indices from the original Core episode window when preparing playback. Keep **All episodes**, season selection, paging and stable focus. Evaluate each metadata window against the same feed map. Keep paging available on an empty filtered page and explain that more episodes may be on other pages. Choose an initial season containing a known release when it can be resolved without scanning remote season pages. Apply the default once per title visit and preserve a user's manual season or filter choice.
- **Updates.** Update local matches on feed add, refresh and removal. Keep the last good feed data on refresh failure and show its status through the existing manager. On the details page, restore focus by video ID after an update when that video remains visible and otherwise focus the filter or the first available episode. Keep these changes in Swift and use the existing native preparation and accounting path.
- **Acceptance.** Test an owned show with multiple seasons, two releases for one video, episodes without matches, and a matching episode beyond the first window. Verify accurate labels, paging, toggling both ways, retained focus, one-select playback of the correct file, and resume. Check feed removal, refresh failure, older saved feeds, ambiguity and no-match behavior. Revert the filter independently while keeping feed setup and playback available.

## Phase 3 · Recover from a source miss on the same episode

- **Files.** Own `apple-tv/Sources/Standalone/StandaloneHome.swift`, `apple-tv/Sources/Standalone/StandaloneModel.swift`, `apple-tv/Sources/Standalone/AddonManagerView.swift`, and `apple-tv/UITests/StandaloneJourneyTests.swift`. Change `NativeCoreService.swift` and `native/cue-core/src/sources.rs` only if fixtures show the existing snapshot cannot distinguish completed empty, partial failure, and unsupported results.
- **Navigation.** Capture the initiating Core session, title kind and ID, exact video ID, and remembered focus. Use that identity on return from source setup to relocate the episode in the latest metadata. Read a fresh revision and current index before issuing the existing `loadSources(videoIndex:expectedRevision:)` request. Keep movie playback working when there is no separate episode ID. When a matching feed has been added, use the existing native feed preparation route.
- **Outcomes.** Separate **No sources found**, **Sources unavailable**, and **Unsupported sources**. The first state gets **Add a source** and **Retry sources**. The second keeps **Retry sources** prominent. The third offers another source or setup. Preserve the selected episode when setup closes. A completed install or feed addition can refresh availability on return. Leave the user in control of starting playback after setup.
- **Lifecycle.** Cancel obsolete lookups on Back, title change, account replacement and scene transitions. Ignore late responses by session and request identity. Coalesce repeated retry while a request is running. Preserve source grouping, alternate choices, saved progress, cancellation and existing teardown semantics. Never reuse a previous result by array index alone.
- **Acceptance.** Simulate no source, a failed provider, an unsupported-only response, a supported source on a later page, and one successful provider alongside a failed provider. Add a matching feed or stream add-on from the miss screen, return to the exact episode, and start playback. Back out before completion, retry twice, change episode and sign out during a lookup. Verify focus restoration and that no stale result opens the player. Roll back the recovery flow independently of episode filtering.

## Phase 4 · Availability in general search

- **Initial scope.** Search still returns catalog results. Show **In your feeds** on an exact resolved series match. On an episode, show the current checked state when there is evidence and make **Check sources** the action when availability is unknown. A TV series can have different availability for each episode. Keep unchecked and temporarily unavailable titles visible.
- **Files and seam.** Start in `StandaloneHome.swift` and `StandaloneModel.swift`. Keep any checked availability in memory, keyed by Core session, media kind, meta ID and video ID. Invalidate add-on results after install, refresh, reauthentication or session replacement. Invalidate feed evidence on subscription changes. Keep failed results retryable. Reuse the existing revision-bound source lookup on explicit selection.
- **Decision gate.** Stop at local feed badges and explicit checks unless testing shows a need for broader availability. The current native source request changes the active details selection. Any later background check needs a separate read-only query seam, cancellation, bounded concurrency, and tests for preserving the active episode and focus. Only then consider an opt-in **With sources** search filter. Describe exactly which items were checked. Keep **All results** available.
- **Acceptance.** Verify that a catalog-only result remains discoverable, a feed badge matches the right show, and an episode badge differs from another episode when their evidence differs. Typing, scrolling and focusing results generate zero stream requests and zero peer activity. Back preserves the search query and focus. Provider failure and stale lookups leave title results intact. Revert badges independently of catalog search.

## Verification and delivery

- Land in this order as small stacked PRs with a simulator smoke test per phase. Start with Phase 1. Keep test media and account inputs synthetic. Use the existing owned torrent seeder for playback journeys and the local account fixture for sign-in and add-on setup. Run focused UI journeys on an isolated simulator to preserve the user’s existing feeds and sessions.
- From the checkout root, run `make check` for the harness and `make apple-test DESTINATION='platform=tvOS Simulator,id=<test-udid>'` for unit coverage when product code changes. Start the owned loopback seeder per the [harness instructions](../agent-harness/README.md) before the Apple unit suite. Run the existing `scripts/fixtures/check-journey.sh` with that destination and the selected journey class, and use `scripts/fixtures/check-account-journey.sh` for the account fixture. If Phase 1 adds a new account test, give it an appropriate fixture selector and keep the existing request-count assertions scoped to the journeys they measure. Use the same scripted seeder and simulator prerequisites in local and CI checks.
- Record the tested commit, commands, actual outcomes, fixture versions and any unresolved checks in the [handoff](../agent-harness/HANDOFF.md). Keep routine CI short and the broader live and playback journeys opt-in. The physical-device playback check stays pending for the later personal-release pass.
