// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "SGPortLockQuality.h"
// iOS asks for artwork while the app is backgrounded. Prepare an opaque local movie while active;
// no MediaPlayer request handler ever starts Metal. Serialize jobs and publish only complete files.
#import "SGPortRenderer.h"
#import "SGPortPerformance.h"
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import <AVFoundation/AVFoundation.h>
#import "Core/SGFileHash.h"

enum { kSeconds = 6 };
static NSProgress *sg_current;

void SGShaderPortCancelLockClip(void) {
    SGPortCancelPreparation(sg_current);
    sg_current = nil;
}

static BOOL writeMovie(NSURL *url, NSProgress *job, SGPortRenderer *renderer, SGPortFrame frame) {
    AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:url fileType:AVFileTypeMPEG4 error:nil];
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{
        AVVideoCodecKey: AVVideoCodecTypeH264, AVVideoWidthKey: @(SGPortLockVideoWidth), AVVideoHeightKey: @(SGPortLockVideoHeight),
        AVVideoCompressionPropertiesKey: @{AVVideoAverageBitRateKey: @(SGPortLockMovieBitRate), AVVideoMaxKeyFrameIntervalKey: @(SGPortLockVideoFPS)}
    }];
    AVAssetWriterInputPixelBufferAdaptor *adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:input sourcePixelBufferAttributes:@{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferMetalCompatibilityKey: @YES,
            (id)kCVPixelBufferIOSurfacePropertiesKey: @{},
            (id)kCVPixelBufferWidthKey: @(SGPortLockVideoWidth), (id)kCVPixelBufferHeightKey: @(SGPortLockVideoHeight)
        }];
    if (![writer canAddInput:input]) return NO;
    [writer addInput:input];
    if (![writer startWriting]) return NO;
    [writer startSessionAtSourceTime:kCMTimeZero];
    double deadline = CACurrentMediaTime() + 30;
    CVMetalTextureCacheRef cache = NULL;
    NSDictionary *attributes = @{(id)kCVMetalTextureUsage: @(MTLTextureUsageRenderTarget)};
    BOOL ok = adaptor.pixelBufferPool && CVMetalTextureCacheCreate(NULL, NULL, renderer.device,
        (__bridge CFDictionaryRef)attributes, &cache) == kCVReturnSuccess;
    for (int i = 0; i < SGPortLockVideoFPS * kSeconds && ok; i++) @autoreleasepool {
        while (!input.readyForMoreMediaData && writer.status == AVAssetWriterStatusWriting &&
               !job.cancelled && CACurrentMediaTime() < deadline) [NSThread sleepForTimeInterval:.002];
        if (job.cancelled || SGCloverPaused() || CACurrentMediaTime() >= deadline || writer.status != AVAssetWriterStatusWriting) {
            ok = NO;
            break;
        }
        frame.index = i;
        frame.delta = 1.f / SGPortLockVideoFPS;
        frame.time = (float)i / SGPortLockVideoFPS;
        frame.motion = frame.sinceTrackChange = frame.time;
        CVPixelBufferRef pixels = NULL;
        if (CVPixelBufferPoolCreatePixelBuffer(NULL, adaptor.pixelBufferPool, &pixels) != kCVReturnSuccess) {
            ok = NO;
            break;
        }
        CVMetalTextureRef surface = NULL;
        ok = CVMetalTextureCacheCreateTextureFromImage(NULL, cache, pixels, NULL,
             MTLPixelFormatBGRA8Unorm, SGPortLockVideoWidth, SGPortLockVideoHeight, 0, &surface) == kCVReturnSuccess;
        if (ok) {
            id<MTLCommandBuffer> command = job.cancelled ? nil : [renderer draw:frame into:CVMetalTextureGetTexture(surface) opaque:YES];
            ok = command != nil;
            if (ok) {
                [command commit];
                [command waitUntilCompleted];
                ok = command.status == MTLCommandBufferStatusCompleted;
                if (!ok) SGLog(@"shader port: movie GPU error: %@", command.error);
            }
            CFRelease(surface);
            if (ok && !job.cancelled) ok = [adaptor appendPixelBuffer:pixels withPresentationTime:CMTimeMake(i, SGPortLockVideoFPS)];
        }
        CVPixelBufferRelease(pixels);
    }
    if (cache) CFRelease(cache);
    if (!ok || job.cancelled) { [writer cancelWriting]; return NO; }
    [input markAsFinished];
    [writer endSessionAtSourceTime:CMTimeMake(kSeconds, 1)];
    dispatch_semaphore_t finished = dispatch_semaphore_create(0);
    [writer finishWritingWithCompletionHandler:^{ dispatch_semaphore_signal(finished); }];
    if (dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC))) {
        [writer cancelWriting];
        return NO;
    }
    return writer.status == AVAssetWriterStatusCompleted;
}

