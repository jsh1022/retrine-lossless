// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
// UIKit owns the live surfaces. The same renderer, without a view or display link, writes the
// Lock Screen movie in SGShaderPortClip.m. All view and library access stays on main.
#import "SGPortHost.h"
#import "SGPortPerformance.h"
#import <CoreMotion/CoreMotion.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/KaraokeTiming.h"
#import "Shared/Player/PlayerState.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

SGPortFrame SGPortSnapshot(CGSize size, CGFloat scale) {
    SPTPlayerState *state = SGPlayerState();
    NSString *uri = SGURIString(state.track.URI);
    SGPortFrame frame = {
        .size = size, .scale = scale, .position = state.position, .duration = state.duration,
        .playing = state.isPlaying && !state.isPaused, .rate = state.playbackSpeed,
        .reduceMotion = UIAccessibilityIsReduceMotionEnabled(), .focusLine = -1,
        .isTablet = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad,
        .trackSeed = (uri.hash & 0xffffff) / 16777216.f,
    };
    return frame;
}

SGShaderPortFeed *SGShaderPortCurrentFeed(void) {
    static SGShaderPortFeed *feed;
    if (!feed) feed = [SGShaderPortFeed new];
    return feed;
}

static dispatch_queue_t preparationQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("retrine.shader.prepare",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    });
    return queue;
}

@interface SGShaderPortView : UIView <UIGestureRecognizerDelegate, SGPlayerStateObserver>
@property (nonatomic) BOOL replacesCover;
@property (nonatomic, readonly) SGPortShader *shader;
- (instancetype)initWithShader:(SGPortShader *)shader;
- (void)stop;
- (void)updateMotion;
- (void)syncLyricsBlur;
- (void)requestFrame;
@end

@interface SGPortLyricsMask : UIView
@end
@implementation SGPortLyricsMask
+ (Class)layerClass { return CAGradientLayer.class; }
@end

@interface SGPortControlsStage : NSObject
@property (nonatomic, weak) UIView *player;
@property (nonatomic) CGRect frame;
@property (nonatomic, copy) NSArray<NSNumber *> *locations;
@end
@implementation SGPortControlsStage
@end

static char kViewKey, kSpotKey, kTopKey, kControlsStageKey;
static NSHashTable<UIView *> *hosts;
NSNotificationName const SGShaderPortMotionChanged = @"SGShaderPortMotionChanged";

// Main-thread only. A selection does not take over until its lyrics view can render.
static NSHashTable<UIView *> *activeLyrics;

static void refreshPlayers(void) {
    for (UIView *host in hosts.allObjects) {
        SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
        if (view.shader.spot == SGShaderPortSpotPlayer) [view updateMotion];
    }
}

static BOOL shaderVisible(UIView *view) {
    for (UIView *host = view; host; host = host.superview) {
        if (host.hidden || host.alpha < .01) return NO;
    }
    return YES;
}

static BOOL lyricsCoverPlayer(UIWindow *window) {
    for (UIView *lyrics in activeLyrics) {
        UIWindow *other = lyrics.window;
        if (!other || !shaderVisible(lyrics)) continue;
        if (other == window || (other.windowScene && other.windowScene == window.windowScene &&
                                other.windowLevel > window.windowLevel)) return YES;
    }
    return NO;
}

@implementation SGShaderPortView {
    NSProgress *_preparation, *_edrJob;
    SGPortRenderer *_renderer;
    CADisplayLink *_link;
    CFTimeInterval _started, _lastFrame, _frozenAt;
    float _stillPosition;
    SGPerformanceLimits _limits;
    float _frameRate;
    uint32_t _index;
    uint64_t _analysis;
    float _levels[3];
    float _spectrum[128], _wave[256], _pulse, _average, _bpm, _motion;
    NSUInteger _beats;
    CFTimeInterval _beatAt, _trackAt, _sampleAt;
    UITapGestureRecognizer *_tap;
    CGPoint _tapUV;
    CFTimeInterval _tapAt;
    NSUInteger _tapCount, _tapStreak, _newTaps;
    NSString *_track;
    CMMotionManager *_tilt;
    AVPlayerItemVideoOutput *_output;
    __weak AVPlayerItem *_item;
    CVMetalTextureCacheRef _cache;
    CVMetalTextureRef _video;
    __weak id<SGPortLyricsHost> _page;
    __weak UIView *_canvas;
    CAMetalLayer *_backdrop;
    BOOL _hdr, _extended, _edrUnavailable;
    BOOL _noDrawable, _reading;
    UIVisualEffectView *_lyricsBlur;
    BOOL _ownsField, _inactive, _sceneInactive, _stillQueued, _needsStill, _waitingForPermit;
    BOOL _suppressed;
    NSUInteger _attempt;
    SGKaraokeLine *_line;
    NSArray<SGKaraokeLine *> *_lyricSource;
    NSInteger _lyricFocus;
    CFTimeInterval _askLyricsAt;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithShader:(SGPortShader *)shader {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _shader = shader;
    _hdr = [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortHDR];
    self.userInteractionEnabled = NO;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                             UIApplicationDidEnterBackgroundNotification, UIApplicationDidReceiveMemoryWarningNotification,
                             NSProcessInfoPowerStateDidChangeNotification,
                             NSProcessInfoThermalStateDidChangeNotification, SGPerformanceChanged, UIScreenBrightnessDidChangeNotification,
                             UIAccessibilityReduceMotionStatusDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                             UISceneDidActivateNotification, UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
                             UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeHiddenNotification,
                             SGRPlayerVisibilityDidChangeNotification, SGShaderPortPaletteReadyNotification,
                             SGKaraokeLinesKeptNotification, SGShaderPortDidChangeNotification])
        [center addObserver:self selector:@selector(stateChanged:) name:name object:nil];

    return self;
}

