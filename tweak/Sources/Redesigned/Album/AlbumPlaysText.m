// Presentation shared by the two count sources; unknown remote counts never become zeroes.
#import "Album.h"

@interface SGRAlbumCountFormat : NSObject
+ (NSString *)formatCount:(uint64_t)count;
@end

static NSString *countText(uint64_t plays) {
    return [@"⏵︎ " stringByAppendingString:[SGRAlbumCountFormat formatCount:plays]];
}

NSString *SGRAlbumPlaysText(NSUInteger plays) {
    return plays ? countText(plays) : nil;
}

NSString *SGRAlbumSpotifyPlaysText(NSNumber *plays) {
    return plays ? countText(plays.unsignedLongLongValue) : nil;
}
