// Renders the lock screen's Fluid artwork through the tweak's own SGFluidClip.m and reads the file back
// with AVFoundation: its length, its size, its codec and frames, that the field moves, that the loop has
// no seam, and that the cover sits sharp in the middle. The first frame is kept beside it as a PNG to look
// at. Exits 1 on any failure. The player clip's failure recovery is checked by recovery-check.sh, which
// compiles the policy out of Redesigned/Player/PlayerMotion.x.
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Shared/AnimatedArtwork/SGFluidClip.h"
#import "Shared/LockScreenLyrics/SGLyricsClip.h"
#import "Shared/LyricsBackground/LyricsBackground.h"

static int failures;

static void check(BOOL ok, NSString *what) {
    printf("  %s %s\n", ok ? "ok  " : "FAIL", what.UTF8String);
    if (!ok) failures++;
}

// A stand-in cover: two colored halves and a light disc in the middle.
static CGImageRef newCover(void) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(NULL, 640, 640, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGContextSetRGBFillColor(context, 0.9, 0.3, 0.2, 1);
    CGContextFillRect(context, CGRectMake(0, 0, 640, 320));
    CGContextSetRGBFillColor(context, 0.2, 0.4, 0.9, 1);
    CGContextFillRect(context, CGRectMake(0, 320, 640, 320));
    CGContextSetRGBFillColor(context, 0.95, 0.9, 0.7, 1);
    CGContextFillEllipseInRect(context, CGRectMake(200, 200, 240, 240));
    CGImageRef cover = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return cover;
}

static CGImageRef newImageAt(NSString *path) {
    CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
    if (!source) return NULL;
    CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    return image;
}

static void savePNG(CGImageRef image, NSURL *url) {
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL((__bridge CFURLRef)url, (__bridge CFStringRef)UTTypePNG.identifier, 1, NULL);
    CGImageDestinationAddImage(destination, image, NULL);
    CGImageDestinationFinalize(destination);
    CFRelease(destination);
}

