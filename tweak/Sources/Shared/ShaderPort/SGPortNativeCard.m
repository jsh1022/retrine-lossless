// Portions adapted from SpyGdev/Clover, commit c259ed9d9b3ccd7a41011f5e074bc5ec5693838c (GPL-3.0).
#import "SGPortNativeCard.h"
#import "SGPortLockQuality.h"
#import "Core/SGCore.h"

@implementation SGPortNativeCard {
    SGPortCardDrawing *_drawing;
}

- (instancetype)initWithStyle:(NSDictionary *)style cover:(UIImage *)cover dimArtwork:(BOOL)dimArtwork
                        title:(NSString *)title artist:(NSString *)artist album:(NSString *)album {
    if ((self = [super init])) {
        _cover = cover;
        _dimArtwork = dimArtwork;
        NSURL *fonts = [SGResourceBundle().resourceURL URLByAppendingPathComponent:@"CloverShaders/Fonts" isDirectory:YES];
        _drawing = [[SGPortCardDrawing alloc] initWithStyle:style dimArtwork:dimArtwork cover:^CGImageRef{
            // Most covers already have upright CGImage backing. Normalize
            // other orientations once on the worker, only when requested.
            UIImage *upright = cover;
            if (cover && (cover.imageOrientation != UIImageOrientationUp || !cover.CGImage) &&
                cover.size.width > 0 && cover.size.height > 0) {
                CGFloat factor = MIN(1,(CGFloat)SGPortLockVideoHeight/MAX(cover.size.width,cover.size.height));
                CGSize size = CGSizeMake(MAX(1,round(cover.size.width*factor)),MAX(1,round(cover.size.height*factor)));
                UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
                format.scale = 1;
                format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
                UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
                upright = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                    [cover drawInRect:(CGRect){CGPointZero,size}];
                }];
            }
            return upright.CGImage ? CGImageRetain(upright.CGImage) : NULL;
        } title:title artist:artist album:album fontsURL:fonts];
    }
    return self;
}

- (BOOL)coverOnly { return _drawing.coverOnly; }

- (SGPortCardImageRequest)requestForIdentifier:(NSString *)identifier cue:(SGPortCardCueText *)cue {
    __weak SGPortCardDrawing *weak = _drawing;
    return ^(BOOL (^current)(void), void (^reply)(UIImage *)) {
        SGPortCardDrawing *drawing = weak;
        if (!drawing) { reply(nil); return; }
        [drawing requestCue:cue identifier:identifier current:current reply:^(CGImageRef image) {
            reply(image ? [UIImage imageWithCGImage:image] : nil);
        }];
    };
}
@end
