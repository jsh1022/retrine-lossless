# Morph harness

`PlayerMorph.x` runs against a mock of `MainUI_TabBarUIImpl.CompactOverlayTransition`,
the player animator in Spotify 9.1.90 and 9.2.0.

From the repository root:

    sh harness/morph/check.sh

`compact.inc` models the compact transition's setup, stored `UIViewPropertyAnimator`, start/pause,
gesture-driven fraction, finish/reverse/continue, and Spotify-owned completion/cancellation. Production
`PlayerMorph.x` runs against real UIKit on an isolated iOS 26.5 iPhone simulator. No phone is used.

The default-off Music preference runs in separate on/off processes. In both, an interactive close is
Spotify's transition from start to finish. The harness compares the presented player/bar opacities
to a second, unhooked setup at the same accepted scroll fractions. It measures the body, live artwork
and control in window coordinates, records UIKit's continuation arguments, and hit-tests the player
or mini at completion. Cases include 99% and 100% release, same-turn reverse, re-grab and either
second decision, and stopping without finishing with the transition owner still alive.

Both interactive and automatic opens keep the bar-to-player morph. An interactive opening follower
is interrupted by a different close owner, with and without reparenting the player. Late callbacks
must leave the native close alone. Tap-close intermediate geometry, Reduce Motion, regular width,
missing card and the native 0.30-second duration are checked separately.

An alternate owner fixture lacks the `overlayView` ivar. With the switch on it must retain the original
0.30-second duration both before and after setup, the original animator and the 1.5× follower path.

The script removes its app/builds and its own simulator, also on failure.

The player-owned cover slot uses the production Encore hook, a marked 640×573 source and a square,
letterboxed native bitmap. Its crop is checked at rest, on the first native drag frame and after
cancellation; on tap close the flying artwork keeps the same crop.

Not covered: Spotify's real player/list, its snapshot glass (`BarTransition.x`), actual gesture routing,
physical 120 Hz rendering, or visual/device acceptance. The sheet is black here.
