#import "Shared/ShaderPort/SGPortHost.h"
#import "Shared/Player/PlayerState.h"
#import "../now-playing/artwork.h"

static NSInteger links, readers, drawableRequests;
static BOOL covered, failEncoding;
extern BOOL harnessPlaying;
BOOL SGRedesignedUI(void) { return YES; }
void SGRNeedSpectrumReader(BOOL need) { readers += need ? 1 : -1; }
CGRect SGRShaderCover(UIView *host) { return CGRectNull; }
BOOL SGRShaderHostVisible(UIView *host) { return !covered; }
BOOL SGRShaderHostLyricsOpen(UIView *host) { return NO; }
NSNotificationName const SGRPlayerVisibilityDidChangeNotification = @"fixture.visibility";
AVPlayerItem *SGRShaderMotionItem(void) { return nil; }
void SGPortOwnField(UIView *shader, UIView *field) {}
void SGPortCoverChanged(UIView *field) {}

@interface FrameClock : NSObject
@property CAFrameRateRange preferredFrameRateRange;
@property CFTimeInterval targetTimestamp;
@end
@implementation FrameClock
+ (instancetype)displayLinkWithTarget:(id)target selector:(SEL)selector { return [self new]; }
- (void)addToRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode { links++; }
- (void)invalidate { links--; }
@end

// Render into a readable Metal texture without a WindowServer drawable. Only presentation
// and the command-buffer result are controlled by the fixture.
static NSError *injected;
static dispatch_block_t deliverFailure;
static NSUInteger submissions;
static SGPortLineRecord renderedLine;
@interface OffscreenCommand : NSObject
@property id<MTLCommandBuffer> buffer;
@property (copy) MTLCommandBufferHandler reply;
@property NSError *error;
@end
@implementation OffscreenCommand
- (void)addCompletedHandler:(MTLCommandBufferHandler)reply { self.reply = reply; }
- (void)presentDrawable:(id)drawable {}
- (MTLCommandBufferStatus)status { return MTLCommandBufferStatusError; }
- (void)commit {
    submissions++;
    [_buffer commit];
    [_buffer waitUntilCompleted];
    HARNESS_CHECK(_buffer.status == MTLCommandBufferStatusCompleted);
    if (!injected) { _reply(_buffer); return; }
    self.error = injected;
    injected = nil;
    deliverFailure = ^{ self.reply((id)self); };
}
@end
@interface OffscreenRenderer : SGPortRenderer
@end
@implementation OffscreenRenderer
- (id<MTLCommandBuffer>)draw:(SGPortFrame)frame into:(id<MTLTexture>)texture opaque:(BOOL)opaque {
    if (failEncoding) {
        [self cancelFrame];
        return nil;
    }
    OffscreenCommand *command = [OffscreenCommand new];
    command.buffer = [super draw:frame into:texture opaque:opaque];
    HARNESS_CHECK(command.buffer);
    if (self.lines.count) renderedLine = self.lines.firstObject.record;
    return (id)command;
}
@end
#define SGPortRenderer OffscreenRenderer
#define CADisplayLink FrameClock
#import "Shared/ShaderPort/SGShaderPortEngine.m"
#undef CADisplayLink
#undef SGPortRenderer

