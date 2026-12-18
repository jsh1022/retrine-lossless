// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
// UIKit owns the live surfaces. The same renderer, without a view or display link, writes the
// Lock Screen movie in SGShaderPortClip.m. All view and library access stays on main.
#import "SGPortHost.h"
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

// A renderer owns mutable frame textures. Warm one per selection and transfer
// it to the first surface only; concurrent surfaces still get their own.
@interface SGPortPreparation : NSObject
@property (nonatomic, strong) SGPortShader *shader;
@property (nonatomic, strong) SGPortRenderer *renderer;
@property (nonatomic, copy) void (^deliver)(SGPortRenderer *);
@end
@implementation SGPortPreparation
@end

static SGPortPreparation *prepared[SGShaderPortSpotLockScreen + 1];

@interface SGShaderPortView : UIView <UIGestureRecognizerDelegate, SGPlayerStateObserver>
@property (nonatomic) BOOL replacesCover;
@property (nonatomic, readonly) SGPortShader *shader;
- (instancetype)initWithShader:(SGPortShader *)shader;
- (void)stop;
- (void)updateMotion;
- (void)syncLyricsBlur;
- (void)requestFrame;
@end

static char kViewKey, kSpotKey, kTopKey;
static NSHashTable<UIView *> *hosts;

void SGShaderPortPrepare(SGShaderPortSpot spot, SGPortShader *shader) {
    if (spot != SGShaderPortSpotPlayer && spot != SGShaderPortSpotLyrics) return;
    if (!SGRedesignedUI()) shader = nil;
    if (prepared[spot].shader == shader) return;
    prepared[spot] = nil;
    if (!shader || shader.problem) return;
    for (UIView *host in hosts) {
        SGShaderPortView *view = objc_getAssociatedObject(host, &kViewKey);
        if (view.shader == shader) return;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *name in @[UIApplicationDidReceiveMemoryWarningNotification, SGShaderPortDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *note) {
                    for (NSInteger i = 0; i <= SGShaderPortSpotLyrics; i++) {
                        if (prepared[i] && ([note.name isEqual:UIApplicationDidReceiveMemoryWarningNotification] ||
                            !SGShaderPortOn() || prepared[i].shader != SGShaderPortPick(i))) prepared[i] = nil;
                    }
                }];
        }
    });
    SGPortPreparation *job = [SGPortPreparation new];
    prepared[spot] = job;
    job.shader = shader;
    __weak SGPortPreparation *weak = job;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (!weak) return;
        SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
        dispatch_async(dispatch_get_main_queue(), ^{
            SGPortPreparation *result = weak;
            if (result.deliver) result.deliver(renderer);
            else result.renderer = renderer;
        });
    });
}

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
    SGPortPreparation *_preparation;
    SGPortRenderer *_renderer;
    CADisplayLink *_link;
    CFTimeInterval _started, _lastFrame, _frozenAt;
    float _stillPosition;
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
    BOOL _noDrawable, _reading;
    UIVisualEffectView *_lyricsBlur;
    BOOL _ownsField, _inactive, _sceneInactive, _stillQueued, _needsStill, _waitingForPermit;
    SGKaraokeLine *_line;
    NSArray<SGKaraokeLine *> *_lyricSource;
    NSInteger _lyricFocus;
    CFTimeInterval _askLyricsAt;
}

+ (Class)layerClass { return CAMetalLayer.class; }

- (instancetype)initWithShader:(SGPortShader *)shader {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _shader = shader;
    self.userInteractionEnabled = NO;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification,
                             UIApplicationDidEnterBackgroundNotification, NSProcessInfoPowerStateDidChangeNotification,
                             UISceneDidActivateNotification, UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
                             UIWindowDidBecomeVisibleNotification, UIWindowDidBecomeHiddenNotification,
                             SGRPlayerVisibilityDidChangeNotification, SGShaderPortPaletteReadyNotification,
                             SGKaraokeLinesKeptNotification, SGShaderPortDidChangeNotification])
        [center addObserver:self selector:@selector(stateChanged:) name:name object:nil];

    // Compilation can take much longer than a layout pass. If a picker or rescan replaces this
    // view before it finishes, the weak reference prevents a stale result getting attached.
    __weak SGShaderPortView *weak = self;
    SGPortPreparation *job = prepared[shader.spot];
    if (job.shader == shader) {
        prepared[shader.spot] = nil;
        if (job.renderer) [self compiled:job.renderer];
        else {
            _preparation = job;
            job.deliver = ^(SGPortRenderer *renderer) { [weak compiled:renderer]; };
        }
    } else {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader];
            dispatch_async(dispatch_get_main_queue(), ^{ [weak compiled:renderer]; });
        });
    }
    return self;
}