- (void)prepareRenderer {
    if (_preparation) return;
    self.hidden = YES;
    _track = SGURIString(SGPlayerState().track.URI);
    SGPortShader *shader = _shader;
    NSProgress *job = _preparation = [NSProgress discreteProgressWithTotalUnitCount:1];
    __weak SGShaderPortView *weak = self;
    dispatch_async(preparationQueue(), ^{
        if (job.cancelled) return;
        SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader job:job];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGShaderPortView *view = weak;
            if (!view || job != view->_preparation) return;
            if (![view eligible]) { [view stop]; return; }
            [view compiled:renderer];
        });
    });
}

- (void)fail:(SGPortFailure)failure message:(NSString *)message {
    message = message ?: SGL(@"clover.metal.render", @"Metal failed to render this shader.");
    SGLog(@"shader port: %@ failed: %@", _shader.identifier, message);
    if (failure == SGPortFailureRetryable) {
        _suppressed = YES;
        [self stop];
        _renderer = nil;
        _tilt = nil;
        _line = nil;
        _trackAt = 0;
        _index = 0;
        return;
    }
    _shader.problem = message;
    for (UIView *host in hosts.allObjects) {
        SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
        if (view.shader != _shader) continue;
        [view stop];
        [view removeFromSuperview];
        [host setNeedsLayout];
    }
}

- (void)compiled:(SGPortRenderer *)renderer {
    _preparation = nil;
    if (_shader.problem) return;
    if (renderer.problem || !renderer) {
        [self fail:renderer ? renderer.failure : SGPortFailureRetryable message:renderer.problem];
        return;
    }
    _renderer = renderer;
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    metal.device = renderer.device;
    metal.pixelFormat = MTLPixelFormatBGRA8Unorm;
    metal.framebufferOnly = !renderer.feedback;
    metal.opaque = NO;
    _started = CACurrentMediaTime();
    _frozenAt = 0;
    NSArray *uses = _shader.manifest[@"uses"];
    if ([uses isKindOfClass:NSArray.class] && [uses containsObject:@"tilt"]) {
        _tilt = [CMMotionManager new];
    }
    [self applyProfile];
    [self requestFrame];
}

- (void)applyProfile {
    if (!_renderer) return;
    SGPerformanceMode mode = SGSelectedMode();
    _limits = SGLimits(mode == SGAutomatic ? SGDeviceMode(_renderer.device) : mode, NSProcessInfo.processInfo.thermalState);
    _renderer.backgroundScale = MIN(_shader.backgroundScale ?: 1, _limits.scale);
    _needsStill = YES;
    [self setNeedsLayout];
}

- (void)invalidateAttempt {
    _attempt++;
    SGPortCancelPreparation(_preparation);
    _preparation = nil;
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *uri = SGURIString(state.track.URI);
    BOOL changed = uri != _track && ![_track isEqual:uri];
    if (_suppressed) {
        if (!uri.length || !changed) return;
        _suppressed = NO;
    }
    if (changed) [self invalidateAttempt];
    if (_link && _index && !_shader.linePass && _shader.spot != SGShaderPortSpotTabBar &&
        (!state.isPlaying || state.isPaused) && [_track isEqual:uri]) {
        // Detaching video inputs must not repaint the last drawable with the static cover.
        _stillPosition = state.position;
        _needsStill = NO;
        [self freeze];
        return;
    }
    [self requestFrame];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (_link || self.hidden || (state.isPlaying && !state.isPaused)) return;
    if ((float)state.position != _stillPosition) [self requestFrame];
}

- (void)requestFrame {
    _needsStill = YES;
    [self updateMotion];
}

- (void)stateChanged:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self stateChanged:note]; });
        return;
    }
    NSString *name = note.name;
    if ([name isEqual:UIApplicationDidReceiveMemoryWarningNotification]) {
        [_renderer purgeLiveTextures];
        return;
    }
    if ([name isEqual:UIApplicationWillResignActiveNotification] || [name isEqual:UIApplicationDidEnterBackgroundNotification]) _inactive = YES;
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) {
        if (_inactive) _suppressed = NO;
        _inactive = NO;
    }
    if ([name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification] ||
        [name isEqual:UISceneDidActivateNotification]) {
        if (note.object != self.window.windowScene) return;
        if (_sceneInactive && [name isEqual:UISceneDidActivateNotification]) _suppressed = NO;
        _sceneInactive = ![name isEqual:UISceneDidActivateNotification];
    }
    if ([name isEqual:SGShaderPortDidChangeNotification] && note.object && ![note.object isEqual:@(_shader.spot)]) return;
    if ([name isEqual:SGShaderPortPaletteReadyNotification] && (_shader.builtInPrism || _renderer.wantsClip)) return;
    if ([name isEqual:SGKaraokeLinesKeptNotification] && !_renderer.wantsLyrics && _shader.spot != SGShaderPortSpotLyrics) return;
    if ([name isEqual:SGShaderPortDidChangeNotification])
        _hdr = [NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortHDR];
    if ([name isEqual:SGPerformanceChanged] || [name isEqual:NSProcessInfoThermalStateDidChangeNotification] ||
        [name isEqual:UIApplicationDidBecomeActiveNotification]) [self applyProfile];
    if (!_hdr && ([name isEqual:UIScreenBrightnessDidChangeNotification] ||
        ([name isEqual:UIAccessibilityReduceTransparencyStatusDidChangeNotification] && _shader.spot != SGShaderPortSpotTabBar))) return;
    if ([name isEqual:SGShaderPortDidChangeNotification] || [name isEqual:SGShaderPortPaletteReadyNotification] ||
        [name isEqual:SGKaraokeLinesKeptNotification]) _needsStill = YES;
    [self updateMotion];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

