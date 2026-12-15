#import <UIKit/UIKit.h>
#import "../harness-fail.h"
#import "../harness-wait.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Shared/Player/PlayerState.h"

extern void SGHarnessTap(UIWindow *, CGPoint);
extern void SGRHarnessSetTrack(NSString *, NSString *, BOOL);

// Unlike the static cover used for screenshots, this cell must be selectable by UIKit.
@interface PreviewTapPager : NSObject <UICollectionViewDataSource, UICollectionViewDelegate>
@property(nonatomic) NSUInteger selections;
@end

@implementation PreviewTapPager
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 1; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path {
    return [view dequeueReusableCellWithReuseIdentifier:@"cover" forIndexPath:path];
}
- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)path {
    self.selections++;
    [view deselectItemAtIndexPath:path animated:NO];
}
@end

static PreviewTapPager *pager;
UICollectionViewCell *SGHarnessSelectableCover(UICollectionView *covers, Class cellClass) {
    pager = [PreviewTapPager new];
    covers.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    ((UICollectionViewFlowLayout *)covers.collectionViewLayout).itemSize = covers.bounds.size;
    [covers registerClass:cellClass forCellWithReuseIdentifier:@"cover"];
    covers.dataSource = pager;
    covers.delegate = pager;
    [covers layoutIfNeeded];
    UICollectionViewCell *cell = [covers cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    HARNESS_CHECK(cell);
    cell.accessibilityIdentifier = @"nowplaying-contentlayer-cell-0";
    return cell;
}

static void tapPreview(UIView *preview, NSString *what, BOOL (^received)(void), dispatch_block_t settled) {
    UIWindow *window = preview.window;
    CGPoint point = [preview convertPoint:CGPointMake(CGRectGetMidX(preview.bounds), CGRectGetMidY(preview.bounds)) toView:window];
    UIView *hit = [window hitTest:point withEvent:nil];
    if (![hit isDescendantOfView:preview]) HARNESS_FAIL(@"preview touch would hit %@ instead", hit);
    SGHarnessTap(window, point);
    HarnessWhen(what, received, settled);
}

static void pendingCase(UIView *preview, UIViewController *player, NSUInteger step) {
    SGKaraokeKeepLines(SGKaraokePlayingTrack(), nil);
    HARNESS_CHECK(!SGRPlayerLyricsAvailable());
    tapPreview(preview, @"pending tap registered on the preview window", ^BOOL {
        for (UIGestureRecognizer *gesture in preview.window.gestureRecognizers)
            if ([gesture isKindOfClass:NSClassFromString(@"SGRPendingPreview")]) return YES;
        return NO;
    }, ^{
        HARNESS_CHECK(!SGRPlayerLyricsOpen() && pager.selections == 1);
        dispatch_block_t deliver = ^{
            SGKaraokeKeepLines(SGKaraokePlayingTrack(), @[]);
            [NSNotificationCenter.defaultCenter postNotificationName:SGKaraokeLinesKeptNotification object:SGKaraokePlayingTrack()];
            if (step == 3 && getenv("HARNESS_NO_ARTWORK")) {
                HARNESS_CHECK(!SGRNowPlayingArtwork(NULL, NULL) && !SGRPlayerLyricsOpen() && pager.selections == 1);
                SGRSetNowPlayingArtwork([UIImage systemImageNamed:@"music.note"], SGURIString(SGPlayerState().track.URI), SGRArtworkQualityHigh);
            }
            HARNESS_CHECK(SGRPlayerLyricsOpen() == (step == 3) && pager.selections == 1);
            if (step == 3) {
                NSLog(@"[harness] preview-pending checks: 4 of 4 right -- PASS");
                exit(0);
            }
            pendingCase(preview, player, step + 1);
        };
        if (step == 0) {
            // A touch outside the covers, without consuming it or asking the player to do anything.
            UIButton *button = [[UIButton alloc] initWithFrame:CGRectMake(20,100,50,50)];
            [player.view.window addSubview:button];
            [button addAction:[UIAction actionWithHandler:^(UIAction *action) {
                [(UIView *)action.sender removeFromSuperview];
                deliver();
            }] forControlEvents:UIControlEventTouchUpInside];
            SGHarnessTap(button.window, button.center);
        } else {
            if (step == 1) {
                SGRHarnessSetTrack(@"spotify:track:other", nil, NO);
                SGRHarnessSetTrack(@"spotify:track:harnessA", nil, NO);
            } else if (step == 2) {
                [player viewWillDisappear:NO];
                [player viewDidDisappear:NO];
                [player viewWillAppear:NO];
                [player viewDidLayoutSubviews];
            }
            deliver();
        }
    });
}

static void checkMountedPreview(UIView *preview, UIViewController *player, dispatch_block_t givePreviewBack) {
    HARNESS_CHECK(preview.layer.mask && !SGRPlayerLyricsOpen());
    tapPreview(preview, @"masked preview selected the covering cell", ^BOOL { return pager.selections > 0; }, ^{
        if (SGRPlayerLyricsOpen() || pager.selections != 1)
            HARNESS_FAIL(@"masked preview: lyrics open=%d, selections=%lu (wanted NO, 1)", SGRPlayerLyricsOpen(), (unsigned long)pager.selections);
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        UIView *cover = SGRPlayerShowingCover();
        CGFloat rounding = cover.layer.cornerRadius;
        HARNESS_CHECK(rounding > 0);
        UIView *line = nil;
        for (UIView *view in player.view.subviews)
            if ([view isKindOfClass:NSClassFromString(@"SGRLyricLineView")]) line = view;
        NSTimer *recheck = [line valueForKey:@"timer"];
        HARNESS_CHECK(recheck.valid);
        CALayer *mask = preview.layer.mask;
        CALayer *spotify = [CALayer layer];
        preview.layer.mask = spotify;
        [recheck fire];
        HARNESS_CHECK(preview.layer.mask == mask);
        recheck = [line valueForKey:@"timer"];
        [center postNotificationName:UIApplicationWillResignActiveNotification object:nil];
        givePreviewBack();
        HARNESS_CHECK(preview.layer.mask == mask && !recheck.valid && ![line valueForKey:@"timer"]);
        [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        cover.layer.cornerRadius = 0;
        [cover.superview setNeedsLayout];
        [cover.superview layoutIfNeeded];
        HARNESS_CHECK(cover.layer.cornerRadius == 0 && preview.layer.mask == mask);
        [center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        [cover.superview layoutIfNeeded];
        HARNESS_CHECK(cover.layer.cornerRadius == rounding);
        HARNESS_CHECK(preview.layer.mask == spotify && !preview.accessibilityElementsHidden && SGRPlayerLyricsAvailable());
        preview.layer.mask = nil;
        if ([NSProcessInfo.processInfo.environment[@"HARNESS_SCENARIO"] isEqual:@"preview-pending"]) {
            pendingCase(preview, player, 0);
            return;
        }
        tapPreview(preview, @"unmasked preview opened lyrics", ^BOOL { return SGRPlayerLyricsOpen(); }, ^{
            if (!SGRPlayerLyricsOpen() || pager.selections != 1)
                HARNESS_FAIL(@"visible preview: lyrics open=%d, new selections=%lu (wanted YES, 0)", SGRPlayerLyricsOpen(), (unsigned long)(pager.selections - 1));
            NSLog(@"[harness] preview-tap checks: 2 of 2 right -- PASS");
            exit(0);
        });
    });
}

void SGHarnessCheckPreviewTap(UIView *preview, UIViewController *player, dispatch_block_t givePreviewBack) {
    HarnessWhen(@"foreground preview takeover", ^BOOL {
        return UIApplication.sharedApplication.applicationState == UIApplicationStateActive && preview.layer.mask;
    }, ^{ checkMountedPreview(preview, player, givePreviewBack); });
}
