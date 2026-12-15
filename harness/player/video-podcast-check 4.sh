#!/bin/sh
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC=${SRC:-$(cd "$HERE/../../tweak/Sources" && pwd)}
OUT=$(mktemp -d "${TMPDIR:-/tmp}/player-video-podcast.XXXXXX")
trap 'rm -rf "$OUT"' EXIT

python3 -B - "$SRC/Redesigned/Player" "$OUT" <<'PY'
from pathlib import Path
import sys

player = Path(sys.argv[1])
out = Path(sys.argv[2])

header = (player / "Player.h").read_text()
safe = header[header.index("static inline CGRect SGRPlayerVisibleSafeArea"):header.index("#pragma mark - the lyrics")]
margins = header[header.index("#pragma mark - the player's margins and rhythm"):header.index("#pragma mark - the cover")]
(out / "vp-margins.inc").write_text(margins)
(out / "vp-safe.inc").write_text(safe)

footer = (player / "PlayerFooter.x").read_text()
f_const = footer[footer.index("static const CGFloat kRowAboveSafeArea"):footer.index('// "airplayaudio"')]
f_layout = footer[footer.index("#pragma mark - lower down"):footer.index("static void placeQueueGlyph(")]
(out / "vp-footer.inc").write_text(f_const + "\n" + f_layout)
f_hooks_start = footer.index("%group SGRFooterVideoHooks")
f_hooks_end = footer.index("%ctor", f_hooks_start)
f_hooks = footer[f_hooks_start:f_hooks_end]
(out / "vp-footer-hooks.x").write_text(f_hooks + "\n%ctor {\n    %init(SGRFooterVideoHooks);\n    Class surfaceClass = NSClassFromString(@\"SPTVideoSurfaceImpl\");\n    if (surfaceClass && class_getInstanceMethod(surfaceClass, @selector(setIsAttached:))) %init(SGRFooterVideoAttachedHook);\n}\n")

controls = (player / "PlayerControls.x").read_text()
c_ids = controls[controls.index("static NSString *const kSliderID"):controls.index("static void watchSlider(")]
c_scrub_defs = controls[controls.index("#pragma mark - scrubbing"):controls.index("#pragma mark - the bar's colors")]
c_scrub_look = controls[controls.index("static void brightenTimes("):controls.index("// Spotify writes the times")]
c_dur_start = controls.index("static UIView *ownedSliderIn(")
c_dur_end = controls.index("%end", controls.index("%hook SPTEncoreLabel")) + len("%end")
c_dur = controls[c_dur_start:c_dur_end]
(out / "vp-controls.x").write_text(
    c_ids + "\n" + c_scrub_defs + "\n" + c_scrub_look + "\n" + c_dur
    + "\nvoid vp_scrubLook(UISlider *slider, BOOL on) { scrubLook(slider, on); }\n"
    + "%ctor { %init; }\n"
)

artwork = (player / "PlayerArtwork.x").read_text()
a_cover = artwork[artwork.index("// The child of the tilt view the size of the cover."):artwork.index("BOOL SGRPlayerPagerMoving(")]
a_watch = artwork[artwork.index("@interface SGRCoverLiftWatch : NSObject"):artwork.index("void SGRPlayerCoverUnderRow(")]
a_hook_start = artwork.index("@interface SGRPlaceholderStyle : NSObject")
a_hook_end = artwork.index("%end", artwork.index("%hook _TtC35CreativeWorkCommons_CoverArtTiltKit16CoverArtTiltView")) + len("%end")
a_hook = artwork[a_hook_start:a_hook_end]
(out / "vp-artwork.x").write_text(a_cover + "\n" + a_watch + "\n" + a_hook + "\n%ctor { imageProxyClass = NSClassFromString(@\"VPFakeImageProxy\"); sg_tilts = [NSHashTable weakObjectsHashTable]; sg_placeholderTilts = [NSHashTable weakObjectsHashTable]; sg_covers = [NSMapTable weakToWeakObjectsMapTable]; %init; }\n")
PY