// RGBA bytes of an image, rows from the top.
static NSData *pixelsOf(CGImageRef image, size_t *width, size_t *height) {
    *width = CGImageGetWidth(image);
    *height = CGImageGetHeight(image);
    NSMutableData *data = [NSMutableData dataWithLength:*width * *height * 4];
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(data.mutableBytes, *width, *height, 8, *width * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context, CGRectMake(0, 0, *width, *height), image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return data;
}

// The mean difference of two images' channels, out of 255, over a band of rows (shares from the top) and
// columns, so the cover in the middle can be left out of what the field is judged by.
static double difference(CGImageRef a, CGImageRef b, CGFloat fromY, CGFloat toY, CGFloat fromX, CGFloat toX) {
    size_t w, h, w2, h2;
    NSData *pa = pixelsOf(a, &w, &h), *pb = pixelsOf(b, &w2, &h2);
    if (w != w2 || h != h2) return 255;
    const uint8_t *x = pa.bytes, *y = pb.bytes;
    double sum = 0;
    size_t count = 0;
    for (size_t row = (size_t)(fromY * h); row < (size_t)(toY * h); row++) {
        for (size_t column = (size_t)(fromX * w); column < (size_t)(toX * w); column++) {
            size_t i = (row * w + column) * 4;
            sum += abs(x[i] - y[i]) + abs(x[i + 1] - y[i + 1]) + abs(x[i + 2] - y[i + 2]);
            count += 3;
        }
    }
    return count ? sum / count : 255;
}

// The color at a point, given as shares from the top left.
static void colourAt(CGImageRef image, CGFloat sx, CGFloat sy, int rgb[3]) {
    size_t w, h;
    NSData *data = pixelsOf(image, &w, &h);
    const uint8_t *p = (const uint8_t *)data.bytes + ((size_t)(sy * h) * w + (size_t)(sx * w)) * 4;
    for (int i = 0; i < 3; i++) rgb[i] = p[i];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *here = [[NSString stringWithUTF8String:argv[0]] stringByDeletingLastPathComponent];
        NSURL *out = [NSURL fileURLWithPath:[here stringByAppendingPathComponent:@"clips"] isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:out withIntermediateDirectories:YES attributes:nil error:nil];
        CGImageRef cover = argc > 1 ? newImageAt([NSString stringWithUTF8String:argv[1]]) : newCover();
        CGSize size = SGFluidClipSize(1206);
        check(CGSizeEqualToSize(size, CGSizeMake(576, 768)),
              [NSString stringWithFormat:@"fluid raster capped at %.0fx%.0f for native 1206px width", size.width, size.height]);
        check(CGSizeEqualToSize(SGLyricsClipSize(1206), CGSizeMake(1200, 1600)),
              @"lyric clip raster stays full native 1200x1600");
        CGImageRef backdrop = SGLyricsBackgroundCreate(cover, size,
            (SGLyricsBackgroundStyle){SGLyricsBackgroundCover, .45, 20, 0x18181B});
        NSURL *url = [out URLByAppendingPathComponent:@"fluid.mp4"];
        // A previous run's clip would make the first write collide; only the second write is meant to.
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        printf("fluid.mp4\n");
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        BOOL written = SGFluidClipWrite(url, backdrop, size, nil);
        double encodeMs = (CFAbsoluteTimeGetCurrent() - start) * 1000;
        check(written, [NSString stringWithFormat:@"written in %.0f ms", encodeMs]);
        check(!SGFluidClipWrite([out URLByAppendingPathComponent:@"none.mp4"], NULL, size, nil), @"no cover, no clip");
        if (!written) return 1;
        NSData *completed = [NSData dataWithContentsOfURL:url];
        check(!SGFluidClipWrite(url, backdrop, SGLyricsClipSize(192), nil) &&
              [[NSData dataWithContentsOfURL:url] isEqual:completed] &&
              ![NSFileManager.defaultManager fileExistsAtPath:[url URLByAppendingPathExtension:@"partial"].path],
              @"failed fallback publish preserves the existing clip and removes its partial");

        // Mid-encode cancellation: stops after a few frames, returns NO promptly, leaves no published or partial file.
        NSURL *cancelledURL = [out URLByAppendingPathComponent:@"cancelled.mp4"];
        [NSFileManager.defaultManager removeItemAtURL:cancelledURL error:nil];
        __block int polls = 0;
        CFAbsoluteTime cancelStart = CFAbsoluteTimeGetCurrent();
        BOOL cancelledWrite = SGFluidClipWrite(cancelledURL, backdrop, size, ^BOOL {
            return ++polls <= 3;
        });
        double cancelMs = (CFAbsoluteTimeGetCurrent() - cancelStart) * 1000;
        check(!cancelledWrite && polls <= 6
              && ![NSFileManager.defaultManager fileExistsAtPath:cancelledURL.path]
              && ![NSFileManager.defaultManager fileExistsAtPath:[cancelledURL URLByAppendingPathExtension:@"partial"].path],
              [NSString stringWithFormat:@"cancelled mid-encode in %.0f ms after %d checks with no published file", cancelMs, polls]);

        NSNumber *bytes = nil;
        [url getResourceValue:&bytes forKey:NSURLFileSizeKey error:nil];
        printf("  %.0f KB\n", bytes.doubleValue / 1024);

        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
        AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
        check(track != nil, @"has a video track");
        if (!track) return 1;
        double seconds = CMTimeGetSeconds(asset.duration);
        check(fabs(seconds - 4) < 0.05, [NSString stringWithFormat:@"lasts %.3f s (want 4)", seconds]);
        check(CGSizeEqualToSize(track.naturalSize, size) && fabs(size.height / size.width - 4.0 / 3) < 0.02,
              [NSString stringWithFormat:@"is %.0fx%.0f, 3:4", track.naturalSize.width, track.naturalSize.height]);
        FourCharCode codec = CMFormatDescriptionGetMediaSubType((__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject);
        check(codec == kCMVideoCodecType_H264, @"is H.264");
        AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
        AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
        [reader addOutput:output];
        [reader startReading];
        int samples = 0;
        CMSampleBufferRef sample;
        while ((sample = [output copyNextSampleBuffer])) {
            if (CMSampleBufferGetNumSamples(sample)) samples++;
            CFRelease(sample);
        }
        check(samples == 120, [NSString stringWithFormat:@"holds %d frames (want 120, 4 s at 30)", samples]);

        AVAssetImageGenerator *generator = [AVAssetImageGenerator assetImageGeneratorWithAsset:asset];
        generator.requestedTimeToleranceBefore = generator.requestedTimeToleranceAfter = kCMTimeZero;
        CGImageRef first = [generator copyCGImageAtTime:kCMTimeZero actualTime:NULL error:nil];
        CGImageRef second = [generator copyCGImageAtTime:CMTimeMake(1, 30) actualTime:NULL error:nil];
        CGImageRef middle = [generator copyCGImageAtTime:CMTimeMake(60, 30) actualTime:NULL error:nil];
        CGImageRef last = [generator copyCGImageAtTime:CMTimeMake(119, 30) actualTime:NULL error:nil];
        check(first && second && middle && last, @"frames read back");
        if (first && second && middle && last) {
            savePNG(first, [url URLByAppendingPathExtension:@"png"]);
            savePNG(middle, [[out URLByAppendingPathComponent:@"fluid-middle"] URLByAppendingPathExtension:@"png"]);
            // Measured against the preview, which is the loop's start drawn exactly, over the field in the top
            // quarter, clear of the cover: H.264 alone puts a decoded frame a little over 2 of 255 off it.
            CGImageRef preview = SGFluidClipFrame(backdrop, size);
            double toFirst = difference(preview, first, 0.2, 0.8, 0, 1), toSecond = difference(preview, second, 0.2, 0.8, 0, 1);
            double toLast = difference(preview, last, 0.2, 0.8, 0, 1), toMiddle = difference(preview, middle, 0.2, 0.8, 0, 1);
            check(toMiddle > toFirst + 0.5, [NSString stringWithFormat:@"the selected background breathes (%.2f of 255)", toMiddle]);
            check(toFirst < 4, [NSString stringWithFormat:@"the preview is the clip's first frame (%.2f of 255 apart)", toFirst]);
            // The last frame is one step before the start as the second is one step after it: no seam.
            check(toLast < toSecond + 0.5, [NSString stringWithFormat:@"no seam where it loops (the last frame %.2f from the start, the second %.2f)", toLast, toSecond]);
            // The cover stays where it is, sharp: its middle is the stand-in's light disc, and it does not move.
            double still = difference(first, middle, 0.38, 0.52, 0.35, 0.65);
            check(still < 2, [NSString stringWithFormat:@"the cover holds still (%.2f of 255)", still]);
            if (argc <= 1) {
                int rgb[3];
                colourAt(first, 0.5, 0.45, rgb);
                check(abs(rgb[0] - 133) < 5 && abs(rgb[1] - 126) < 5 && abs(rgb[2] - 98) < 5,
                      [NSString stringWithFormat:@"the selected cover has 45%% darkening (%d, %d, %d)", rgb[0], rgb[1], rgb[2]]);
            }
            CGImageRelease(preview);
        }
        CGImageRelease(first);
        CGImageRelease(second);
        CGImageRelease(middle);
        CGImageRelease(last);

        // Verify lyric clips remain unchanged at 15 fps (60 frames over 4 s).
        CGSize lyricSize = SGLyricsClipSize(192);
        CGImageRef lyricBackdrop = SGLyricsBackgroundCreate(cover, lyricSize,
            (SGLyricsBackgroundStyle){SGLyricsBackgroundCover, .45, 20, 0x18181B});
        NSURL *lyricURL = [out URLByAppendingPathComponent:@"lyric.mp4"];
        [NSFileManager.defaultManager removeItemAtURL:lyricURL error:nil];
        BOOL lyricWritten = SGLyricsClipWrite(lyricURL, lyricBackdrop, @"Line", nil, @"Next", lyricSize, SGLyricsClipAnimated);
        int lyricSamples = 0;
        if (lyricWritten) {
            AVURLAsset *lyricAsset = [AVURLAsset URLAssetWithURL:lyricURL options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @YES}];
            AVAssetTrack *lyricTrack = [lyricAsset tracksWithMediaType:AVMediaTypeVideo].firstObject;
            AVAssetReader *lyricReader = [AVAssetReader assetReaderWithAsset:lyricAsset error:nil];
            AVAssetReaderTrackOutput *lyricOut = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:lyricTrack outputSettings:nil];
            [lyricReader addOutput:lyricOut];
            [lyricReader startReading];
            CMSampleBufferRef s;
            while ((s = [lyricOut copyNextSampleBuffer])) {
                if (CMSampleBufferGetNumSamples(s)) lyricSamples++;
                CFRelease(s);
            }
        }
        check(lyricWritten && lyricSamples == 60,
              [NSString stringWithFormat:@"lyric animated clip unchanged at %d frames (want 60, 4 s at 15)", lyricSamples]);
        CGImageRelease(lyricBackdrop);

        CGImageRelease(cover);
        CGImageRelease(backdrop);
        printf("%s, clips in %s\n", failures ? "FAILED" : "all passed", out.path.UTF8String);
        return failures ? 1 : 0;
    }
}