void SGShaderPortLockClip(SGPortShader *shader, SGShaderPortFeed *feed, BOOL allowRender, void (^done)(NSURL *file)) {
    SGShaderPortCancelLockClip();
    SGPortFrame frame = SGPortSnapshot(CGSizeMake(SGPortLockVideoWidth, SGPortLockVideoHeight), 1);
    // A repeatable loop, not a second playback clock. Cache by track, shader and visual inputs.
    frame.position = 0;
    frame.playing = YES;
    frame.rate = 1;
    BOOL active = allowRender && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
                  !SGCloverPaused();
    shader.clipStatus = active ? SGL(@"clover.lock.preparing_clip", @"Preparing clip…") : SGL(@"clover.lock.cache", @"Checking cache…");
    NSProgress *work = sg_current = [NSProgress discreteProgressWithTotalUnitCount:1];
    NSMutableString *key = [NSMutableString stringWithFormat:@"shader-v3:%dx%d:%d:%d\n", SGPortLockVideoWidth, SGPortLockVideoHeight, SGPortLockVideoFPS, kSeconds];
    if (shader.builtInPrism) {
        [key appendFormat:@"%@\n", shader.identifier];
    } else {
        [key appendFormat:@"%@\n%@\n%@\n%g:%d\n%@:%@:%@:%@:%d:%@\n",
            feed.trackURI, feed.labels, shader.identifier, frame.duration, frame.reduceMotion,
            feed.accent, feed.color0, feed.color1, feed.color2, feed.artwork != nil, feed.artworkID];
        for (SGPortShaderParam *param in shader.params) [key appendFormat:@"%lu:%a\n", (unsigned long)param.slot, param.value];
    }
    void (^finish)(NSURL *, NSString *) = ^(NSURL *file, NSString *problem) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (work != sg_current || work.cancelled) return;
            sg_current = nil;
            if (problem) shader.problem = problem;
            shader.clipStatus = file ? SGL(@"clover.lock.clip", @"Clip ready") : active ? SGL(@"clover.lock.clip_failed", @"Clip failed") : SGL(@"clover.lock.foreground", @"Waiting for foreground");
            SGLog(@"shader port: lock %@: %@", shader.identifier,
                  file ? @"clip ready" : problem ?: (active ? @"movie failed" : @"waiting for foreground"));
            done(file);
        });
    };
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        for (NSNumber *slot in [shader.imageFiles.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            if (work.cancelled) return;
            NSString *digest = SGFileSHA256(shader.imageFiles[slot]);
            if (!digest) { finish(nil, nil); return; }
            [key appendFormat:@"asset:%@:%@\n", slot, digest];
        }
        if (work.cancelled) return;
        [key appendString:shader.source];
        NSURL *file = SGMotionMadeFile(key);
        __block NSString *problem;
        SGMotionMakeFile(file, NO, ^BOOL(NSURL *stage) {
            if (work.cancelled) return NO;
            if (!active || SGCloverPaused()) { SGPortSkipPreparation(); return NO; }
            SGPortRenderer *renderer = [[SGPortRenderer alloc] initWithShader:shader job:work];
            if (!renderer || work.cancelled) return NO;
            if (renderer.problem) {
                if (renderer.failure == SGPortFailurePermanent) problem = renderer.problem;
                return NO;
            }
            if (!shader.builtInPrism) [renderer takeFeed:feed];
            return writeMovie(stage, work, renderer, frame) && !work.cancelled;
        }, ^(BOOL ready) { finish(ready ? file : nil, problem); });
    });
}
