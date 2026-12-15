#import <MediaPlayer/MediaPlayer.h>

@interface FixtureVolumeView : UIView
@property BOOL showsRouteButton;
@end
@implementation FixtureVolumeView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame]))
        [self addSubview:[[UISlider alloc] initWithFrame:CGRectMake(0, 0, 180, 24)]];
    return self;
}
- (void)setVolumeThumbImage:(UIImage *)image forState:(UIControlState)state {}
- (void)setMinimumVolumeSliderImage:(UIImage *)image forState:(UIControlState)state {}
- (void)setMaximumVolumeSliderImage:(UIImage *)image forState:(UIControlState)state {}
@end

#define MPVolumeView FixtureVolumeView
#define kPlayKey volumePlayKey
#define SGRPlayerVolumeOn dragFixtureVolumeOn
#define SGRPlayerPlaceVolume dragFixturePlaceVolume
static CFTimeInterval volumeClock = 1;
static dispatch_block_t lockDeadline;
#define CACurrentMediaTime() volumeClock
#define dispatch_after(when, queue, block) (lockDeadline = (block))
#import "PlayerVolume.m"
#undef dispatch_after
#undef CACurrentMediaTime
#undef SGRPlayerPlaceVolume
#undef SGRPlayerVolumeOn
#undef kPlayKey
#undef MPVolumeView

void SGInstallVolumeFeedback(UISlider *slider) {}
void SGRPlayerRepaintHeldVolumeBar(UISlider *slider) {}
void SGRPlayerHeldVolumeBarMoved(UISlider *slider) {}
void SGRPlayerHoldVolumeBar(UISlider *slider, BOOL held) {}
void SGRPlayerDropVolumeBar(UISlider *slider) {}
UIColor *SGRPlayerBarFillOver(UIView *view, BOOL lit, BOOL volume) { return UIColor.whiteColor; }
UIColor *SGRPlayerBarTrackOver(UIView *view) { return UIColor.grayColor; }
UIImage *SGRPlayerBarImage(UIColor *color, CGFloat height) { return nil; }
BOOL SGRPlayerLyricsFadeView(UIView *view, BOOL fits) { return NO; }
void SGRBackdropInkObserve(UIView *view, void (^changed)(void)) {}

@interface FixtureVolumePan : UIPanGestureRecognizer
@property UIGestureRecognizerState phase;
@property CGFloat x;
@end
@implementation FixtureVolumePan
- (UIGestureRecognizerState)state { return self.phase; }
- (CGPoint)locationInView:(UIView *)view { return CGPointMake(self.x, 0); }
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(100, 0); }
@end