- (void)recordTap:(UITapGestureRecognizer *)gesture {
    CGPoint p = [gesture locationInView:self];
    if (!_reading || !CGRectContainsPoint(self.bounds,p)) return;
    CFTimeInterval now = CACurrentMediaTime();
    _tapStreak = now-_tapAt < .35 ? _tapStreak+1 : 1;
    _tapAt = now;
    _tapUV = CGPointMake(p.x/self.bounds.size.width,1-p.y/self.bounds.size.height);
    _tapCount++;
    _newTaps++;
}

- (void)stopInputs {
    if (_reading && _renderer.wantsAudio) SGRNeedSpectrumReader(NO);
    _reading = NO;
    [_tap.view removeGestureRecognizer:_tap];
    _tap = nil;
    [_tilt stopDeviceMotionUpdates];
    [self detachVideo];
}

- (void)startInputs {
    _reading = YES;
    if (_renderer.wantsAudio) SGRNeedSpectrumReader(YES);
    if (_shader.spot == SGShaderPortSpotPlayer &&
        [_shader.manifest[@"uses"] isKindOfClass:NSArray.class] && [_shader.manifest[@"uses"] containsObject:@"touch"]) {
        _tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(recordTap:)];
        _tap.delegate = self;
        _tap.cancelsTouchesInView = NO;
        _tap.delaysTouchesEnded = NO;
        [self.window addGestureRecognizer:_tap];
    }
    if (_tilt.deviceMotionAvailable && !UIAccessibilityIsReduceMotionEnabled()) [_tilt startDeviceMotionUpdates];
}

- (void)freeze {
    if (_started && !_frozenAt) _frozenAt = CACurrentMediaTime();
    if (_reading) [self stopInputs];
    [_link invalidate];
#if SG_DRIVER
    if (_link) SGLog(@"shader port: %@ display link invalidated at frame %u", _shader.identifier, _index);
#endif
    _link = nil;
}

- (void)syncLyricsBlur {
    BOOL blur = !self.hidden && _shader.spot == SGShaderPortSpotPlayer &&
        SGRShaderHostLyricsOpen(self.superview) && !lyricsCoverPlayer(self.window);
    if (blur && !_lyricsBlur) {
        _lyricsBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        _lyricsBlur.frame = self.bounds;
        _lyricsBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _lyricsBlur.userInteractionEnabled = NO;
        _lyricsBlur.accessibilityElementsHidden = YES;
        [self addSubview:_lyricsBlur];
    } else if (!blur && _lyricsBlur) {
        [_lyricsBlur removeFromSuperview];
        _lyricsBlur = nil;
    }
}

- (void)stop {
    [self invalidateAttempt];
    [self freeze];
    [self setExtended:NO];
    _waitingForPermit = NO;
    self.replacesCover = NO;
    [self setOwnedField:nil];
    self.hidden = YES;
    [self syncLyricsBlur];
    if ([activeLyrics containsObject:self]) {
        [activeLyrics removeObject:self];
        refreshPlayers();
    }
    [_backdrop removeFromSuperlayer];
    _backdrop = nil;
    [_renderer purgeLiveTextures];
    _canvas = nil;
    [_page sg_restoreWords];
    _page = nil;
    _renderer.lines = nil;
}

- (void)setReplacesCover:(BOOL)active {
    if (_replacesCover == active) return;
    _replacesCover = active;
    SGPortCoverChanged(self.superview);
    [self.superview setNeedsLayout];
    [self.superview.superview setNeedsLayout];
}

- (void)setOwnedField:(UIView *)field {
    UIView *old = _ownsField ? (_shader.backgroundPass ? _canvas : self.superview) : nil;
    if (_ownsField == (field != nil)) return;
    _ownsField = field != nil;
    SGPortOwnField(self, field);
    if (_shader.spot != SGShaderPortSpotTabBar)
        [NSNotificationCenter.defaultCenter postNotificationName:SGShaderPortMotionChanged object:field ?: old];
}

- (SGShaderPortCoverage)coverageOf:(UIView *)field {
    if (!_ownsField || (_shader.backgroundPass ? _canvas : self.superview) != field) return SGShaderPortUncovered;
    if (_renderer.wantsClip) return SGShaderPortVideo;
    return _replacesCover ? SGShaderPortFieldAndCover : SGShaderPortFieldOnly;
}

- (BOOL)eligible {
    UIWindow *window = self.window;
    if (_shader.spot == SGShaderPortSpotTabBar &&
        (UIAccessibilityIsReduceMotionEnabled() || UIAccessibilityIsReduceTransparencyEnabled())) return NO;
    return !_shader.problem && window && !CGRectIsEmpty(self.bounds) &&
        !_inactive && !_sceneInactive && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive) &&
        !SGCloverPaused() && shaderVisible(self.superview) &&
        CGRectIntersectsRect(self.bounds, [self convertRect:window.bounds fromView:window]) &&
        SGRShaderHostVisible(self.superview, _shader.spot) && (_shader.spot != SGShaderPortSpotPlayer || !lyricsCoverPlayer(window));
}

