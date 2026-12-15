// The field's 200/600 pt bleed while the player's plane grows 4 pt per layout.
#import "Redesigned/Kit/SGRFluid.h"
#import "Redesigned/Kit/SGRFluidGPU.h"
#import "Shared/Player/SGMusicSpectrum.h"
#import "../harness-fail.h"
<<<<<<< HEAD
=======
#import <Metal/Metal.h>

@interface SGRFluidGPULayer (FrameCheck)
- (BOOL)draw:(id<CAMetalDrawable>)drawable;
@end

BOOL SGRProbeFailUprightCover(UIImage *image) { return NO; }
BOOL SGRProbeNoCommandBuffer(CAMetalLayer *layer) { return NO; }
BOOL SGRProbeDestination(CAMetalLayer *layer, void (^present)(BOOL)) { return NO; }
BOOL SGRProbeHoldPreparation(UIImage *image, dispatch_block_t publish) { return NO; }
void SGRProbeLightBlur(UIImage *image) {}
void SGRProbeFluidPreparation(SGRFluidLayer *layer) {}
static id<MTLCommandBuffer> frame;
void SGRProbeFluidFrame(CAMetalLayer *layer, id<CAMetalDrawable> drawable, id<MTLCommandBuffer> command) {
    frame = command;
}

static void checkPreviewPixels(SGRFluidGPULayer *gpu) {
    gpu.held = YES;
    gpu.grain = 0;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:30];
    while (!gpu.device && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    HARNESS_CHECK(gpu.device != nil);
    gpu.framebufferOnly = NO;
    UIImage *cover = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32, 32)]
        imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.redColor setFill];
            UIRectFill(CGRectMake(0, 0, 32, 16));
            [UIColor.blueColor setFill];
            UIRectFill(CGRectMake(0, 16, 32, 16));
        }];
    [gpu setCover:cover.CGImage animated:NO];
    gpu.warp = 1;
    id<CAMetalDrawable> drawable = [gpu nextDrawable];
    HARNESS_CHECK(drawable.texture.width == 358 && drawable.texture.height == 512);
    NSMutableData *data = [NSMutableData dataWithLength:358 * 480 * 4];
    for (NSValue *rect in @[[NSValue valueWithCGRect:CGRectMake(0, 0, 358, 480)],
                            [NSValue valueWithCGRect:CGRectMake(0, 0, 358, 844)],
                            [NSValue valueWithCGRect:CGRectMake(0, 511.5, 358, 844)]]) {
        gpu.visibleRect = rect.CGRectValue;
        for (NSNumber *playing in @[@1, @0.5]) {
            [gpu setValue:playing forKey:@"settle"];
            HARNESS_CHECK([gpu draw:drawable]);
            [frame waitUntilCompleted];
            HARNESS_CHECK(frame.status == MTLCommandBufferStatusCompleted);
            [drawable.texture getBytes:data.mutableBytes bytesPerRow:358 * 4
                            fromRegion:MTLRegionMake2D(0, 0, 358, 480) mipmapLevel:0];
            const uint32_t *pixels = data.bytes;
            unsigned clear = 0, cropClear = 0;
            BOOL upperVaries = NO;
            for (int y = 0; y < 480; y++) {
                for (int x = 0; x < 358; x++) {
                    uint32_t p = pixels[y * 358 + x];
                    if (p == 0xff000000) {
                        clear++;
                        if (y >= 480 - 236) cropClear++;
                    }
                    // Above the shade, with grain off: only the sampled artwork can change the color.
                    if (x == 0 && y < 96 && p != pixels[x]) upperVaries = YES;
                }
            }
            if (clear || !upperVaries)
                HARNESS_FAIL(@"visible %@ playing %@: clear %u crop %u upperVaries %d", NSStringFromCGRect(rect.CGRectValue), playing, clear, cropClear, upperVaries);
            printf("PASS: visible %s playing %.1f: clear %u crop %u, upper rows vary\n",
                   NSStringFromCGRect(rect.CGRectValue).UTF8String, playing.floatValue, clear, cropClear);
        }
    }
}
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3