static void dragChecks(void) {
    SGRVolumeRow *row = [[SGRVolumeRow alloc] initWithFrame:CGRectMake(0, 0, 240, 34)];
    UISlider *slider = [row shownSlider];
    HARNESS_CHECK([slider.superview isKindOfClass:FixtureVolumeView.class]);
    [(FixtureVolumeView *)slider.superview _setShowsVolumeSlider:NO];
    UIView *host = slider.superview;
    __block NSUInteger cancels = 0, ends = 0, writes = 0;
    [slider addAction:[UIAction actionWithHandler:^(UIAction *a) { cancels++; }] forControlEvents:UIControlEventTouchCancel];
    [slider addAction:[UIAction actionWithHandler:^(UIAction *a) { ends++; }] forControlEvents:UIControlEventTouchUpInside];
    __weak SGRVolumeRow *weakRow = row;
    __block BOOL loseDuringWrite = NO;
    [slider addAction:[UIAction actionWithHandler:^(UIAction *a) {
        writes++;
        if (loseDuringWrite) {
            [(UISlider *)a.sender setEnabled:NO];
            [weakRow refreshVolume];
        }
    }] forControlEvents:UIControlEventValueChanged];
    FixtureVolumePan *pan = [FixtureVolumePan new];
    [row setValue:pan forKey:@"pan"];
    for (NSString *loss in @[@"disabled", @"hidden", @"ended", @"host", @"replaced", @"final write"]) {
        slider.hidden = NO;
        slider.enabled = YES;
        [row refreshVolume];
        slider.value = 0.25;
        pan.x = 16;
        pan.phase = UIGestureRecognizerStateBegan;
        [row panned:pan];
        float last = slider.value;
        HARNESS_CHECK(last > 0.25 && writes == 1);
        UISlider *replacement = nil;
        if ([loss isEqual:@"replaced"]) {
            replacement = [[UISlider alloc] initWithFrame:slider.frame];
            [slider removeFromSuperview];
            [host addSubview:replacement];
        } else if ([loss isEqual:@"host"]) host.hidden = YES;
        else if ([loss isEqual:@"hidden"]) slider.hidden = YES;
        else if ([loss isEqual:@"final write"]) loseDuringWrite = YES;
        else slider.enabled = NO;
        if (replacement || [loss isEqual:@"disabled"] || [loss isEqual:@"hidden"]) {
            [row refreshVolume];
            HARNESS_CHECK(cancels == 1 && ends == 0 && writes == 1);
        }
        pan.x = 110;
        pan.phase = UIGestureRecognizerStateEnded;
        [row panned:pan];
        HARNESS_CHECK(ends == 0 && cancels == 1);
        HARNESS_CHECK(loseDuringWrite ? writes == 2 && slider.value > last : writes == 1 && slider.value == last);
        if (replacement) {
            HARNESS_CHECK(replacement.value == 0);
            [replacement removeFromSuperview];
            [host addSubview:slider];
        }
        loseDuringWrite = NO;
        cancels = writes = 0;
    }
    slider.enabled = YES;
    [row refreshVolume];
    HARNESS_CHECK([row gestureRecognizerShouldBegin:pan]);
    slider.hidden = YES;
    lockDeadline = nil;
    [row refreshVolume];
    HARNESS_CHECK(!host.hidden && lockDeadline);
    volumeClock += 0.5;
    lockDeadline();
    lockDeadline = nil;
    UISlider *locked = [row shownSlider];
    HARNESS_CHECK(locked && locked != slider && !locked.hidden && !locked.enabled && host.hidden);
    HARNESS_CHECK(![row gestureRecognizerShouldBegin:pan]);

    // B2-3: resigning during the CarPlay lock delay cancels only the callback; elapsed time is preserved.
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    slider.hidden = NO;
    [row refreshVolume];
    HARNESS_CHECK(!host.hidden && [row shownSlider] == slider);
    slider.hidden = YES;
    lockDeadline = nil;
    [row refreshVolume];
    HARNESS_CHECK(!host.hidden && lockDeadline);
    dispatch_block_t stale = lockDeadline;
    lockDeadline = nil;
    volumeClock += 0.1;
    [nc postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    stale();
    HARNESS_CHECK(!host.hidden && !lockDeadline);
    volumeClock += 120.0;
    [nc postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    locked = [row shownSlider];
    HARNESS_CHECK(locked && locked != slider && !locked.hidden && !locked.enabled && host.hidden && !lockDeadline);
    HARNESS_CHECK(![row gestureRecognizerShouldBegin:pan]);

    // Resuming before the delay elapses reschedules the remaining delay and ignores stale callbacks.
    slider.hidden = NO;
    [row refreshVolume];
    HARNESS_CHECK(!host.hidden && [row shownSlider] == slider);
    slider.hidden = YES;
    lockDeadline = nil;
    [row refreshVolume];
    HARNESS_CHECK(!host.hidden && lockDeadline);
    stale = lockDeadline;
    lockDeadline = nil;
    volumeClock += 0.2;
    [nc postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    volumeClock += 0.1;
    [nc postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(!host.hidden && lockDeadline);
    stale();
    HARNESS_CHECK(!host.hidden);
    volumeClock += 0.2;
    lockDeadline();
    lockDeadline = nil;
    locked = [row shownSlider];
    HARNESS_CHECK(locked && locked != slider && !locked.hidden && !locked.enabled && host.hidden);

    // If the slider returns while inactive, activation unlocks immediately even after minutes.
    slider.hidden = NO;
    [row refreshVolume];
    slider.hidden = YES;
    lockDeadline = nil;
    [row refreshVolume];
    volumeClock += 0.1;
    [nc postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    slider.hidden = NO;
    volumeClock += 60.0;
    [nc postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    HARNESS_CHECK(!host.hidden && [row shownSlider] == slider && slider.enabled);
}