static void configureOutput(CAMetalLayer *layer, BOOL extended) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(extended ? kCGColorSpaceExtendedLinearSRGB : kCGColorSpaceSRGB);
    layer.pixelFormat = extended ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;
    layer.colorspace = space;
    layer.wantsExtendedDynamicRangeContent = extended;
    CGColorSpaceRelease(space);
}

- (void)setExtended:(BOOL)extended {
    if (!extended && _edrJob) {
        SGPortCancelPreparation(_edrJob);
        _edrJob = nil;
    }
    if (!extended && _renderer.edr) [_renderer releaseEDR];
    if (extended == _extended) return;
    if (extended && !_renderer.edr) {
        if (_edrJob) return;
        NSProgress *job = _edrJob = [NSProgress discreteProgressWithTotalUnitCount:1];
        id<MTLDevice> device = _renderer.device;
        __weak SGShaderPortView *weak = self;
        dispatch_async(preparationQueue(), ^{
            id<MTLRenderPipelineState> pipeline = [SGPortRenderer prepareEDRForDevice:device job:job];
            dispatch_async(dispatch_get_main_queue(), ^{
                SGShaderPortView *view = weak;
                if (!view || job != view->_edrJob) return;
                if (![view eligible]) { [view stop]; return; }
                view->_edrJob = nil;
                view->_edrUnavailable = !pipeline;
                view->_renderer.edr = pipeline;
                [view requestFrame];
            });
        });
        return;
    }
    configureOutput((CAMetalLayer *)self.layer, extended);
    if (_backdrop) configureOutput(_backdrop, extended);
    _extended = extended;
}

- (void)updateHeadroom {
    UIScreen *screen = self.window.screen;
    BOOL safe = _hdr && !_edrUnavailable && !UIAccessibilityIsReduceTransparencyEnabled() &&
        NSProcessInfo.processInfo.thermalState < NSProcessInfoThermalStateSerious;
    // Current headroom can stay at one until the first EDR layer opts in.
    CGFloat capacity = safe ? screen.potentialEDRHeadroom : 1;
    [self setExtended:capacity > 1];
    if (_extended) _renderer.headroom = MIN(capacity, MAX(1, screen.currentEDRHeadroom));
}

- (void)updateMotion {
    if (_suppressed) return;
    if (![self eligible]) {
        if (!_renderer && !_preparation && !self.hidden && !CGRectIsEmpty(self.bounds)) SGPortSkipPreparation();
        [self stop];
        return;
    }
    if (!_renderer) { [self prepareRenderer]; return; }
    if (_hdr || _extended || _edrJob) {
        float previous = _renderer.headroom;
        [self updateHeadroom];
        if (_renderer.headroom != previous) _needsStill = YES;
    }
    if (self.hidden || _link) _needsStill = YES;
    self.hidden = NO;
    [self syncLyricsBlur];
    SPTPlayerState *state = SGPlayerState();
    if (_shader.spot != SGShaderPortSpotTabBar && (!state.isPlaying || state.isPaused)) {
        [self freeze];
        if (_needsStill && !_stillQueued) {
            _stillQueued = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                self->_stillQueued = NO;
                if (!self->_link && !self.hidden) {
                    self->_needsStill = NO;
                    [self step:nil];
                }
            });
        }
        return;
    }
    float rate = MIN(self.window.screen.maximumFramesPerSecond, MIN(_limits.fps, _shader.fps ?: 60));
    if (_link && _frameRate == rate) return;
    BOOL fresh = !_link;
    if (fresh) {
        _lastFrame = CACurrentMediaTime();
        if (_frozenAt) _started += _lastFrame - _frozenAt;
        _frozenAt = 0;
        _waitingForPermit = NO;
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    }
    _frameRate = rate;
    _link.preferredFrameRateRange = CAFrameRateRangeMake(MIN(rate, 15), rate, rate);
    _tilt.deviceMotionUpdateInterval = 1. / MIN(_limits.motionHz, rate);
    if (fresh) {
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        [self startInputs];
    }
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    _sceneInactive = NO;
    if (_shader.backgroundPass && self.window) [self.superview setNeedsLayout];
    [self setNeedsLayout];
    [self updateMotion];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    CGFloat factor = _shader.scale ?: 1;
    if (_shader.spot == SGShaderPortSpotPlayer && _renderer) factor = MIN(factor, _limits.scale);
    CGFloat scale = (self.window.screen.scale ?: self.contentScaleFactor) * factor;
    if (metal.contentsScale != scale) {
        metal.contentsScale = scale;
        _needsStill = YES;
    }
    CGSize size = self.bounds.size;
    CGSize pixels = CGSizeMake(MAX(1, round(size.width * scale)), MAX(1, round(size.height * scale)));
    if (!CGSizeEqualToSize(metal.drawableSize, pixels)) {
        metal.drawableSize = pixels;
        _needsStill = YES;
    }
    [self updateMotion];
}

- (void)detachVideo {
    if (_output && [_item.outputs containsObject:_output]) [_item removeOutput:_output];
    _output = nil;
    _item = nil;
    _renderer.clip = nil;
    if (_video) { CFRelease(_video); _video = NULL; }
    if (_cache) { CFRelease(_cache); _cache = NULL; }
}