LOGOS="${THEOS:-$HOME/theos}/bin/logos.pl"
"$LOGOS" -c generator=internal "$OUT/vp-footer-hooks.x" > "$OUT/vp-footer-hooks.m"
{
    printf '#import "vp-controls-preamble.h"\n'
    "$LOGOS" -c generator=internal "$OUT/vp-controls.x"
} > "$OUT/vp-controls.m"
{
    printf '#import "vp-artwork-preamble.h"\n'
    "$LOGOS" -c generator=internal "$OUT/vp-artwork.x"
} > "$OUT/vp-artwork.m"

cat > "$OUT/vp-controls-preamble.h" <<'HDR'
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "vp-margins.inc"
@interface SGRBarRail : UIView
@property (nonatomic, weak) UIView *host;
@end
extern NSUInteger vp_barRailCreatedCount;
extern NSUInteger vp_silenceTrackCount;
extern NSUInteger vp_railInvalidatedCount;
extern BOOL vp_reduceMotion;
extern BOOL vp_deferLayout;
extern NSUInteger vp_animateCount;
extern UIView *vp_lastDeferredView;
extern char kBarKey;
static char kDurationHostKey, kSliderKey, kChapterSliderKey, kMountedRailKey, kTakeKey, kRemainingKey, kTakeTimeKey, kRemainingTimeKey, kSegmentTitleKey;
UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey);
static inline BOOL deferLayout(UIView *host) {
    if (!vp_deferLayout) return NO;
    vp_lastDeferredView = host;
    return YES;
}
static inline BOOL SGRReduceMotion(void) { return vp_reduceMotion; }
static inline void SGRTimeLabelLit(UILabel *label, BOOL on) {}
static inline UIColor *SGRPrimary(void) { return UIColor.whiteColor; }
static const NSTimeInterval SGRCrossfade = 0.2;
static const int SGRMotionPress = 0;
static inline void setHeldBar(UISlider *slider, BOOL on, BOOL volume) {}
static inline void SGRAnimateLayout(UIView *view, dispatch_block_t block, void (^done)(BOOL)) { if (block) block(); if (done) done(YES); }
static inline void SGRAnimate(int kind, dispatch_block_t block, void (^done)(BOOL)) { vp_animateCount++; if (block) block(); if (done) done(YES); }
static inline void bindSliderModel(UISlider *slider, SGRBarRail *rail) {}
static inline void SGRPlayerInsertRestingRail(UISlider *slider, SGRBarRail *rail) { [slider addSubview:rail]; }
static inline void silenceConfiguredTrack(UISlider *slider, BOOL min) { vp_silenceTrackCount++; }
static inline void SGRBackdropInkObserve(UIView *view, dispatch_block_t block) {}
static inline void colorBar(UISlider *slider) {}
static inline void invalidateColor(UISlider *slider) {}
static inline void invalidateRailMount(SGRBarRail *rail) { if (rail) vp_railInvalidatedCount++; }
static inline void placeRestingRail(UISlider *slider, SGRBarRail *rail) {}
static inline void watchSlider(UIView *host) {}
static inline UILabel *monospaced(UIView *host, NSString *identifier, const void *key) { return nil; }
static inline void keepScrubLook(UIView *host) {}
static inline void placeBadge(UIView *host) {}
#define SGLog(...) ((void)0)
@interface UIView (VPLayoutWindow)
- (UIWindow *)vpLayoutWindow;
@end
#define window vpLayoutWindow
HDR

