# Pixie native downloads

Retrine IPA builds include Pixie's native download manager by default and require an exact
[supported target](#supported-targets). Use `PIXIE=0` to build without it.

## Building

```sh
make release                                # primary Spotify 9.2.2
make release IPA=ipa/Spotify-9.1.90.ipa     # compatibility lane
make release IPA=ipa/Spotify-9.2.0.ipa      # compatibility lane
```

These produce `out/retrine-<version>-pixie.ipa`,
`out/retrine-<version>-pixie-spotify-9.1.90.ipa` and `out/retrine-<version>-pixie-spotify-9.2.0.ipa`, separately from the input and ordinary
Retrine output. An explicit `IPA=` overrides the Pixie primary target.
`make build` and `make install` use the same overlay (the latter also signs and installs).
The direct pipeline includes Pixie unless given `--no-pixie` or `PIXIE=0`.
`make quick` reuses the last full IPA; rebuild it with the desired setting to change variants.

## Supported targets

Packaging accepts the exact decrypted Spotify **9.2.0** (`920002054`), **9.2.2**
(`920202587`) and **9.1.90** (`919002269`) profiles. Main and SpotifyShared UUIDs are
recorded in `NativeDownloads/targets/spotify-<version>.json`.
Version, build, both UUIDs, instruction windows, import bindings and unused executable
padding are checked before the base build; requested Pixie mismatches fail closed.

**Downloads work on the supported 9.2.0 IPA.** Its profile admits the runtime
using the verified Eevee `0d9feaa` manager layout, including the eight-byte
quota-field shift. The host also routes nebula account attributes through Pixie's
conversion. Downloading, keeping a download across an app restart, and deleting
it were verified on a real device. Jailbreak packaging remains 9.1.90-only.

**Downloads also work on 9.2.2,** admitted on Eevee `8c08046`'s layout. Its manager
fields sit 0x80 further than 9.2.0's (shift 136, proven by the setter's loads), and every
patch site is beyond branch range of the header padding, so all trampolines live in the
zero padding after the last `__TEXT` section. On a real device (iOS 27.2.1) a single track
and a 16-track album downloaded, stayed across a restart, played in Spotify's offline mode,
exported as M4A and Ogg, and deleted cleanly.

The queue flags (online, sync level and the like) keep the unshifted base on every target.
They read `online=0` or invalid on the phone under 9.1.90, 9.2.0 and 9.2.2 alike. Downloads
do not depend on them, but the compatibility check behind restoring key request mode 0
(`SAPModeChangeBlockReason`) still requires `online` and `connection_allows_offlining`, so
that restore stays refused while they read this way.

All builds reject existing Pixie
payloads, partial overlays, malformed inputs and encrypted executables.
The finished Retrine IPA is checked again and overlaid after App Intents merging, before
any installation. The companion build needs Xcode's iPhoneOS SDK and `ldid`; application
entitlements are preserved and the complete ZIP is verified before atomic publication.

## In the app

Settings → Retrine reuses Pixie's existing runtime attachment for **Pixie Download Manager**
and **Send log**. Downloads stay in Spotify's offline storage; Pixie 1.4 also offers
separate, explicit audio-export actions.

Music-track context menus gain **Download**, bound to the selected track rather than
the currently playing one. The manager's **Add single-track downloads to Liked Songs**
switch defaults off and applies to subsequent individual downloads, including the
current-track action. When enabled, an accepted or already-present download also
requests an add to Liked Songs; album downloads do not. The manager's **Download
current track's album** saves that album to Your Library first when it is not there,
and sends the download only once Spotify confirms the save (within 30 seconds):
Spotify accepts a download for an album outside the library and then never starts
it. A save that fails or is not confirmed sends no download, and removing the
download later does not remove the album from the library. Canceling or removing a
download never removes a like. Library-add errors are reported separately from
download status. Menu routing and library changes still need real-device acceptance;
the host regressions check captured track identity and the verified 9.1.90 API.

## Diagnostics and privacy

Release builds enforce `SAP_ENABLE_WAV_CAPTURE=0`. Diagnostics default off; enabling them
persists across launches. Action recording also respects this switch. Reports can contain
track URIs, device identifiers and listening/download history: **inspect before sharing.**
Unstructured Eevee debug logs are excluded because their credential safety is unknown.
Existing About diagnostics remain available and are included through `SGWriteDiagnosticsFile`.

Pixie's `SAPL` uses Retrine's localization keys and Korean/English resources, following the
app's language with the same checked English fallback. `scripts/check-strings.py` also checks
Pixie's keys and placeholders. Long-term offline licence renewal remains unverified.

## Provenance and credits