// The stage is between the title and scrubber. Its background belongs behind
// both, so use a separate drawable without moving the interactive lyrics view.
- (id<CAMetalDrawable>)backdropFor:(SGPortFrame *)frame {
    if (!_shader.backgroundPass) return nil;
    UIView *page = self.superview;
    if (!_canvas || _canvas.window != self.window) {
        [self setOwnedField:nil];
        [_backdrop removeFromSuperlayer];
        _canvas = [(id<SGPortLyricsHost>)page sg_shaderCanvas];
    }
    UIView *canvas = _canvas;
    if (!canvas || canvas.window != self.window) return nil;
    if (!_backdrop) {
        _backdrop = [CAMetalLayer layer];
        _backdrop.device = _renderer.device;
        _backdrop.pixelFormat = MTLPixelFormatBGRA8Unorm;
        if (_extended) configureOutput(_backdrop, YES);
        _backdrop.framebufferOnly = !_renderer.feedback;
        _backdrop.opaque = NO;
    }
    CGRect full = [canvas convertRect:self.window.bounds fromView:self.window];
    if (CGRectIsEmpty(full)) return nil;
    CGSize pixels = CGSizeMake(MAX(1,round(full.size.width*frame->scale)),MAX(1,round(full.size.height*frame->scale)));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_backdrop.superlayer != canvas.layer) {
        if ([page isDescendantOfView:canvas])
            [canvas.layer insertSublayer:_backdrop atIndex:0];
        else {
            _backdrop.zPosition = 2;
            [canvas.layer addSublayer:_backdrop];
        }
    }
    if (!CGRectEqualToRect(_backdrop.frame,full)) _backdrop.frame = full;
    if (!CGSizeEqualToSize(_backdrop.drawableSize,pixels)) _backdrop.drawableSize = pixels;
    if (_backdrop.hidden) _backdrop.hidden = NO;
    [CATransaction commit];
    id<CAMetalDrawable> drawable = [_backdrop nextDrawable];
    if (!drawable) return nil;
    return drawable;
}

- (void)maskLines {
    UIView *page = self.superview;
    CAGradientLayer *source = [(id<SGPortLyricsHost>)page sg_shaderFade];
    SGPortControlsStage *controls = objc_getAssociatedObject(page, &kControlsStageKey);
    UIView *player = controls.player;
    CGRect stage = player ? [self convertRect:controls.frame fromView:player] : [self convertRect:page.bounds fromView:page];
    // Move with UIKit's layout spring, including the inverse offset of a window-sized canvas.
    if (!self.maskView) {
        self.maskView = [[SGPortLyricsMask alloc] initWithFrame:stage];
        ((CAGradientLayer *)self.maskView.layer).colors = source.colors;
    } else if (!CGRectEqualToRect(self.maskView.frame, stage)) {
        self.maskView.frame = stage;
    }
    CAGradientLayer *mask = (CAGradientLayer *)self.maskView.layer;
    NSArray *locations = controls.locations ?: source.locations;
    if ([mask.locations isEqualToArray:locations]) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.locations = locations;
    [CATransaction commit];
}

- (void)placeLinesInWindow:(SGPortFrame *)frame {
    UIView *page = self.superview;
    CGPoint offset = CGPointMake(-self.frame.origin.x,-self.frame.origin.y);
    _renderer.stagePixels = CGRectMake(offset.x*frame->scale,offset.y*frame->scale,
                                       page.bounds.size.width*frame->scale,page.bounds.size.height*frame->scale);
    frame->anchor += offset.y;
    UIEdgeInsets safe = self.window.safeAreaInsets;
    frame->safeArea = (simd_float4){safe.top,safe.right,safe.bottom,safe.left};
    for (SGPortLine *item in _renderer.lines) {
        SGPortLineRecord r = item.record;
        r.rect.x += offset.x;
        r.rect.y += offset.y;
        item.record = r;
    }
}

- (void)videoAt:(CFTimeInterval)time {
    AVPlayerItem *item = SGRShaderMotionItem();
    if (_item != item || (!item && _output)) {
        [self detachVideo];
        if (!item || CVMetalTextureCacheCreate(NULL,NULL,_renderer.device,NULL,&_cache) != kCVReturnSuccess) return;
        _item = item;
        _output = [[AVPlayerItemVideoOutput alloc] initWithPixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA), (id)kCVPixelBufferMetalCompatibilityKey:@YES}];
        [item addOutput:_output];
    }
    if (!_output) return;
    CMTime when = [_output itemTimeForHostTime:time];
    if (![_output hasNewPixelBufferForItemTime:when]) return;
    CVPixelBufferRef pixels = [_output copyPixelBufferForItemTime:when itemTimeForDisplay:NULL];
    if (!pixels) return;
    CVMetalTextureRef next = NULL;
    if (CVMetalTextureCacheCreateTextureFromImage(NULL,_cache,pixels,NULL,MTLPixelFormatBGRA8Unorm,
        CVPixelBufferGetWidth(pixels),CVPixelBufferGetHeight(pixels),0,&next) == kCVReturnSuccess) {
        if (_video) CFRelease(_video);
        _video = next;
        _renderer.clip = CVMetalTextureGetTexture(next);
    }
    CVPixelBufferRelease(pixels);
}