UIColor *SGRAccentColor(void) { return UIColor.greenColor; }
BOOL SGRPlayerIsTransitioning(void) { return NO; }
void SGRObservePlayerTransition(id owner, void (^changed)(id)) {}
void SGRBackdropInkFollow(CFTimeInterval duration) {}
void SGMusicSpectrumAddReader(void) { HARNESS_FAIL(@"layout started audio analysis"); }
void SGMusicSpectrumRemoveReader(void) {}
uint64_t SGMusicSpectrumReadings(void) { return 0; }
BOOL SGMusicSpectrumReading(uint64_t index, float levels[3]) { return NO; }

static BOOL active = YES;
BOOL SGRArtworkAppIsActive(void) { return active; }

static NSMutableArray<dispatch_block_t> *preparations;
static UIImage *scheduledCover;
void SGRProbeScheduleFluid(UIImage *image, dispatch_block_t prepare) {
    scheduledCover = image;
    [preparations addObject:prepare];
}

static void drainMain(void) {
    __block BOOL drained = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ drained = YES; });
    while (!drained) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
}

static void activate(void) {
    active = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
    drainMain();
}

static void checkPreparation(SGRFluidLayer *layer) {
    preparations = [NSMutableArray array];
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)];
    UIImage *(^cover)(UIColor *) = ^UIImage *(UIColor *color) {
        return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [color setFill];
            UIRectFill(CGRectMake(0, 0, 8, 8));
        }];
    };
    UIImage *red = cover(UIColor.redColor), *blue = cover(UIColor.blueColor), *green = cover(UIColor.greenColor);
    [layer setArtwork:red animated:NO];
    HARNESS_CHECK(!layer.moving && preparations.count == 1 && scheduledCover == red);
    dispatch_block_t late = preparations.firstObject;
    [preparations removeAllObjects];
    active = NO;
    [layer setArtwork:blue animated:YES];
    [layer setArtwork:green animated:YES];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRFluidSettingsDidChangeNotification object:nil];
    HARNESS_CHECK(!preparations.count);
    activate();
    HARNESS_CHECK(layer.hidden && preparations.count == 1 && scheduledCover == green);
    activate();
    layer.hidden = NO;
    HARNESS_CHECK(preparations.count == 1);
    preparations.firstObject();
    drainMain();
    HARNESS_CHECK(!layer.hidden);
    CALayer *copy = [[[layer valueForKey:@"canvas"] sublayers].firstObject sublayers].firstObject;
    id current = copy.contents;
    HARNESS_CHECK(current != nil);
    uint8_t rgba[4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef pixel = CGBitmapContextCreate(rgba, 1, 1, 8, 4, space,
                                                kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    CGContextSetBlendMode(pixel, kCGBlendModeCopy);
    CGContextDrawImage(pixel, CGRectMake(0, 0, 1, 1), (__bridge CGImageRef)current);
    CGContextRelease(pixel);
    HARNESS_CHECK(rgba[1] > MAX(rgba[0], rgba[2]) && !copy.superlayer.superlayer.hidden);
    late();
    drainMain();
    HARNESS_CHECK(copy.contents == current);
    [preparations removeAllObjects];

    layer.hidden = YES;
    [layer setArtwork:green animated:YES];
    [layer setArtwork:red animated:YES];
    [layer setArtwork:blue animated:YES];
    [NSNotificationCenter.defaultCenter postNotificationName:UIAccessibilityDarkerSystemColorsStatusDidChangeNotification object:nil];
    activate();
    HARNESS_CHECK(!preparations.count);
    active = NO;
    layer.hidden = NO;
    HARNESS_CHECK(layer.hidden && !preparations.count);
    activate();
    HARNESS_CHECK(layer.hidden && preparations.count == 1 && scheduledCover == blue);
    preparations.firstObject();
    drainMain();
    HARNESS_CHECK(!layer.hidden && copy.contents != current);
    [preparations removeAllObjects];
    layer.hidden = YES;
    [NSNotificationCenter.defaultCenter postNotificationName:SGRFluidSettingsDidChangeNotification object:nil];
    HARNESS_CHECK(!preparations.count);
    layer.hidden = NO;
    HARNESS_CHECK(layer.hidden && preparations.count == 1 && scheduledCover == blue);
    preparations.firstObject();
    drainMain();
    HARNESS_CHECK(!layer.hidden);
    puts("PASS: inactive and hidden changes coalesce, late preparation is discarded, visible paused artwork prepares");
<<<<<<< HEAD
=======
    [preparations removeAllObjects];
    SGRResetFluidSettings();
    preparations.firstObject();
    drainMain();
    [preparations removeAllObjects];
    SGRSetFluidValue(SGRFluidSpeed, 125);
    SGRSetFluidValue(SGRFluidWarp, 75);
    SGRSetFluidValue(SGRFluidGrain, 50);
    SGRFluidGPULayer *gpu = (id)layer.sublayers.firstObject;
    HARNESS_CHECK(gpu.rate == 1.25 && gpu.warp == 0.75 && gpu.grain == 0.5 && !preparations.count);
    SGRSetFluidValue(SGRFluidBlur, 16);
    SGRSetFluidValue(SGRFluidSaturation, 150);
    SGRSetFluidValue(SGRFluidBrightness, 110);
    HARNESS_CHECK(preparations.count == 1);
    preparations.firstObject();
    drainMain();
    HARNESS_CHECK(preparations.count == 2);
    preparations.lastObject();
    drainMain();
    SGRResetFluidSettings();

    // Resign while the accessor still says active: stop immediately, keep GPU held, defer artwork until activation.
    active = YES;
    layer.hidden = NO;
    layer.moving = YES;
    [preparations removeAllObjects];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationWillResignActiveNotification object:nil];
    HARNESS_CHECK(!layer.artworkMoving && gpu.held && !gpu.moving);
    [layer setArtwork:red animated:YES];
    [NSNotificationCenter.defaultCenter postNotificationName:SGRFluidSettingsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
    HARNESS_CHECK(!layer.artworkMoving && gpu.held && !gpu.moving && !preparations.count);
    activate();
    HARNESS_CHECK(preparations.count == 1 && scheduledCover == red);
    preparations.firstObject();
    drainMain();
    HARNESS_CHECK(layer.artworkMoving);
    layer.moving = NO;
    puts("PASS: resign while accessor stays active stops fluid motion and defers work until activation");
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
}

int main(void) {
    @autoreleasepool {
        SGRSetFluidRenderer(SGRFluidRendererSmooth);
        SGRFluidLayer *field = [SGRFluidLayer layer];
        SGRFluidGPULayer *gpu = (id)field.sublayers.firstObject;
        HARNESS_CHECK([gpu isKindOfClass:SGRFluidGPULayer.class]);
        HARNESS_CHECK(gpu.maximumDrawableCount == 2);
        CGRect visible = CGRectMake(0, 200, 390, 844);
        NSUInteger sizes = 0;
        CGSize last = CGSizeZero;
        for (CGFloat plane = 874; plane <= 2144; plane += 4) {
            field.frame = CGRectMake(0, -200, 390, plane + 800);
            field.visibleRect = visible;
            [field layoutIfNeeded];
            if (!CGSizeEqualToSize(gpu.drawableSize, last)) sizes++;
            last = gpu.drawableSize;
            HARNESS_CHECK(CGRectContainsRect(gpu.frame, field.bounds));
            HARNESS_CHECK(CGRectEqualToRect([gpu convertRect:gpu.visibleRect toLayer:field], visible));
        }
        HARNESS_CHECK(sizes > 0 && sizes <= 6);
        printf("PASS: %lu drawable sizes over 318 layouts\n", (unsigned long)sizes);
<<<<<<< HEAD
        checkPreparation(field);
=======
        field.frame = CGRectMake(0, 0, 358, 236);
        field.visibleRect = CGRectMake(0, 0, 358, 844);
        [field layoutIfNeeded];
        HARNESS_CHECK(CGRectEqualToRect(gpu.visibleRect, CGRectMake(0, 0, 358, 236)));
        field.frame = CGRectMake(0, 0, 358, 480);
        [field layoutIfNeeded];
        HARNESS_CHECK(CGRectEqualToRect(gpu.visibleRect, CGRectMake(0, 0, 358, 480)));
        checkPreviewPixels(gpu);
        SGRFluidLayer *cold = [SGRFluidLayer layer];
        cold.frame = CGRectMake(0, 0, 200, 200);
        [cold layoutIfNeeded];
        gpu = (id)cold.sublayers.firstObject;
        // A shader compilation that never delivers a usable pipeline.
        [gpu setValue:@NO forKey:@"ready"];
        checkPreparation(cold);
        HARNESS_CHECK(!gpu.hasPresentedCover && !gpu.rendering);
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
        SGRSetFluidRenderer(SGRFluidRendererLight);
        preparations.lastObject();
        drainMain();
        HARNESS_CHECK(gpu.superlayer == nil);
    }
    return 0;
}
