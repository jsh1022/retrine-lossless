# Retrine Lossless

Retrine is an Objective-C and Logos Theos tweak injected into the decrypted Spotify iOS app.

Layers under `tweak/Sources/`: Core, Headers, Diagnostics, Settings, Shared, Native, Redesigned, App.

From the repository root, run the source, localization and repository checks:

```sh
scripts/check-layers.sh
scripts/check-strings.py
scripts/check-repo-rules.py
```

Build the tweak without installing it on a device:

<<<<<<< HEAD
**The redesign is built for iOS 26.** It is Liquid Glass, which the system draws from 26 on and no older OS
can be given. `SGRedesignAvailable()` (`Core/SGUIMode.h`) says whether this OS has it. Below 26 the
redesign runs only after a warning that it is untested there (`SGKeyRedesignUntested`, stored by
`SGSetRedesignedUI` in `App/Pages.m`), and a launch with it that hangs (issue #37) is followed by one in
the native look with both switches off. All supported Spotify IPAs require iOS 16.1, the native look's
floor. Retrine supports Spotify 9.1.90, 9.2.0 and 9.2.2; 9.2.2 is the release base (`SGSpotifyMadeFor`).
Pixie admits all three; 9.2.2's profile (Eevee `8c08046`) was checked on a phone.
Spotify 9.2.4 is listed as likely working, not supported; Pixie and WireGuard are unverified on it.
Other versions get the generic install warning, not a launch block. A new version goes in one of the two lists
in `App/Onboarding/Onboarding.h` (`SGSpotifySupportedVersions`, `SGSpotifyLikelyWorksVersions`), and the warning's text
and About follow. The IPA build reads
Spotify's flag table from the IPA it builds, and again when the version changes.
=======
```sh
THEOS=/Users/oneul/theos env -u MAKELEVEL gmake -C tweak
```
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3

To list the full harness plan, or inspect which harnesses CI selects for changed paths supplied one per line on standard input:

```sh
python3 scripts/harness-plan.py plan --all
python3 scripts/harness-plan.py plan --changed-from -
```

These commands are for CI selection and inspection, not bulk local execution. When shared headers or core files fan out to many harnesses, run only the directly relevant harnesses locally (typically 1–5) and leave the broader matrix to GitHub CI. Check changed-symbol callers in other harnesses statically with `grep` instead of running or editing unrelated simulator harnesses.


<<<<<<< HEAD
## Working on it

- Simulator/GUI harness apps report failures through `harness/harness-fail.h` (log + nonzero exit), never `assert`, `abort`, `NSAssert`/`NSCAssert` or `__builtin_trap`, so failed checks do not raise crash dialogs or crash reports.

- Lossless (`Shared/Lossless/`, `SGLossless.h`; off unless `spotifyglass.lossless` is set): a local FLAC or ALAC of
  the same recording plays in place of Spotify's sound. The anchor comes from cross-correlating 3 s of Spotify's
  output with the file, never from Spotify's position reports, and discontinuities revoke the current render anchor
  (`SGSourceEvents.x`); same-track alignment may be reused only after its source contract is revalidated. Spotify still streams its own copy, so the switch lowers its quality only while the next song
  has a file. Addons and downloads live in `Shared/AudioSources/`; see `docs/retrine-lossless-migration.ko.md`. Do not take Sing's
  `SGPlayerSetStage` slot. After audio edits, run the handoff harness (`harness/lossless/handoff-build.sh`).

- Build: `make install` (signs and pushes to the phone; the phone keeps Pixie's downloads), `make quick` (a tweak-only change, in seconds), `make release` (IPA only). IPA builds include Pixie by default; `PIXIE=0` excludes it. Tweak only:
  `env -u MAKELEVEL gmake -C tweak clean package`.
  IPA builds include app-local WireGuard/proxy by default and require the exact Go release from
  `WireGuard/go.mod`, including release builds. Use `WIREGUARD=0` to exclude it; direct tweak builds
  remain Go-free by default. At runtime it stays off until a profile is imported or a proxy saved,
  explicitly enabled and the app restarted. It is not a leak-proof or device-wide VPN; see
  `docs/wireguard.md` for uncovered paths and the enforcement lost with `WIREGUARD=0`.
- Handing over an IPA: shared builds include Pixie (`make release`, `out/retrine-<version>-pixie.ipa` on 9.2.2).
  Upload it with `rclone copy <ipa> dropbox:Vitrine/` (the shared folder keeps its name, so existing links stay
  valid), confirm it with `rclone check <ipa> dropbox:Vitrine/ --one-way`, and give the `rclone link` URL with `dl=0`
  changed to `dl=1`. Then delete that IPA from `out/` (leave `out/extension/`, the extension build cache). Never
  print `rclone config` output or the config file: it holds the Dropbox tokens.
- Look at Spotify's views through recorded trees (`make session` records clean ones into
  `trees/clean/`) before hooking anything. Prove every class and selector against the tree or the binary.
- Device log: `make log` (`[spotifyglass]` lines).
- Text on the mod's own screens goes through `SGL(@"settings.<page>.<what>", @"English")` (`Core/SGLocalize.h`); add the
  Korean to `ko.lproj` and run `scripts/check-strings.py --sync` (docs/tweaks.md, Localization).
- Releases: Release Please (`.github/workflows/release.yml`). Commit as `fix:` or `perf:` (they bump
  the patch version and fill `CHANGELOG.md`; `chore:`, `refactor:` and `docs:` stay out). `feat:` bumps
  the minor version, so use it only when the user has decided on a minor release; new or removed
  features otherwise go in as `fix:`. Merging its
  release PR tags `vX.Y.Z`; nothing is attached (the Mac compile of `main` runs in the private Retrine-CI
  repository). Never edit `version.txt` by hand. The notes come out Korean, as the commits are, and the app
  shows English notes on screens in any other language (`App/About/Update.m`). After merging a release PR, add
  the same notes in English under them: a `<!-- en -->` line, then `**English**`, then the same `### ` headings
  and one line per change ending in its commit link, both in the GitHub release's body and in that version's
  section of `CHANGELOG.md` (a `docs:` commit; the What's new sheet reads the section at build time). A release
  without them reads Korean everywhere.
- Known traps: anything pushed onto Spotify's nav stack must conform to `SPTPageController`
  (`Settings/SGPage.m`). Setting `hidden` on views inside Spotify's `OverflowStackView` or its Encore
  stacks crashes, so use alpha. A `CADisplayLink` capped at 60 Hz drags the player's 120 Hz
  transitions down with it. Never observe a notification that other threads post (`NSUserDefaultsDidChangeNotification`,
  `AVAudioSessionRouteChangeNotification`) with `queue:NSOperationQueue.mainQueue`: the posting thread waits
  for main, and at launch main waits on Spotify's CoreThread, so Spotify hangs and is killed. Use `queue:nil`
  and `dispatch_async` to main. Glass takes the appearance it inherits, and outside Spotify's navigation
  stacks (the tab bar, the now playing bar, the player) that is the system's: set every pane of the
  mod's to `overrideUserInterfaceStyle = UIUserInterfaceStyleDark`, or it goes light in light mode. Present a
  controller of the mod's through `SGPresentDark` (`Core/SGGlass.h`): a sheet's glass is its presentation's, and the
  controller's own override does not reach it. ARC does not know that `init` consumes its receiver: calling
  `alloc`/`init` through a cast `objc_msgSend` over-releases when `init` returns another object, so do both on
  `void *` and hand the result to `CFBridgingRelease`. A Logos hook on an `init…` that returns another object
  returns it with `CFBridgingRetain`, or the app crashes at launch. iOS 26's scroll edge effect blurs any header
  that sits inside its own scroll view; hide that list's `topEdgeEffect` (`Redesigned/Player/PlayerScroll.x`).
=======
# Build environment
- Go is installed at /usr/local/go/bin/go (Go 1.27.4). It is not on PATH in this shell.
- Always run `export PATH="/usr/local/go/bin:$PATH"` before any build command.
- Never report "go not found" and never install Go. Use the path above.
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