- (void)audio:(SGPortFrame *)frame at:(CFTimeInterval)now {
    float bands[SGPortBands];
    uint64_t analysis = frame->playing ? SGRShaderSound(_analysis, bands, _renderer.wantsSound ? _spectrum : NULL, _wave) : 0;
    if (_shader.builtInPrism) {
        if (analysis > _analysis) {
            _analysis = analysis;
            _sampleAt = now;
            _levels[0] = 0;
            for (int i=0; i<8; i++) _levels[0] += fmaxf(0,(bands[i]+60)/60)/8;
        } else if (!frame->playing || now-_sampleAt > .1) _levels[0] *= .88f;
        frame->bass = MIN(1,_levels[0]);
        return;
    }
    if (analysis > _analysis) {
        _analysis = analysis;
        _sampleAt = now;
        memset(_levels,0,sizeof(_levels));
        for (int i=0; i<SGPortBands; i++) _levels[i/8] += fmaxf(0,(bands[i]+60)/60)/8;
        float kick = _levels[0];
        if (kick > .12 && kick > _average*1.25 && now-_beatAt > .27) {
            double interval = now-_beatAt;
            if (interval < 1.1) _bpm = _bpm ? _bpm*.8+12/interval : 60/interval;
            _beatAt = now;
            _pulse = 1;
            _beats++;
        }
        _average += (kick-_average)*.12f;
    } else if (!frame->playing || now-_sampleAt > .1) {
        for (int i=0; i<3; i++) _levels[i] *= .88f;
        for (int i=0; i<128; i++) _spectrum[i] *= .88f;
        memset(_wave,0,sizeof(_wave));
    }
    frame->bass = MIN(1,_levels[0]);
    frame->mid = MIN(1,_levels[1]);
    frame->treble = MIN(1,_levels[2]);
    frame->bpm = _bpm;
    frame->beat = _pulse;
    frame->beatCount = _beats;
    frame->beatPhase = fmin(1,(now-_beatAt)*_bpm/60);
    frame->beatConfidence = _bpm && frame->playing ? fmax(0,1-fmax(0,now-_beatAt-60/_bpm)) : 0;
    _pulse *= expf(-frame->delta*6);
    [_renderer takeSound:_spectrum wave:_wave];
}

