<p align="right"><a href="README.md">한국어</a> · <b>English</b></p>

<p align="center">
  <img src="docs/icon.png" width="128" alt="Retrine app icon">
</p>

<h1 align="center">Retrine</h1>

<p align="center">
  <strong>A Liquid Glass player, synced lyrics, and Metal shaders for Spotify on iOS.</strong><br>
  Build and sign your own Spotify IPA to use it without a jailbreak.
</p>

<p align="center">
  <a href="https://github.com/oneulddu/Retrine/releases"><img src="https://img.shields.io/github/v/release/oneulddu/Retrine?label=Release&amp;color=1F6FEB" alt="GitHub Release"></a>
  <img src="https://img.shields.io/badge/Spotify-9.1.90%20%7C%209.2.0%20%7C%209.2.2%20%7C%209.2.4%20%7C%209.2.6%20%7C%209.2.10-16834B" alt="Spotify 9.1.90 | 9.2.0 | 9.2.2 | 9.2.4 | 9.2.6 | 9.2.10">
  <img src="https://img.shields.io/badge/Redesign-iOS%2026%2B-4B5363" alt="Redesign · iOS 26+">
  <img src="https://img.shields.io/badge/Native-iOS%2016.1%2B-4B5363" alt="Native · iOS 16.1+">
  <a href="#supported-languages"><img src="https://img.shields.io/badge/Languages-8-526A86" alt="8 Languages"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-526A86" alt="GPL-3.0"></a>
  <a href="https://github.com/oneulddu/Retrine/issues"><img src="https://img.shields.io/github/issues/oneulddu/Retrine?label=Issues&amp;color=6E7781" alt="GitHub Issues"></a>
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#highlights">Highlights</a> ·
  <a href="#two-looks">Two looks</a> ·
  <a href="#player-and-lyrics">Player &amp; lyrics</a> ·
  <a href="#build-it-yourself">Build</a> ·
  <a href="#signing-and-bundle-id">Signing</a> ·
  <a href="#updates-and-troubleshooting">Troubleshooting</a> ·
  <a href="AGENTS.md">Developer guide</a> ·
  <a href="https://github.com/oneulddu/Retrine/issues/new/choose">Report a bug</a>
</p>