`NativeDownloads/` imports the sources, tests, patch tools and assets from
[Glongq/Vitrine-Pixie](https://github.com/Glongq/Vitrine-Pixie) at exact commit
[`2632bdf9081665b9fd78e71cea2878edc6aae73c`](https://github.com/Glongq/Vitrine-Pixie/tree/2632bdf9081665b9fd78e71cea2878edc6aae73c/NativeDownloads),
under GPL-3.0 with existing notices retained. Upstream credits Pixie development/integration
to OpenAI Codex under Glongq's direction, and device testing/feedback to Glongq; earlier
work comes from Glongq/EeveeSpotifyReincarnated. Selected companion fixes are pinned to
Eevee [`0d9feaa9008e53b06382c61fffcb5cfcfceb2981`](https://github.com/Glongq/EeveeSpotifyReincarnated/tree/0d9feaa9008e53b06382c61fffcb5cfcfceb2981).
Its Vitrine host overlay patch was **not** applied.

Local adaptations add preflight/atomic build integration, entitlement preservation,
init-family ownership safety, nonblocking diagnostic notifications and diagnostics privacy guards.
Jailbreak packaging supports only the exact 9.1.90 profile (rootful and rootless);
9.2.0 DEBs are rejected. Both Pixie package formats include the root GPL license
and `NativeDownloads/vendor/M4A-NOTICES.md`. Jailbroken-device execution remains unverified.

## Checks

Focused checks on an Apple Silicon Mac (no installation):

```sh
python3 -B NativeDownloads/tests/build_guard.py ipa/Spotify-9.1.90.ipa
python3 -B NativeDownloads/tests/track_api_binary.py
python3 -B NativeDownloads/tools/test_single_track.py
python3 -B NativeDownloads/tools/test.py
SPOTIFY_TEST_IPA="$PWD/ipa/Spotify-9.1.90.ipa" python3 -B NativeDownloads/tools/test_native_restrictions.py
```

`tools/test.py` and `tools/test14.py` share one current runner, including the
exact-target admission and frozen-golden checks. These use the clean target IPAs.

### Offline lyrics

Spotify keeps lyrics for offline use in `lyrics_offline.sqlite3` in the app's Application Support folder, one row a
track in the table `lyrics_entities` (columns `track_uri` and `entity_data`). A build with this feature fills that
table with the lines of Retrine's lyrics sources, so a downloaded song shows them on Spotify's lyrics page without a
connection. Retrine's row takes the place of any row Spotify had for that track. Online, Spotify fetches lyrics from
its server; whether that fetch replaces Retrine's row has not been checked. There is no switch: it runs in every
`PIXIE=1` build whose executable took the patch below, while at least one lyrics source is on.

- `NativeDownloads/tools/patch_lyrics_offline_cache.py` changes two instructions in Spotify's lyrics loader, on the
  path it takes when offline. The loader then skips its in-memory cache and reads the SQLite row, so the lyrics page
  shows a row written while the app runs. It also treats Spotify's offline-lyrics flag as on at that one place; the
  flag itself stays as the server sends it. The patch finds the code by instruction shape and knows the shapes of
  Spotify 9.1.90 to 9.2.4. If it finds no match or more than one, it changes nothing. `NativeDownloads/tests/target_foundation.py`
  checks that the patch applies once on 9.1.90, 9.2.0 and 9.2.2. The builder,
  `NativeDownloads/tools/build_retrine_9190.py`, passes whether the patch applied into `NativeDownloads/tools/companion_build.py`,
  which writes `OfflineLyricsPatch.h` (`SAP_OFFLINE_LYRICS_PATCHED`, 1 or 0), and Pixie exports it as
  `SAPOfflineLyricsPatched`. The checked-in default in `NativeDownloads/src/Generated/OfflineLyricsPatch.h` is 0:
  Pixie then posts none of the notifications below and Retrine writes nothing.
- `NativeDownloads/src/Spotify/OfflineLyrics.m` lists the tracks of each download Spotify is asked to add or remove.
  It covers Spotify's own download controls (`NativeDownloads/src/Spotify/NativeOfflineAdapter.m`), the offline
  service calls from Spotify and from Pixie (`NativeDownloads/src/Spotify/SpotifyTransportHooks.m`), and Pixie's
  Delete in Downloaded tracks (`NativeDownloads/src/Library/OfflineLibraryDelete.m`). It posts the
  `SAPOfflineLyricsRequested` and `SAPOfflineLyricsRemoved` notifications. It reads an album's or playlist's tracks
  from Spotify, and a track's title and artist from Spotify's metadata (`SAPFetchOfflineLyricsMetadata`).
- `tweak/Sources/Shared/Pixie/OfflineLyrics.x` listens for those notifications. It asks Retrine's lyrics sources for
  one track at a time, in the order set under Lyrics sources in Mod Settings. A track no source has is logged and
  skipped; it is asked again only when the song is downloaded again.
- `tweak/Sources/Shared/Pixie/OfflineLyricsStore.swift` writes the row. It encodes the row with the Swift types
  Spotify itself uses for these rows, looked up in the app at run time, so the bytes match what Spotify reads, and
  checks that the row decodes back to the same lines. If those types are missing, the row does not decode back the
  same, or `lyrics_entities` has columns other than the two above, it writes nothing and logs why. A second table in
  `lyrics_offline.sqlite3`, `vitrine_lyrics_projection_v1`, records each row Retrine wrote and the row it replaced.
  When the download is removed, the replaced row goes back, unless Spotify has changed the row since; then Spotify's
  row stays. The store switches the file to SQLite's WAL journal mode, so Spotify's reads never wait for a write.

To check that a build has it, check that `offline_lyrics.applied` is `true` in the JSON report the build prints.
To check it on the phone, download a song and watch `make log` for `[spotifyglass] offline lyrics: <track> saved, <n> lines from
<source>`. Only songs downloaded after a build with this feature was installed get lyrics; to give an older download
lyrics, remove it and download it again. The rows carry a fixed gray background, not colors taken from the song, so
the lyrics page should show gray.

The optional UI fixtures need an already booted iPhone simulator:
`python3 NativeDownloads/tools/test_retrine_settings_ui.py` (iOS 26 or newer) and
`python3 NativeDownloads/tools/test_retrine_init.py` (Retrine root rows and init ownership).
`python3 NativeDownloads/tools/test_trace_platform.py` exercises the production notification
observers for nonblocking background posts and disabled/stale-generation delivery.
After simulator checks, run `xcrun simctl shutdown all` and
`osascript -e 'tell application "Simulator" to quit'`.