- (void)playerLyrics:(SGPortFrame *)frame at:(CFTimeInterval)now {
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (_renderer.wantsLyrics && track && !lines && now >= _askLyricsAt) {
        _askLyricsAt = now+5;
        if (!SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
        lines = SGKaraokeLinesForTrack(track);
    }
    NSInteger ms = SGKaraokePositionMs();
    SGKaraokeTiming timing = SGKaraokePublishedTiming(lines);
    if (ms >= 0) {
        ms -= SGKaraokeDelayMs();
        if (_renderer.wantsLyrics) frame->position = MAX(0,ms)*.001;
        if (timing != SGKaraokeTimingNone) {
            NSInteger next;
            NSInteger index = SGKaraokePublishedLead(lines, ms, &next);
            frame->focusLine = index;
            if (index >= 0) frame->sinceLine = MAX(0, ms - lines[index].start) / 1000.f;
            if (index + 1 < (NSInteger)lines.count) frame->nextLineIn = MAX(0, lines[index + 1].start - ms) / 1000.f;
        }
    }
    NSInteger focus = frame->focusLine;
    frame->lineCount = lines.count;
    if (!_renderer.wantsLyrics || (_lyricSource == lines && _lyricFocus == focus)) return;
    _lyricSource = lines;
    _lyricFocus = focus;
    if (!_renderer.wantsWordAtlas) {
        SGKaraokeLine *line = (NSUInteger)focus < lines.count ? lines[focus] : nil;
        if (line != _line) {
            _line = line;
            [_renderer takeLyrics:line ? SGKaraokeLineText(line) : nil];
        }
        return;
    }
    if (!lines.count || timing == SGKaraokeTimingNone) {
        [_renderer takeLyricRows:nil timing:0];
        return;
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (NSInteger i=focus-1; i<=focus+2; i++) {
        NSMutableArray *row = [NSMutableArray array];
        [rows addObject:row];
        if ((NSUInteger)i >= lines.count) continue;
        SGKaraokeLine *line = lines[i];
        for (SGKaraokeWord *word in line.words) {
            SGPortWord *w = [SGPortWord new];
            w.text = word.text;
            w.flags = word.joined;
            w.start = word.start*.001;
            w.end = MAX(word.start+1,word.end)*.001;
            [row addObject:w];
        }
    }
    [_renderer takeLyricRows:rows timing:timing == SGKaraokeTimingWords ? 2 : 1];
}

- (void)step:(CADisplayLink *)link {
    if (link != _link) return;
    if (![self eligible]) { [self stop]; return; }
    SPTPlayerState *state = SGPlayerState();
    if ((link != nil) != (_shader.spot == SGShaderPortSpotTabBar || (state.isPlaying && !state.isPaused))) { [self updateMotion]; return; }
    CFTimeInterval now = CACurrentMediaTime();
    if (link && now - _lastFrame < .92 / _frameRate) return;
    if (![_renderer beginFrame]) { _waitingForPermit = !link; return; }
    if (_hdr) [self updateHeadroom];
    _waitingForPermit = NO;
    CAMetalLayer *metal = (CAMetalLayer *)self.layer;
    SGPortFrame frame = SGPortSnapshot(self.bounds.size, metal.contentsScale);
    if (!link) _stillPosition = frame.position;
    frame.delta = link ? MIN(.1, now - _lastFrame) : 0;
    frame.time = (_frozenAt ?: now) - _started;
    frame.index = _index;
    _lastFrame = now;
    SGShaderPortFeed *feed = SGShaderPortCurrentFeed();
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGURIString(track.URI);
    if (!_trackAt || (uri != _track && ![uri isEqual:_track])) {
        _track = uri;
        _askLyricsAt = 0;
        _lyricSource = nil;
        _lyricFocus = NSIntegerMin;
        _trackAt = now;
        _beatAt = _average = _bpm = _pulse = _beats = _sampleAt = 0;
        memset(_spectrum, 0, sizeof(_spectrum));
        memset(_wave, 0, sizeof(_wave));
        memset(_levels, 0, sizeof(_levels));
        if (_renderer.wantsAudio) _analysis = SGRShaderSound(0, (float[SGPortBands]){}, NULL, NULL);
        _index = frame.index = 0;
    }
    frame.sinceTrackChange = now-_trackAt;
    frame.tapX = _tapUV.x;
    frame.tapY = _tapUV.y;
    frame.tapAge = now-_tapAt;
    frame.tapStreak = _tapStreak;
    frame.tapCount = _tapCount;
    frame.newTaps = _newTaps;
    if (frame.playing) _motion += frame.delta*(1+_pulse*.5f);
    frame.motion = _motion;
    UIEdgeInsets safe = self.safeAreaInsets;
    frame.safeArea = (simd_float4){safe.top,safe.right,safe.bottom,safe.left};
    if (!_shader.builtInPrism && _shader.spot == SGShaderPortSpotPlayer) {
        CGRect cover = SGRShaderCover(self);
        if (!CGRectIsNull(cover) && !CGRectIsEmpty(cover)) {
            frame.focusX = CGRectGetMidX(cover)/frame.size.width;
            frame.focusY = 1-CGRectGetMidY(cover)/frame.size.height;
            frame.focusRadius = cover.size.width/MIN(frame.size.width,frame.size.height);
        }
    }
    CMDeviceMotion *motion = _tilt.deviceMotion;
    if (motion && !frame.reduceMotion) {
        frame.tiltX = motion.gravity.x;
        frame.tiltY = motion.gravity.y;
        CMRotationRate rate = motion.rotationRate;
        frame.gyro = (simd_float4){rate.x,rate.y,rate.z,0};
    }
    if (!_shader.builtInPrism) [_renderer takeFeed:feed];
    if (link && _renderer.wantsClip) [self videoAt:link.targetTimestamp];
    if (!_shader.builtInPrism && (_renderer.wantsLyrics || _shader.spot == SGShaderPortSpotLyrics)) [self playerLyrics:&frame at:now];
    if (_renderer.wantsAudio) [self audio:&frame at:now];
    id<CAMetalDrawable> drawable = [metal nextDrawable];
    if (!drawable) {
        if (!_noDrawable) SGLog(@"shader port: %@ has no drawable", _shader.identifier);
        _noDrawable = YES;
        [_renderer cancelFrame];
        return;
    }
    _noDrawable = NO;
    id<CAMetalDrawable> background = [self backdropFor:&frame];
    // The full-size opaque pass must never land in front of the player controls,
    // even during presentation when the background field has not attached yet.
    if (_shader.backgroundPass && !background) {
        [_renderer cancelFrame];
        if (!_backdrop.superlayer) {
            [_page sg_restoreWords];
            _page = nil;
        }
        return;
    }
    if (_shader.linePass) {
        _page = (id)self.superview;
        [self maskLines];
        _renderer.lines = [_page sg_shaderLines:_shader device:_renderer.device frame:&frame];
        if (background) [self placeLinesInWindow:&frame];
    }
    _renderer.backdrop = background.texture;
    id<MTLCommandBuffer> command = [_renderer draw:frame into:drawable.texture opaque:NO];
    _renderer.backdrop = nil;
    if (!command) {
        if (_renderer.problem) [self fail:_renderer.failure message:_renderer.problem];
        else {
            [_page sg_restoreWords];
            _page = nil;
            SGLog(@"shader port: %@: %@", _shader.identifier, SGL(@"clover.metal.frame", @"Could not encode the Metal frame."));
        }
        return;
    }
    BOOL player = _shader.workshop && _shader.spot == SGShaderPortSpotPlayer;
    BOOL first = _index++ == 0;
    BOOL takeField = !_ownsField && _shader.drawsBackground;
    BOOL coverPlayer = _shader.spot == SGShaderPortSpotLyrics && _shader.drawsBackground && ![activeLyrics containsObject:self];
    BOOL reveal = player && !_replacesCover;
    CVMetalTextureRef held = _video ? (CVMetalTextureRef)CFRetain(_video) : NULL;
    NSUInteger attempt = _attempt;
    [command addCompletedHandler:^(id<MTLCommandBuffer> result) {
        if (held) CFRelease(held);
        BOOL completed = result.status == MTLCommandBufferStatusCompleted;
        NSError *error = result.error;
        if (!completed) SGLog(@"shader port: GPU error: %@", error);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGShaderPortView *view = self;
            if (view.shader.problem || view->_attempt != attempt) return;
            // A buffer submitted just before suspension can be refused even after we resume.
            SGPortFailure failure = completed ? SGPortFailureNone : SGPortCommandFailure(error);
            if (!completed && failure != SGPortFailureSuspended) {
                [view fail:failure message:error.localizedDescription];
                return;
            }
            if (view->_waitingForPermit) [view requestFrame];
            if (completed && (first || reveal || takeField || coverPlayer)) {
                BOOL visible = !view.hidden && [view eligible];
                BOOL takeLyrics = coverPlayer && visible && ![activeLyrics containsObject:view];
                if (takeLyrics) {
                    if (!activeLyrics) activeLyrics = [NSHashTable weakObjectsHashTable];
                    [activeLyrics addObject:view];
                }
                if (reveal && visible) view.replacesCover = YES;
                if (takeField && visible) [view setOwnedField:view.shader.backgroundPass ? view->_canvas : view.superview];
                if (takeLyrics) refreshPlayers();
                if (first) SGLog(@"shader port: first frame %@ on %@", view.shader.identifier, NSStringFromClass(view.superview.class));
            }
        });
    }];
    if (background) [command presentDrawable:background];
    [command presentDrawable:drawable];
    _newTaps = 0;
    [command commit];
}