> [!NOTE]
> Retrine is an open-source Theos tweak (Objective-C + Logos) forked from [Vitrine](https://github.com/My-Name-Is-Jeff/vitrine). **Releases never include a prebuilt IPA or `.deb`.** Build transparently from your own decrypted copy of a supported Spotify IPA using GitHub Actions or a Mac/Linux machine.

## Screenshots

<table align="center">
  <tr>
    <td align="center"><a href="docs/screenshots/now-playing.webp"><img src="docs/screenshots/now-playing.webp" width="192" alt="Full-screen lyrics"></a><br><sub>Full-screen lyrics</sub></td>
    <td align="center"><a href="docs/screenshots/album.webp"><img src="docs/screenshots/album.webp" width="192" alt="Album"></a><br><sub>Album</sub></td>
    <td align="center"><a href="docs/screenshots/playlist.webp"><img src="docs/screenshots/playlist.webp" width="192" alt="Playlist"></a><br><sub>Playlist</sub></td>
  </tr>
  <tr>
    <td align="center"><a href="docs/screenshots/queue.webp"><img src="docs/screenshots/queue.webp" width="192" alt="Play queue"></a><br><sub>Play queue</sub></td>
    <td align="center"><a href="docs/screenshots/live-activity.webp"><img src="docs/screenshots/live-activity.webp" width="192" alt="Lock screen Live Activity"></a><br><sub>Lock screen Live Activity</sub></td>
    <td align="center"><a href="docs/screenshots/home.webp"><img src="docs/screenshots/home.webp" width="192" alt="Home"></a><br><sub>Home</sub></td>
  </tr>
</table>

## Highlights

| Area | What Retrine adds |
|---|---|
| **Redesigned Liquid Glass UI** | Apple Music–style glass tab bar, search bar, and mini player on iOS 26+, cleaner Home/Album/Library pages, iPad split view, and 48 alternate app icons — plus native Spotify tweaks for iOS 16.1+. |
| **Player Backgrounds & Metal Shaders** | Still, Colors, Fluid (with GPU Smooth mode), Animated artwork (Canvas & Apple Music covers), 7 audio/lyric Visualizers, Pure Black, Your Photo, and Clover-powered custom Metal/WGSL shaders. |
| **Synced Lyrics, Karaoke, Translation & PiP** | 17 lyrics sources (word- and line-synced where available, plus untimed Genius fallback), offline storage, on-device vocal reduction (Karaoke), pronunciation (Latin, Hangul, Japanese), on-device & AI translation with cultural notes, and floating Picture-in-Picture lyrics. |
| **Lock Screen & Live Activity** | Full-screen moving artwork and lyrics on iOS 26+ (6 layouts and an option to keep the original widget cover), plus iOS 17+ Lock Screen and Dynamic Island Live Activities. |
| **Custom Covers, Local Library & FLAC** | Pick alternate Apple Music animated editions or photos/videos from Photos as custom album covers, import and browse local audio files, replace Spotify streams with local FLAC/ALAC files, customize `⋯` menus, and use the **Open in Retrine** Safari extension. |
| **Audio Engine, Gestures & Haptics** | Graphic EQ, AutoEq, Convolver, reverb, crossfeed, Liveprog (EEL2), speed & pitch, unified Automix/Crossfade controls, double-tap zones, AirPods head gestures, and background-capable iOS Music Haptics. |
| **Privacy & Transparent Builds** | Listening stats stay on device and API keys stay in the iOS Keychain. Includes telemetry blocking, tracking-parameter stripping on shared links, ad/upsell hiding, optional app-local WireGuard/proxy, and experimental Pixie native downloads. |
| **8 Built-in Languages** | Full localization in English, 한국어, Español, Tiếng Việt, Русский, 简体中文, Čeština, and Українська across the UI, settings, and Safari extension. |

## Two looks

Choose a look under **Mod Settings → Redesigned UI**, then reopen Spotify. To open Mod Settings, **hold Home in the tab bar**, tap the first row in the side drawer, or scroll to the last row of Spotify’s Settings.

| | Redesigned UI | Spotify’s own look |
|---|---|---|
| Platform | iOS 26+ · Liquid Glass | iOS 16.1+ · Spotify’s native screens |
| Navigation | Glass tab bar, search field, and now playing bar, with Split Tabs | Switches to hide interface elements, glass header buttons |
| Browsing | A simpler Home, Search categories on tinted glass, and one large Library title (with optional Compact library). Album, playlist, and artist pages each keep a `⋯` button in reach for the system menu. | Choose a Home gradient, AMOLED mode, and an accent color. |
| Player | Apple Music–style lyrics, an optional Apple Music–style queue, black surfaces, and a Spotify, Apple Music, or custom accent | Keeps Spotify’s player and navigation. |

The redesign turns off native-screen tweaks. Both looks share ad and privacy controls, lyrics sources, gestures, blocklists, vibrations, speed and pitch, and Live Activity.

Search Mod Settings to jump straight to an option, or browse its six sections: **Look & navigation**, **Screens**, **Audio & playback**, **Outside Spotify & devices**, **Privacy, network & downloads**, and **Advanced & about**.

Choose from 48 **app icons** under **Appearance → App icon**. See [icons/README.md](icons/README.md) for details and icon generation notes.

<p align="center">
  <img src="icons/Retrine.png" width="56" alt="Retrine">
  <img src="icons/Retrine_Glacier.png" width="56" alt="Retrine Glacier">
  <img src="icons/Retrine_Emerald.png" width="56" alt="Retrine Emerald">
  <img src="icons/Retrine_Ember.png" width="56" alt="Retrine Ember">
  <img src="icons/Retrine_Twilight.png" width="56" alt="Retrine Twilight">
  <img src="icons/Retrine_Smoke.png" width="56" alt="Retrine Smoke">
  <img src="icons/Retrine_Crimson.png" width="56" alt="Retrine Crimson">
  <img src="icons/20th_Anniversary.png" width="56" alt="20th Anniversary">
</p>

## Player and lyrics

The redesigned player keeps artwork, lyrics, and the queue in the same view. Its lyrics page always uses Apple Music–style lyrics, with presets and a live preview to adjust text size, line spacing, blur, glow, and wave.

### Player backgrounds and Metal shaders

| Player background | What you see |
|---|---|
| **Still · Colors** | Still holds a blurred cover in place. Colors slowly moves the palette sampled from it. |
| **Fluid** | The artwork flows and comes to rest on pause. Choose the GPU-rendered Smooth style on supported devices. |
| **Animated** | Plays the song’s Spotify Canvas or the album’s Apple Music animated cover. For songs without a clip, choose cover art over Fluid, a full-screen cover, or Visualizer. |
| **Visualizer** | Hills, Bars, Nebula, and Halo respond to audio. Lyrics, Poster, and Cut follow synced lyrics. |
| **Pure Black · Your Photo** | Use a pure black surface or a photo of your own, darkened to keep lyrics readable. |
| **Metal shaders (Clover)** | Includes a default pack and compiles imported WGSL draft ZIPs, Workshop JSON packages, or Metal files on device. Player and lyrics effects offer Automatic, Battery Saver, Balanced, and Quality profiles and pause in Low Power Mode or when the device gets too hot. Choose a 6-second loop or synced lyrics on the Lock Screen. Native cards draw on demand; you can opt into the original WebKit design per file. |

### Queue, navigation, and iPad

- **Apple Music–style queue.** On iPhone, the queue uses Spotify’s layout by default. Choose **Apple Music** under **Mod Settings → Player → Queue** and restart Spotify to use shuffle, repeat, the sleep timer, and AutoMix inside the player, or drag songs by their handles to reorder them.
- **DJ queue & playback memory.** In either look, enable **DJ queue** and restart to see, reorder, or remove upcoming DJ tracks in Spotify’s queue. **Next DJ Set** skips a segment or asks the DJ for a fresh mix. **Remember Speed & Pitch** restores the last slider values when Spotify reopens.
- **Player & browsing touches.** With **Music app icons**, the redesigned player shows the current output device and can tint its button. In Search, turn on **Spotify Codes** to scan a code from the header; in Your Library, tap `+` for Create actions. On Fridays the ring around Home’s header pill takes its color from New Music Friday artwork (the banner, then the card cover, else pink and purple).
- **Recently played.** Show or hide recently played songs in the same player settings. **Clear** in the queue hides only the entries shown there and keeps your Spotify account’s listening history intact.
- **iPad layout.** At regular width, artwork and controls sit beside the lyrics or queue in both orientations. The capsule mini player places shuffle, repeat, lyrics, and queue alongside the artwork, title, and play button.

### Lyrics, karaoke, translation, and Picture in Picture

- **Multi-source synced lyrics:** Query sources sequentially or in parallel. Follow lyrics word by word when a source provides timing, switch sources for the current track from the redesigned player’s `⋯` menu, or manually search and pin entries from LRCLIB and ALSong. Includes landscape lyrics and shareable lyric cards.
- **Offline storage:** Save lyrics on device for offline reading, and import or paste your own LRC, TTML, XML, or TXT files. With Pixie enabled, lyrics can also be saved automatically for downloaded songs.
- **Pronunciation & translation:** Display offline pronunciation in Latin letters or Hangul (and Romaji or Hiragana for Japanese), with saved per-language display rules. Translate using on-device **Apple Translate**, **Apple Intelligence**, **Google Translate**, **Bing Translator**, **DeepL**, or your own API key for **Gemini**, **Claude**, or **OpenAI-compatible** services — including AI pronunciation, cultural notes, custom prompts, batch album/playlist translation, and JSON/ZIP export/import for saved translations. API keys stay in your iPhone’s Keychain.
- **Karaoke (Sing):** Lowers vocals on device with Mel-Band RoFormer, supporting up to 96 kHz Spotify output.
- **Picture in Picture (PiP):** Enable **Mod Settings → Picture in Picture** to float synced lyrics (with optional pronunciation and translation) over other apps, with portrait/landscape layout, adjustable text size, and live preview.

<details>
<summary>Supported lyrics sources (17)</summary>

Imported lyrics (LRC, TTML, XML, TXT), BiniLyrics, Open Lyrics, LyricsPlus, Musixmatch, Unison, NetEase, LRCLIB, Bugs, Genie, ALSong, PetitLyrics, Spicy Lyrics, QQ Music, KuGou, Deezer, and Genius.

</details>

### Lock screen and Live Activity

- **Full-screen lock screen artwork (iOS 26+):** Display Spotify Canvas or Apple Music animated covers, full-screen lyrics, or both together. Supports six lyric layouts (Centered, Left, Messages, Over the artwork, Poster, Vinyl), **Keep original widget cover**, and switching between moving artwork and lyrics with the widget star button.
- **Single-line lock screen lyrics:** Show the current lyric line on the lock screen on earlier iOS versions as well.
- **Live Activity (iOS 17+):** Display the current line, upcoming songs, or playback, queue, and sleep timer controls on the lock screen and in the Dynamic Island.

### Custom covers, local library, and shared features

| Feature | What you can do |
|---|---|
| **Covers & library tools** | Choose alternate Apple Music animated editions or pick photos or videos from Photos as custom album covers. Includes album notes, play counts, hiding and reordering song/album/playlist `⋯` menus, and multi-select in Liked Songs. |
| **Local music & lossless FLAC** | Import audio files from Files into Spotify’s Local Files and browse by artists, albums, or folders. Place your own FLAC or ALAC files in `Files › Spotify › Lossless` to play locally in place of Spotify’s stream when matched. |
| **Audio effects & playback** | Adjust the graphic EQ and shareable presets, AutoEq headphone corrections, Convolver (IR), reverb, crossfeed, Liveprog (EEL2 scripts), speed, and pitch. Configure Spotify’s Automix and Crossfade on one page. |
| **Gestures & vibrations** | Use player double-tap zones, AirPods head gestures, control haptics, and background-capable iOS Music Haptics. |
| **Blocking & privacy** | Skip blocked artists and songs. SponsorBlock for podcasts is off by default. Listening stats stay on device, with controls to block telemetry and strip tracking parameters from shared links. |
| **Ads & Premium state** | The **No ads** switch in the first-launch tour enables Hide ads, Hide upsells, and Spoof Premium together. Hide upsells filters in-app Premium offers; Spoof Premium enables DJ, SongDNA cards, music video options, and **Add to Queue** on album pages. |
| **Network** | Route Spotify through app-local WireGuard or a proxy after configuring and enabling it. [Coverage and limitations](#wireguard-and-proxy) |

## Supported languages

Retrine’s interface, Mod Settings, and the **Open in Retrine** Safari extension ship with full localization in 8 languages:

`English` · `한국어` · `Español` · `Tiếng Việt` · `Русский` · `简体中文` · `Čeština` · `Українська`

## Requirements

| Component | Supported versions |
|---|---|
| **Spotify** | Decrypted IPAs of **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4**, **9.2.6** (release base and primary Pixie target), and **9.2.10** (experimental compatibility). On other versions, the build inspects the IPA to fit Pixie and WireGuard automatically and stops if any check fails. Versions outside the supported list show a warning without blocking launch. |
| **Redesign & Lock Screen full-screen artwork** | **iOS 26+** |
| **Spotify’s own look** | iOS 16.1+ |
| **Live Activity** | iOS 17+ |
| **WireGuard / proxy** | A Spotify IPA that passes the build’s transport check; proxy routing requires iOS 17+ |

Retrine hooks Spotify’s internal classes, which change between releases, so versions outside the tested list may build and still break at runtime. The redesign relies on `UIGlassEffect`, introduced in iOS 26. Below iOS 26, turning on Redesigned UI requires confirming an untested warning, and if a launch hangs, the next launch automatically falls back to Spotify’s own look while keeping every other Retrine feature active.

## Build it yourself

You need a decrypted Spotify IPA of a supported version. On 9.2.6 the default output is `retrine-<version>-pixie.ipa`, ready to sign with SideStore, Feather, or any certificate signer.

Releases do not include a `.deb` either: injected by hand, the tweak alone misses the app patches required by the redesign (its glass tab bar), Live Activity, background Music Haptics, and Connect’s local discovery. Build the IPA instead.

### With GitHub Actions (no Mac needed)

1. Fork this repository and enable Actions in your fork’s **Actions** tab.
2. In your fork, open **Actions → Build IPA from your own Spotify IPA → Run workflow**.
3. Fill in the inputs below and start the run.
4. With the default destination, download **Artifacts → retrine.ipa** from the completed run and unzip it. For `filebin`, open the download link in the run summary.

| Input | Default | Description |
|---|---|---|
| Decrypted Spotify IPA URL | (required) | Direct download link to your decrypted IPA (Dropbox and Google Drive share links are supported). Masked automatically in logs. |
| Where to put the result | `artifacts` | `artifacts`, `filebin`, or `both`. With `filebin`, the run summary provides a filebin.net link deleted after a few days of inactivity. |
| Remove every app extension (PlugIns/) | Off | Removes every app extension from the IPA. See [Signing and bundle ID](#signing-and-bundle-id). |
| Include app-local WireGuard / proxy | On | See [WireGuard and proxy](#wireguard-and-proxy) for routing requirements and limits. |
| Include Pixie native downloads | On | For a Spotify build without a checked-in profile, patch sites are discovered automatically in the IPA; if any site cannot be proven, the build fails. |
| Bundle ID | `app.retrine.player` | Must match your signing App ID; extension IDs follow it. Type `com.spotify.client` to keep Spotify’s ID. |
| macOS runner | `macos-latest` | Both `macos-latest` (Apple Silicon) and `macos-26-intel` (Intel) use Xcode 26.6. If queued for over 30 seconds, the build retries the same commit on the other runner; after five switches it waits on the last runner. |

The downloaded file is validated first, so an HTML login page or a truncated download fails immediately.

## retrine-lossless custom build

This branch applies the fork’s lossless sources, playback diagnostics, one-track prefetch, wired output, 25-track history with replay, and album/playlist play count and title options to the official Retrine 1.0.4.
Clover is native: the Lock Screen exports at 960×1280, and native lyric cards change without a whole-card zoom. Available animated artwork takes priority over the static full-screen cover fallback. Full lyrics blur the Player shader background while leaving the lyrics, controls, and dedicated Lyrics shader alone.

To build on a Mac using your existing Spotify 9.2.6 IPA: `make release CLOVER=1 IPA="$HOME/Downloads/Spotify-9.2.6.ipa"`. Do not use the official Retrine prebuilt kit for this branch: it does not contain these changes.

<details>
<summary><b>Build on Mac or Linux (prebuilt kit)</b></summary>

<br>

#### Build from source on Mac

Install Theos in `~/theos` and Xcode with an iPhoneOS 26+ SDK (select it with `xcode-select`). Using an SDK in `~/theos/sdks` alone requires `PIXIE=0` and omits the Live Activity and Open in Retrine extensions.

```sh
brew install make ldid zsign libimobiledevice
uv tool install "cyan @ git+https://github.com/asdfzxcvbn/pyzule-rw"
```

- **WireGuard:** Included in default IPA builds and requires the exact Go release pinned in `WireGuard/go.mod`. Build with `WIREGUARD=0` to exclude WireGuard and drop the Go requirement.
- **Clover shaders:** Default builds include shaders adapted from [SpyGdev/Clover](https://github.com/SpyGdev/Clover/tree/c259ed9d9b3ccd7a41011f5e074bc5ec5693838c) (GPL-3.0). Source builds require Rust, Cargo, and the `aarch64-apple-ios` target. Build with `CLOVER=0` to omit Clover and the Rust dependency. Prebuilt kits include Clover.

Place the decrypted `.ipa` in `ipa/` (`Spotify-9.2.6.ipa` is picked first if present; select another with `IPA=`), then run:

```sh
make release                 # out/retrine-<version>-pixie.ipa on 9.2.6
make release PIXIE=0         # without Pixie: out/retrine-<version>.ipa
make release NO_PLUGINS=1    # remove every app extension
make install                 # build, sign with your certificate, and install on device
```

On a Mac, `make release` keeps Spotify’s `com.spotify.client` unless you set `BUNDLE_ID=<your App ID> make release` (GitHub Actions defaults to `BUNDLE_ID=app.retrine.player`).

`make install` reads `SIGN_P12`, `SIGN_PROFILE`, and `SIGN_P12_PASSWORD` from `.signing.env`; copy `.signing.env.example` and fill it in. The first build spends about a minute extracting Spotify’s flags from your IPA; `make flags` regenerates them.

#### Assemble on Linux with a prebuilt kit

On Linux, assemble without compiling by downloading `retrine-prebuilt-kit.tar.gz` and `retrine-prebuilt-kit.tar.gz.sha256` from a release into the same folder (your checked-out source must match that release tag). Requires `python3`, `unzip`, `ldid` (`bash scripts/install-ldid.sh <dir>`), and `cyan` (plus `lief` in cyan’s environment on arm64 Linux). GitHub Actions uses this same Linux assembly path first and falls back to compiling on macOS only when the kit does not match.

```sh
python3 -B scripts/prebuilt_kit.py verify-extract retrine-prebuilt-kit.tar.gz --out kit --check-inputs
make release PREBUILT=kit
```

#### Safari extension (Open in Retrine)

Enable **Open in Retrine** in **Settings > Safari > Extensions** and allow it on `open.spotify.com`, `spotify.link`, and `spotify.app.link`. Opening a direct track, album, artist, playlist, show, or episode page triggers one automatic attempt to open it in Retrine; if you stay in Safari, tap **Open in Retrine** at the bottom right. Profile (`user`), `embed`, and Jam invitation (`socialsession`) pages use the button only.

If Safari remains on `spotify.link` or `spotify.app.link`, tap the button. If the short link redirects to a direct media page before the extension runs, it behaves like any other direct media page. The extension needs its own App ID, so it is unavailable with `NO_PLUGINS=1` or if a free-account signer strips extensions.

#### Keeping the Apple Watch app (experimental)

`scripts/pipeline.sh <ipa> --no-flex --keep-watch` keeps Spotify’s Apple Watch app (**untested**). Only its arm64 slice survives decryption on an iPhone, so it requires Apple Watch Series 9, Ultra 2, or newer, plus a signer that renames the Watch app to your App ID and signs it with its own Watch-enabled profile. `make install` does not support this yet.

</details>

## Signing and bundle ID

| Bundle ID | Installation behavior |
|---|---|
| `app.retrine.player` · GitHub Actions default | Installs alongside Spotify. Login, settings, and downloads from an install using the old default stay in that app. |
| `com.spotify.client` · Mac `make release` default | Replaces Spotify if the final signing ID is `com.spotify.client`. Sign with this ID to update an existing Retrine install made with the old default. |

On a Mac, `make install` re-signs the app with the explicit App ID in your provisioning profile. A wildcard profile preserves the IPA’s bundle ID.

**Match the bundle ID to your signing certificate’s App ID.** Extension IDs follow it. If the IDs differ, the app still runs, but tapping the lock screen player will not open it. The first-launch notice shows which ID to use.

<details>
<summary>Signing tools and free Apple IDs</summary>

- In Feather, enter the App ID under **Identifier** and leave **PPQ protection** off. AltStore, SideStore, and Sideloadly configure this automatically.
- A free Apple ID signature lasts **7 days**. Check the expiration date in Mod Settings.
- Free accounts have a tight App ID limit and each extension uses its own ID, so you will usually need **Remove every app extension**. This also removes Live Activity, the Open in Retrine share action, and Spotify’s widget, Siri, and notification extensions.
- Signing `com.spotify.client` with a free Apple ID registers that ID to your Apple account. Reports of free accounts losing signing access prompted the GitHub Actions default change; the root cause remains unconfirmed.

</details>

## WireGuard and proxy

> [!WARNING]
> This is **not a leak-proof or device-wide VPN**. It routes the inspected Spotify paths through the tunnel or proxy, and blocks guarded paths when it cannot. Do not treat it as a security boundary.

- Included in the build by default, but stays off until you import a `.conf` or save a proxy, enable it, and restart Spotify.
- Not covered: background sessions, web sign-in, `AVURLAsset`, traffic before tweak initialization, local-network exemptions, and playback on other Connect devices.
- WireGuard enables its transport hooks only when the running Spotify executables match the ones inspected at build time. On versions not tested on a device, some traffic may bypass the tunnel.
- A build without WireGuard (`WIREGUARD=0`) drops all enforcement, even if it was previously enabled.

Full design, coverage, and limitations: [docs/wireguard.md](docs/wireguard.md)

## Pixie native downloads (experimental)

IPA builds include Pixie’s native download manager by default, including offline backup and automatic lyrics saving. Spotify **9.1.90**, **9.2.0**, **9.2.2**, **9.2.4**, **9.2.6**, and **9.2.10** use checked-in profiles; for any other build, patch sites are discovered in the IPA at build time, failing closed if any site cannot be proven. Exclude it with `PIXIE=0` (`--no-pixie` in the pipeline).

- **9.2.0 & 9.2.2:** Single-track downloads, persistence across restarts, and deletion were verified on device; on 9.2.2 also album downloads, offline playback, and M4A/Ogg export.
- **9.2.4 & 9.2.6:** Track downloads were verified on device, and on 9.2.6 also cold-restart persistence, offline playback, and export.
- **9.2.10 (experimental compatibility):** Limit and reservation fields moved behind pointers; the profile and runtime adapter were fitted to that. A download and offline playback in Airplane Mode were checked on a phone; cold-start offline playback and export are not yet checked.
- Long-term offline license renewal remains unverified.

Supported builds and limitations: [docs/pixie.md](docs/pixie.md)

## Updates and troubleshooting

### Updates

**Mod Settings → Mod → Updates** checks this repository’s [GitHub Releases](https://github.com/oneulddu/Retrine/releases) and displays the changelog of every newer release. When a new release ships, an update sheet appears a few seconds after Spotify opens, once per release. Betas are checked only while **Include betas** is on (enabled by default on beta builds).

Releases do not attach an IPA. To update, sync your fork (**Sync fork**) and re-run the workflow, or pull the latest source and run `make release` on your Mac.

### Quick troubleshooting

| Symptom | What to check |
|---|---|
| Tapping the lock screen player does not open Spotify | Verify that the IPA’s **Bundle ID** matches your signing certificate’s App ID. In Feather, keep **PPQ protection** off. |
| Free Apple ID hits the App ID limit | Enable **Remove every app extension** (`NO_PLUGINS=1`) when building the IPA. |
| Redesign hangs on iOS below 26 | Reopen the app — Retrine automatically falls back to Spotify’s native look while keeping all other features enabled. |
| iOS Music Haptics stops in the background | Build the full Retrine IPA instead of manually injecting a `.deb` so the required background capability is embedded. |
| Traffic is blocked after enabling WireGuard/proxy | Choose **Turn off in-app VPN** in the recovery notice and restart Spotify. |

### Bug reports and feature requests

Open an issue on [Issues](https://github.com/oneulddu/Retrine/issues/new/choose) using the **Bug report** or **Feature request** template. Your mod and Spotify versions appear under **Mod Settings → Mod**, and attaching a file from **Export settings** on the same page makes setting-specific bugs much easier to diagnose.

## For developers

- [AGENTS.md](AGENTS.md): source layers, checks, and build commands
- [docs/tweaks.md](docs/tweaks.md): source architecture and `tweak/Sources/` module map
- [CHANGELOG.md](CHANGELOG.md): full release history
- [docs/wireguard.md](docs/wireguard.md): WireGuard / proxy architecture and verification
- [docs/pixie.md](docs/pixie.md): Pixie native download targets and limitations
- [icons/README.md](icons/README.md): alternate app icon catalog and generation guide

## Credits

Retrine builds on [Vitrine](https://github.com/My-Name-Is-Jeff/vitrine), which forked Vojtěch Škopek’s [spoti.pw](https://github.com/skopevoj/spoti.pw) at 0.21.1 (commit `c790445`, 2026-09-23), the last version released under GPL-3.0.

- [cyan](https://github.com/asdfzxcvbn/pyzule-rw) handles injection, [Theos](https://theos.dev) builds the tweak, and [FLEX](https://github.com/FLEXTool/FLEX) (hopeless’s AutoFLEX build in `vendor/`) inspects view trees.
- Ad blocking, Premium state, and several alternate app icons come from [EeveeSpotify Reincarnated](https://github.com/SideloadLabs/EeveeSpotifyReincarnated).
- Pixie native downloads come from [Glongq/Vitrine-Pixie](https://github.com/Glongq/Vitrine-Pixie); see [docs/pixie.md](docs/pixie.md) for full attribution.
- The Metal shader pipeline and Lock Screen lyric cards build on [SpyGdev/Clover](https://github.com/SpyGdev/Clover/tree/c259ed9d9b3ccd7a41011f5e074bc5ec5693838c) (GPL-3.0).
- Third-party audio effect code and licenses are listed in [vendor/audio/README.md](vendor/audio/README.md), and Karaoke vocal separation uses Mel-Band RoFormer (MIT).

## License

[GPL-3.0](LICENSE). Not affiliated with Spotify.
