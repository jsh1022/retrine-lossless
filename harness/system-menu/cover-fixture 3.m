#import "Shared/AnimatedArtwork/SGAlbumCovers.h"
#import "../harness-fail.h"

UIColor *SGRAccent(void) { return UIColor.systemGreenColor; }
UIColor *SGRSecondary(void) { return UIColor.secondaryLabelColor; }
UIColor *SGRTertiary(void) { return UIColor.tertiaryLabelColor; }
const CGFloat SGRRadiusThumb = 6;
UIViewController *SGTopController(void) { return nil; }
NSDictionary *SGAlbumCoverChoice(NSString *uri, NSError **error) { return nil; }
BOOL SGAlbumCoverRemove(NSString *uri, NSError **error) { HARNESS_FAIL(@"unexpected cover removal"); }
void SGAlbumCoverEditions(NSString *artist, NSString *album, void (^done)(NSArray *)) { HARNESS_FAIL(@"unexpected editions request"); }
@implementation SGAlbumCoverEdit
+ (instancetype)beginForAlbum:(NSString *)uri { HARNESS_FAIL(@"unexpected cover edit"); }
- (void)cancel {}
- (void)importProvider:(NSItemProvider *)provider typeIdentifier:(NSString *)type done:(void (^)(NSError *))done {}
- (void)selectEdition:(NSDictionary *)row done:(void (^)(NSError *))done {}
@end