- (void)fail:(NSString *)message {
    _shader.problem = message ?: SGL(@"clover.metal.render", @"Metal failed to render this shader.");
    SGLog(@"shader port: %@ failed: %@", _shader.identifier, _shader.problem);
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
    if (renderer.problem || !renderer) { [self fail:renderer.problem]; return; }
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
        _tilt.deviceMotionUpdateInterval = 1./60;
    }
    [self setNeedsLayout];
    [self requestFrame];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    [self requestFrame];
}

- (void)playerStateDidReport:(SPTPlayerState *)state {
    if (self.hidden || (state.isPlaying && !state.isPaused)) return;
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
    if ([name isEqual:UIApplicationWillResignActiveNotification] || [name isEqual:UIApplicationDidEnterBackgroundNotification]) _inactive = YES;
    if ([name isEqual:UIApplicationDidBecomeActiveNotification]) _inactive = NO;
    if ([name isEqual:UISceneWillDeactivateNotification] || [name isEqual:UISceneDidEnterBackgroundNotification] ||
        [name isEqual:UISceneDidActivateNotification]) {
        if (note.object != self.window.windowScene) return;
        _sceneInactive = ![name isEqual:UISceneDidActivateNotification];
    }
    if ([name isEqual:SGShaderPortDidChangeNotification] && note.object && ![note.object isEqual:@(_shader.spot)]) return;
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

- (void)readInputs:(BOOL)active {
    if (active == _reading) return;
    _reading = active;
    if (_renderer.wantsAudio) SGRNeedSpectrumReader(active);
    if (active && _shader.spot == SGShaderPortSpotPlayer &&
        [_shader.manifest[@"uses"] isKindOfClass:NSArray.class] && [_shader.manifest[@"uses"] containsObject:@"touch"]) {
        _tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(recordTap:)];
        _tap.delegate = self;
        _tap.cancelsTouchesInView = NO;
        _tap.delaysTouchesEnded = NO;
        [self.window addGestureRecognizer:_tap];
    } else {
        [_tap.view removeGestureRecognizer:_tap];
        _tap = nil;
    }
    if (active) {
        if (_tilt.deviceMotionAvailable && !UIAccessibilityIsReduceMotionEnabled()) [_tilt startDeviceMotionUpdates];
    } else {
        [_tilt stopDeviceMotionUpdates];
        [self detachVideo];
    }
}