@interface Screen : NSObject
@property UISceneActivationState activationState;
@end
@implementation Screen
- (id)windowScene { return self; }
- (id)screen { return self; }
- (NSInteger)maximumFramesPerSecond { return 120; }
- (CGFloat)scale { return 2; }
@end
@interface TestLayer : CAMetalLayer
@property BOOL render;
@property id<MTLTexture> texture;
@end
@implementation TestLayer
- (id<CAMetalDrawable>)nextDrawable {
    drawableRequests++;
    if (!_render) return nil;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:self.pixelFormat
        width:self.bounds.size.width*self.contentsScale height:self.bounds.size.height*self.contentsScale mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget;
    desc.storageMode = MTLStorageModeShared;
    self.texture = [self.device newTextureWithDescriptor:desc];
    return (id)self;
}
- (NSInteger)firstInk {
    NSUInteger width = _texture.width, height = _texture.height;
    NSMutableData *rgba = [NSMutableData dataWithLength:width*height*4];
    [_texture getBytes:rgba.mutableBytes bytesPerRow:width*4 fromRegion:MTLRegionMake2D(0,0,width,height) mipmapLevel:0];
    for (NSUInteger i = 0; i < width*height; i++)
        if (((const uint8_t *)rgba.bytes)[4*i+3]) return i/width;
    HARNESS_FAIL(@"missing shader glyphs");
}
@end
@interface TestSurface : SGShaderPortView
@property Screen *display;
@property BOOL surfaceHidden;
@end
@implementation TestSurface
+ (Class)layerClass { return TestLayer.class; }
- (UIWindow *)window { return (id)self.display; }
- (void)removeFromSuperview {
    self.display = nil;
    [super removeFromSuperview];
}
- (BOOL)isHidden { return self.surfaceHidden; }
- (void)setHidden:(BOOL)value { self.surfaceHidden = value; }
@end

static BOOL SGRKaraokeReadsRightToLeft(NSString *text) { return NO; }
#import "Redesigned/ShaderPort/SGRShaderAtlas.inc"

@interface SGRKaraokeLineView : UIView
@property NSArray<UIView *> *lyricWords;
@property NSArray<UIView *> *lyricGlyphs;
@property SGKaraokeLine *line;
@property BOOL right;
@property CGFloat blur;
@end
@implementation SGRKaraokeLineView
@end

static const CGFloat kEdgeFade = .1;
enum { SGRLyricsPlacePlayer = 1 };
static UIView *SGRPlayerField(void) { return nil; }
@interface TestPage : UIView <SGPortLyricsHost, UIScrollViewDelegate>
@property NSInteger sizePlace;
@property UIView *shaderCanvas;
- (void)exercise:(SGPortShader *)shader;
@end
@implementation TestPage {
    SGRShaderLyricsState *_shaderState;
    UIScrollView *_scroll;
    NSDictionary *_shown;
    NSArray<SGKaraokeLine *> *_lines;
    NSInteger _focus, _openBreak;
    CGFloat _fontSize, _margin;
    BOOL _browsing, _sweepsEstimates, _plain;
}
- (CGFloat)restingAnchor { return 0; }
#import "Redesigned/ShaderPort/SGRShaderLines.inc"
- (void)scrollViewDidScroll:(UIScrollView *)scrollView { [self sg_syncShaderGeometry]; }