cat > "$OUT/vp-artwork-preamble.h" <<'HDR'
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "vp-margins.inc"
static const CGFloat kCoverMinWidth = 200;
static const CGFloat kCoverTopUnderSafeArea = 33;
static const CGFloat SGRGrid = 8;
static const CGFloat SGRRadiusArtwork = 12;
static char kPlateKey, kStripFillKey, kCDKey, kPageGeometry;
static __weak UIView *sg_reservedTilt;
static CGFloat sg_reservedSide;
static __weak UIView *sg_emptyStripHost;
static NSHashTable<UIView *> *sg_tilts;
static NSHashTable<UIView *> *sg_deferredTilts;
static NSMapTable<UIView *, UIView *> *sg_covers;
static BOOL sg_cdEnabled = NO;
static BOOL sg_coverKeptHidden = NO;
static __weak UIView *sg_morphPager;
static __weak UIImageView *settledHost;
@interface SGRShadowPlate : UIView @end
@interface SGRPlayerCoverCDView : UIView
- (void)placeBehindSleeve:(UIView *)sleeve inSlot:(CGRect)slot;
@end
@interface SGRPageGeometry : NSObject
@property (nonatomic, weak) UIView *cover;
@property (nonatomic) CGRect localRect;
@end
@interface SGRArtworkLease : NSObject
@property (nonatomic, weak) UIView *originalCover;
@property (nonatomic, weak) UICollectionView *pager;
@end
static SGRArtworkLease *sg_lease;
static inline BOOL coverActive(void) { return YES; }
BOOL SGRPlayerTwoColumns(void);
static inline SGRPlayerCoverCDView *cdIn(UIView *tilt) { return objc_getAssociatedObject(tilt, &kCDKey); }
BOOL SGClassNamed(Class cls, NSString *fragment);
NSArray<CALayer *> *SGRPlayerPreviewLayers(UIView *column, BOOL *showing);
static inline void watchInsets(UIWindow *window) {}
static inline void watchHold(UIView *tilt) {}
static inline UIView *coverPagerOf(UIView *tilt) { return nil; }
static inline UIView *showingTilt(void) { return nil; }
static inline UIImageView *nativeHostIn(UIView *tilt) { return nil; }
static inline void SGRPlayerRefreshCoverSlot(UIView *cover, UIView *removing) {}
static inline void SGAlbumCoverBindHost(UIImageView *host, id a, id b) {}
static inline void bindPlayerHost(void) {}
static inline void SGRPlayerMixStageLostCover(void) {}
static inline void setNativeAlpha(UIView *view, CGFloat alpha) {}
static inline void followPrint(SGRPlayerCoverCDView *cd, UIImageView *native) {}
static inline void SGRPlayerMotionCoverLaidOut(void) {}
static inline SGRShadowPlate *SGRShadowPlateIn(UIView *host, const void *key) {
    SGRShadowPlate *plate = objc_getAssociatedObject(host, key);
    if (!plate) {
        plate = [SGRShadowPlate new];
        [host insertSubview:plate atIndex:0];
        objc_setAssociatedObject(host, key, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return plate;
}
static inline CGFloat SGRPlayerCoverScale(void) { return 1.0; }
static inline void applyCoverAppearance(UIView *tilt, CGFloat scale) {}
static inline void scaleCover(UIView *tilt, CGFloat scale) {}
static inline void concealMorphTilt(UIView *tilt) {}
static inline void conceal(SGRArtworkLease *lease, UIView *view) {}
static inline void placeLease(SGRArtworkLease *lease, id cell, SGRPageGeometry *geometry) {}
static inline void SGRPlayerMixCoverLaidOut(void) {}
#define SGLog(...) ((void)0)
BOOL vp_testCoverCellIsNil(UIView *tilt);
@interface UIView (VPLayoutWindow)
- (UIWindow *)vpLayoutWindow;
@end
#define window vpLayoutWindow
HDR

# Expose coverCellOf check for the regression test to verify coverCellOf was NOT broadened.
cat >> "$OUT/vp-artwork.m" <<'EOF'
BOOL vp_testCoverCellIsNil(UIView *tilt) { return coverCellOf(tilt) == nil; }
EOF

SDK=$(xcrun --sdk macosx --show-sdk-path)
xcrun clang -target "$(uname -m)-apple-ios17.0-macabi" -fobjc-arc -isysroot "$SDK" \
    -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$OUT" -I"$SRC" \
    "$HERE/video-podcast-check.m" "$OUT/vp-controls.m" "$OUT/vp-artwork.m" "$SRC/Core/SGViewTree.m" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework CoreGraphics -o "$OUT/check"
"$OUT/check"