- (void)freeze {
    if (_started && !_frozenAt) _frozenAt = CACurrentMediaTime();
    [self readInputs:NO];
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
    [self freeze];
    _waitingForPermit = NO;
    SGPortOwnField(self, nil);
    _ownsField = NO;
    self.hidden = YES;
    [self syncLyricsBlur];
    if ([activeLyrics containsObject:self]) {
        [activeLyrics removeObject:self];
        refreshPlayers();
    }
    [_backdrop removeFromSuperlayer];
    _canvas = nil;
    self.replacesCover = NO;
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

- (BOOL)eligible {
    UIWindow *window = self.window;
    return _renderer && !_shader.problem && window && !CGRectIsEmpty(self.bounds) &&
        !_inactive && !_sceneInactive && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        (!window.windowScene || window.windowScene.activationState == UISceneActivationStateForegroundActive) &&
        !NSProcessInfo.processInfo.lowPowerModeEnabled && shaderVisible(self.superview) &&
        SGRShaderHostVisible(self.superview) && (_shader.spot != SGShaderPortSpotPlayer || !lyricsCoverPlayer(window));
}

- (void)updateMotion {
    if (![self eligible]) { [self stop]; return; }
    if (self.hidden || _link) _needsStill = YES;
    self.hidden = NO;
    [self syncLyricsBlur];
    SPTPlayerState *state = SGPlayerState();
    if (!state.isPlaying || state.isPaused) {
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
    if (!_link) {
        _lastFrame = CACurrentMediaTime();
        if (_frozenAt) _started += _lastFrame - _frozenAt;
        _frozenAt = 0;
        _waitingForPermit = NO;
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
        float maximum = self.window.screen.maximumFramesPerSecond;
        float rate = fminf(maximum, _shader.fps ?: 60);
        _link.preferredFrameRateRange = CAFrameRateRangeMake(rate, maximum, rate);
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        [self readInputs:YES];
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
    CGFloat scale = (self.window.screen.scale ?: self.contentScaleFactor) * (_shader.scale ?: 1);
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
        if (_ownsField) SGPortOwnField(self, nil);
        _ownsField = NO;
        [_backdrop removeFromSuperlayer];
        _canvas = [(id<SGPortLyricsHost>)page sg_shaderCanvas];
    }
    UIView *canvas = _canvas;
    if (!canvas || canvas.window != self.window) return nil;
    if (!_backdrop) {
        _backdrop = [CAMetalLayer layer];
        _backdrop.device = _renderer.device;
        _backdrop.pixelFormat = MTLPixelFormatBGRA8Unorm;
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
    if ((link != nil) != (state.isPlaying && !state.isPaused)) { [self updateMotion]; return; }
    CFTimeInterval now = CACurrentMediaTime();
    // Skip work rather than limiting the rate of the player's ProMotion transitions.
    if (link && now - _lastFrame < .92 / (_shader.fps ?: 60)) return;
    if (![_renderer beginFrame]) { _waitingForPermit = !link; return; }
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
    if (_shader.spot == SGShaderPortSpotPlayer) {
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
    [_renderer takeFeed:feed];
    if (link && _renderer.wantsClip) [self videoAt:link.targetTimestamp];
    if (_renderer.wantsLyrics || _shader.spot == SGShaderPortSpotLyrics) [self playerLyrics:&frame at:now];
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
        _renderer.lines = [_page sg_shaderLines:_shader device:_renderer.device frame:&frame];
        if (background) [self placeLinesInWindow:&frame];
    }
    _renderer.backdrop = background.texture;
    id<MTLCommandBuffer> command = [_renderer draw:frame into:drawable.texture opaque:NO];
    _renderer.backdrop = nil;
    if (!command) {
        if (_renderer.problem) [self fail:_renderer.problem];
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
    [command addCompletedHandler:^(id<MTLCommandBuffer> result) {
        if (held) CFRelease(held);
        BOOL completed = result.status == MTLCommandBufferStatusCompleted;
        NSError *error = result.error;
        if (!completed) SGLog(@"shader port: GPU error: %@", error);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGShaderPortView *view = self;
            if (view.shader.problem) return;
            // A buffer submitted just before suspension can be refused even after we resume.
            if (!completed && !([error.domain isEqual:MTLCommandBufferErrorDomain] && error.code == MTLCommandBufferErrorNotPermitted)) {
                [view fail:error.localizedDescription];
                return;
            }
            if (view->_waitingForPermit) [view requestFrame];
            if (completed && (first || reveal || takeField || coverPlayer)) {
                BOOL visible = !view.hidden && [view eligible];
                if (coverPlayer && visible && ![activeLyrics containsObject:view]) {
                    if (!activeLyrics) activeLyrics = [NSHashTable weakObjectsHashTable];
                    [activeLyrics addObject:view];
                    refreshPlayers();
                }
                if (takeField && visible) {
                    SGPortOwnField(view, view.shader.backgroundPass ? view->_canvas : view.superview);
                    view->_ownsField = YES;
                }
                if (reveal && visible) view.replacesCover = YES;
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
    [_tap.view removeGestureRecognizer:_tap];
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
                    if (!enabled) {
                        SGShaderPortPrepare(SGShaderPortSpotPlayer, nil);
                        SGShaderPortPrepare(SGShaderPortSpotLyrics, nil);
                    }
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
    SGPortShader *pick = SGShaderPortOn() ? SGShaderPortPick(spot) : nil;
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
    else if (view.hidden) [view updateMotion];
    [view syncLyricsBlur];
    if (!onTop && host.subviews.firstObject != view) [host sendSubviewToBack:view];
}