- (TestSurface *)attach:(SGPortShader *)shader {
    SGShaderPortAttach(self, SGShaderPortSpotLyrics, NO);
    TestSurface *view = [[TestSurface alloc] initWithShader:shader];
    view.frame = self.bounds;
    ((TestLayer *)view.layer).render = YES;
    [self insertSubview:view atIndex:0];
    objc_setAssociatedObject(self, &kViewKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.display = [Screen new];
    view.display.activationState = UISceneActivationStateForegroundActive;
    return view;
}

- (void)exercise:(SGPortShader *)shader {
    SGRKaraokeLineView *row = [[SGRKaraokeLineView alloc] initWithFrame:CGRectMake(0, 100, 200, 60)];
    NSInteger originalPosition = SGKaraokePositionMs();
    harnessPosition(1000);
    row.line = lineOf(@"夜", 0, 5000);
    row.line.words = [row.line.words arrayByAddingObjectsFromArray:lineOf(@"空", 5000, 10000).words];
    row.line.end = 10000;
    UIView *word = [[UIView alloc] initWithFrame:CGRectMake(0, 12, 40, 30)];
    UIView *glyphs = [[UIView alloc] initWithFrame:word.bounds];
    UILabel *reading = [[UILabel alloc] initWithFrame:CGRectMake(0, -12, 40, 12)];
    reading.text = @"よる";
    [word addSubview:glyphs];
    [word addSubview:reading];
    UIView *second = [[UIView alloc] initWithFrame:CGRectOffset(word.frame, 40, 0)];
    UIView *secondGlyphs = [[UIView alloc] initWithFrame:second.bounds];
    [second addSubview:secondGlyphs];
    row.lyricWords = @[word, second];
    row.lyricGlyphs = @[glyphs, secondGlyphs];
    [row addSubview:word];
    [row addSubview:second];
    [row addSubview:[[UILabel alloc] initWithFrame:CGRectMake(0, 42, 100, 18)]];
    _fontSize = 24;
    _lines = @[row.line];
    _shown = @{@0:row};
    _scroll = [[UIScrollView alloc] initWithFrame:self.bounds];
    _scroll.contentSize = CGSizeMake(240, 640);
    _scroll.delegate = self;
    [self addSubview:_scroll];
    [_scroll addSubview:row];
    TestSurface *view = [self attach:shader];
    TestLayer *layer = (id)view.layer;
    HARNESS_AWAIT(glyphs.layer.mask || shader.problem);
    HARNESS_CHECK(!shader.problem && !links);
    HARNESS_CHECK(!row.layer.mask && !word.layer.mask && !row.subviews.lastObject.layer.mask);
    HARNESS_CHECK(!reading.layer.mask && !reading.hidden && !word.hidden && reading.alpha > 0);
    NSInteger initial = layer.firstInk;
    _scroll.contentOffset = CGPointMake(0, 50);
    drainMain();
    HARNESS_CHECK(layer.firstInk == initial - 50*layer.contentsScale && !links);
    NSUInteger settled = submissions;
    HARNESS_CHECK(renderedLine.activeWord == 0);
    harnessPosition(7500);
    [view playerStateDidReport:SGPlayerState()];
    drainMain();
    HARNESS_CHECK(renderedLine.activeWord == 1 && renderedLine.progress == .75f && glyphs.layer.mask);
    HARNESS_CHECK(!links && !readers && submissions == settled + 1);
    settled = submissions;
    [view playerStateDidReport:SGPlayerState()];
    [self sg_syncShaderGeometry];
    drainMain();
    HARNESS_CHECK(!links && submissions == settled);
    failEncoding = YES;
    harnessPosition(2500);
    [view playerStateDidReport:SGPlayerState()];
    drainMain();
    failEncoding = NO;
    HARNESS_CHECK(!glyphs.layer.mask && !secondGlyphs.layer.mask && !shader.problem && !links);
    harnessPosition(1000);
    [view playerStateDidReport:SGPlayerState()];
    // Restoring native words discarded the atlas; its rebuild requests another frame.
    HARNESS_AWAIT(glyphs.layer.mask || shader.problem);
    HARNESS_CHECK(!shader.problem && !links && secondGlyphs.layer.mask && renderedLine.activeWord == 0 && renderedLine.progress == .1f);
    settled = submissions;
    self.hidden = YES;
    HARNESS_CHECK(view.hidden && !glyphs.layer.mask && !secondGlyphs.layer.mask);
    self.hidden = NO;
    HARNESS_AWAIT(glyphs.layer.mask || shader.problem);
    HARNESS_CHECK(!view.hidden && !shader.problem && secondGlyphs.layer.mask && submissions > settled);
    HARNESS_CHECK(layer.firstInk == initial - 50*layer.contentsScale && !links && !readers);
    self.hidden = YES;
    HARNESS_CHECK(view.hidden && !glyphs.layer.mask && !secondGlyphs.layer.mask && !links && !readers);
    self.hidden = NO;
    HARNESS_AWAIT(glyphs.layer.mask || shader.problem);
    SGShaderPortAttach(self, SGShaderPortSpotLyrics, NO);
    HARNESS_CHECK(!view.superview && !glyphs.layer.mask && !reading.layer.mask && !reading.hidden);
    harnessPosition(originalPosition);
}

- (void)exerciseFailure:(SGPortShader *)shader {
    TestPage *other = [[TestPage alloc] initWithFrame:self.bounds];
    TestSurface *first = [self attach:shader], *second = [other attach:shader];
    HARNESS_AWAIT(((TestLayer *)first.layer).texture && ((TestLayer *)second.layer).texture);
    drainMain();
    injected = [NSError errorWithDomain:MTLCommandBufferErrorDomain code:MTLCommandBufferErrorNotPermitted userInfo:nil];
    SGPortLyricsChanged(self);
    HARNESS_AWAIT(deliverFailure != nil);
    deliverFailure();
    deliverFailure = nil;
    drainMain();
    HARNESS_CHECK(!shader.problem && first.superview && second.superview);
    injected = [NSError errorWithDomain:MTLCommandBufferErrorDomain code:MTLCommandBufferErrorTimeout userInfo:nil];
    SGPortLyricsChanged(self);
    HARNESS_AWAIT(deliverFailure != nil);
    harnessPlaying = YES;
    [first playerStateDidChange:SGPlayerState()];
    [second playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(links == 2);
    deliverFailure();
    deliverFailure = nil;
    drainMain();
    HARNESS_CHECK(shader.problem && !links && !first.superview && !second.superview);
    NSUInteger stopped = submissions;
    harnessPlaying = NO;
    [first playerStateDidChange:SGPlayerState()];
    [second playerStateDidChange:SGPlayerState()];
    drainMain();
    HARNESS_CHECK(submissions == stopped);
}
@end

void checkSurfaces(void) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    SGShaderPortSetPick(SGShaderPortSpotPlayer, @"builtin:prism");
    SGPortShader *shader = SGShaderPortPick(SGShaderPortSpotPlayer);
    UIView *host = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 100, 100)];
    TestSurface *view = [[TestSurface alloc] initWithShader:shader];
    view.frame = host.bounds;
    [host addSubview:view];
    view.display = [Screen new];
    view.display.activationState = UISceneActivationStateForegroundActive;
    HARNESS_AWAIT(drawableRequests > 0);
    HARNESS_CHECK(!links && !readers && !shader.problem);
    harnessPlaying = YES;
    [view playerStateDidChange:SGPlayerState()];
    HARNESS_CHECK(links == 1 && readers == 1);
    host.hidden = YES;
    [center postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(!links && !readers);
    host.hidden = NO;
    [center postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(links == 1 && readers == 1);
    covered = YES;
    [center postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    HARNESS_CHECK(!links && !readers);
    covered = NO;
    view.display.activationState = UISceneActivationStateBackground;
    [center postNotificationName:UISceneDidEnterBackgroundNotification object:view.display];
    HARNESS_CHECK(!links && !readers);
    view.display.activationState = UISceneActivationStateForegroundActive;
    [center postNotificationName:UISceneDidActivateNotification object:view.display];
    HARNESS_CHECK(links == 1 && readers == 1);
    harnessPlaying = NO;
    NSInteger before = drawableRequests;
    [view playerStateDidChange:SGPlayerState()];
    drainMain();
    HARNESS_CHECK(!links && !readers && drawableRequests == before + 1 && !shader.problem);
    [center postNotificationName:SGRPlayerVisibilityDidChangeNotification object:nil];
    drainMain();
    HARNESS_CHECK(drawableRequests == before + 1);
    [center postNotificationName:SGShaderPortDidChangeNotification object:@(SGShaderPortSpotPlayer)];
    drainMain();
    HARNESS_CHECK(!links && !readers && drawableRequests == before + 2);
    [view removeFromSuperview];
    SGShaderPortSetPick(SGShaderPortSpotPlayer, nil);

    NSURL *here = [[NSURL fileURLWithPath:@(__FILE__)] URLByDeletingLastPathComponent];
    SGPortShader *line = SGShaderPortRead([here URLByAppendingPathComponent:@"fixtures/lyrics/line.metal"], SGShaderPortSpotLyrics);
    HARNESS_CHECK(line.linePass && !line.problem);
    TestPage *page = [[TestPage alloc] initWithFrame:CGRectMake(0, 0, 240, 320)];
    [page exercise:line];
    [[[TestPage alloc] initWithFrame:page.bounds] exerciseFailure:line];
}
