# Add-ons and sources

Open **Add-ons & sources** on Home, or **Add sources** when a title has no streams.

- **Installed** lists names, versions and resource capabilities. **Refresh add-ons** pulls the signed-in Stremio account collection without signing out. A failed refresh retains the current collection.
- **Official / Community** browse Stremio’s public directories, search locally and page through results. Select a result to fetch its actual manifest through Core, then explicitly choose **Install add-on**.
- **Manifest URL** previews a supplied manifest before installation.
- **Configure on phone** displays a QR code for add-ons advertising web configuration. Complete configuration externally, install to the same Stremio account and refresh, or paste the configured manifest URL. Required configuration blocks installation of an unconfigured manifest.

- **showRSS** previews and manages public or personal RSS subscriptions. See [showRSS in Cue TV](SHOWRSS.md).

A catalogue supplies titles; a stream resource supplies playback choices. Installing an add-on does not guarantee that it has a source for every title. After changing add-ons from an empty source screen, Cue TV returns to the title so sources can be selected again.

## Implementation and limits

Public discovery uses Cinemeta’s `addon_catalog/all/official.json` and `addon_catalog/all/community.json` endpoints. Discovery sends no account credentials, uses an ephemeral session, rejects redirects and bounds responses to 2 MiB / 1024 entries. Only HTTPS manifest transports supported by this integration are shown; legacy transports are omitted. No new dependencies are introduced.

Core remains the owner of preview, install, account persistence and refresh. The UI snapshot exposes at most 256 installed summaries, never configured transport URLs. Add-on operation sequences prevent a prior preview from enabling installation while a new preview is loading. Account refresh is rejected during pending effects or playback. Closing the screen cancels its waiter; already admitted Core operations remain owned by the session.

There is no embedded website browser, add-on removal, or configuration editor in this increment. Community services remain independently maintained. Physical Apple TV checks remain pending.