- (void)dealloc {
    SGPortCancelPreparation(_preparation);
    SGPortCancelPreparation(_edrJob);
    [self stopInputs];
    [_backdrop removeFromSuperlayer];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_link invalidate];
}
@end

// A field, the fullscreen page and a landscape window can coexist. Never reparent the same
// CAMetalLayer among them. Remember even the hosts with no pick so enabling applies immediately.
BOOL SGShaderPortReplacesCover(UIView *host) {
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    return view.replacesCover;
}

SGShaderPortCoverage SGShaderPortFieldCoverage(UIView *field) {
    if (!field) return SGShaderPortUncovered;
    for (SGShaderPortView *lyrics in activeLyrics) {
        SGShaderPortCoverage coverage = [lyrics coverageOf:field];
        if (coverage != SGShaderPortUncovered) return coverage;
    }
    SGShaderPortView *view = objc_getAssociatedObject(field, &kViewKey);
    return [view coverageOf:field];
}

void SGPortLyricsStage(UIView *page, UIView *player, CGRect stage, BOOL tucking) {
    if (!page) return;
    SGPortControlsStage *controls = nil;
    if (player) {
        controls = [SGPortControlsStage new];
        controls.player = player;
        controls.frame = stage;
        if (tucking) controls.locations = [(id<SGPortLyricsHost>)page sg_shaderFade].locations;
    }
    objc_setAssociatedObject(page, &kControlsStageKey, controls, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGShaderPortView *view = objc_getAssociatedObject(page, &kViewKey);
    [UIView performWithoutAnimation:^{ [view maskLines]; }];
    [view requestFrame];
}

void SGPortLyricsChanged(UIView *host) {
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    [view requestFrame];
}

void SGShaderPortAttach(UIView *host, SGShaderPortSpot spot, BOOL onTop) {
    if (!host) return;
    if (!hosts) {
        hosts = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:SGShaderPortDidChangeNotification object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                dispatch_block_t refresh = ^{
                    NSNumber *changed = note.object;
                    BOOL enabled = SGShaderPortOn();
                    [UIView performWithoutAnimation:^{
                        for (UIView *view in hosts.allObjects) {
                            NSNumber *spot = objc_getAssociatedObject(view, &kSpotKey);
                            BOOL field = [objc_getAssociatedObject(view, &kTopKey) boolValue];
                            if (!enabled) {
                                SGShaderPortAttach(view, spot.integerValue, field);
                                continue;
                            }
                            if (changed && ![spot isEqual:changed] && !(field &&
                                (changed.integerValue == SGShaderPortSpotPlayer || changed.integerValue == SGShaderPortSpotLyrics))) continue;
                            [view setNeedsLayout];
                            if (field) [view.superview setNeedsLayout];
                            if (view.window) {
                                if (field) [view.superview layoutIfNeeded];
                                [view layoutIfNeeded];
                            }
                        }
                    }];
                };
                if (NSThread.isMainThread) refresh();
                else dispatch_async(dispatch_get_main_queue(), refresh);
            }];
    }
    if (![objc_getAssociatedObject(host, &kSpotKey) isEqual:@(spot)]) {
        [hosts addObject:host];
        objc_setAssociatedObject(host, &kSpotKey, @(spot), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(host, &kTopKey, @(onTop), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGPortShader *pick = spot == SGShaderPortSpotTabBar
        ? ([NSUserDefaults.standardUserDefaults boolForKey:SGKeyShaderPortAmbience] && host.window ? SGShaderPortTabAmbience() : nil)
        : (SGShaderPortOn() ? SGShaderPortPick(spot) : nil);
    if (pick.linePass != [host conformsToProtocol:@protocol(SGPortLyricsHost)]) pick = nil;
    SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
    if (view.shader != pick) {
        [view stop];
        [view removeFromSuperview];
        view = pick ? [[SGShaderPortView alloc] initWithShader:pick] : nil;
        objc_setAssociatedObject(host, &kViewKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (view) {
            SGLog(@"shader port: attaching %@ to %@", pick.identifier, NSStringFromClass(host.class));
            // The visualizer can bring itself to the front every layout. Avoid a reorder loop.
            if (onTop) view.layer.zPosition = 1;
            if (onTop) [host addSubview:view];
            else [host insertSubview:view atIndex:0];
        }
    }
    if (!view || view.shader.problem) return;
    CGRect frame = host.bounds;
    if (pick.backgroundPass && host.window) {
        frame = [host convertRect:host.window.bounds fromView:host.window];
    } else if (onTop && host.window) frame.size.height = host.window.bounds.size.height;
    if (!CGRectEqualToRect(view.frame, frame)) view.frame = frame;
    if (view.hidden || !view.window) [view updateMotion];
    if (pick.linePass) [view maskLines];
    [view syncLyricsBlur];
    if (!onTop && host.subviews.firstObject != view) [host sendSubviewToBack:view];
}
