#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import <objc/runtime.h>

NSString *SGFixtureAlbum;
NSURL *SGFixtureStill;
NSURL *SGAlbumCoverStillURL(NSString *uri) { return [uri isEqual:SGFixtureAlbum] ? SGFixtureStill : nil; }
NSString *SGAlbumCoverStillToken(NSString *uri) { return SGAlbumCoverStillURL(uri).lastPathComponent; }
BOOL SGAlbumCoverHasStills(void) { return SGFixtureStill != nil; }
NSArray *SGAlbumCoverMetadataKeys(NSDictionary *metadata) {
    NSString *url = metadata[@"image_xlarge_url"] ?: metadata[@"image_url"];
    return [url hasPrefix:@"spotify:image:ab67616d"] && url.length == 54 ? @[[url substringFromIndex:url.length - 24]] : @[];
}
NSString *SGAlbumCoverImageKey(id value) {
    NSString *url = [value isKindOfClass:NSURL.class] ? [value absoluteString] : value;
    if (![url isKindOfClass:NSString.class]) return nil;
    for (NSString *prefix in @[@"spotify:image:", @"https://i.scdn.co/image/"]) {
        if ([url hasPrefix:prefix]) {
            NSString *identifier = [url substringFromIndex:prefix.length];
            if (identifier.length == 40 && [identifier hasPrefix:@"ab67616d"]) return [identifier substringFromIndex:16];
        }
    }
    return nil;
}
#ifndef SG_FIXTURE_REAL_OVERLAY
static char fixtureDigestKey;
void SGFixtureTag(UIImage *image, NSString *digest) { objc_setAssociatedObject(image, &fixtureDigestKey, digest, OBJC_ASSOCIATION_COPY); }
NSString *SGAlbumCoverDigest(UIImage *image) { return objc_getAssociatedObject(image, &fixtureDigestKey); }
void SGAlbumCoverMarkOwnedImageView(UIImageView *view) {}
static char fixtureOverlayKey;
void SGAlbumCoverObserveOverlay(UIImageView *view, void (^changed)(UIImage *)) {
    objc_setAssociatedObject(view, &fixtureOverlayKey, changed, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
void SGAlbumCoverBindHost(UIImageView *view, NSString *owner, NSString *album) {
    void (^changed)(UIImage *) = objc_getAssociatedObject(view, &fixtureOverlayKey);
    if (changed) {
        NSURL *url = SGAlbumCoverStillURL(album);
        changed(url ? [UIImage imageWithContentsOfFile:url.path] : nil);
    }
}
#else
void SGAlbumCoverListRequested(void) {}
@interface SPTImageLoaderImplementation : NSObject
@property(nonatomic, readonly) id delegate;
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)start context:(id)context;
@end
@implementation SPTImageLoaderImplementation
- (void)dispatchSuccessCallbackWithImage:(UIImage *)image forURL:(NSURL *)url startTime:(id)start context:(id)context {}
@end
void SGFixtureTag(UIImage *image, NSString *digest) {
    NSURL *url = [NSURL URLWithString:[@"spotify:image:ab67616d0000b273" stringByAppendingString:digest]];
    [[SPTImageLoaderImplementation new] dispatchSuccessCallbackWithImage:image forURL:url startTime:nil context:nil];
}
#endif
void SGAlbumCoverObserveMetadata(NSString *uri, NSDictionary *metadata) {}
