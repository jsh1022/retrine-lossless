#import "Shared/AnimatedArtwork/SGArtistLogos.h"
#import "../harness-fail.h"

dispatch_block_t artistEditReadAdmitted;
static void readForEditor(SGArtistLogoEdit *edit, void (^done)(UIImage *, CGRect, NSError *)) {
    SGArtistLogoReadOriginal(edit, ^(UIImage *image, CGRect originalInkRect, NSError *error) {
        dispatch_block_t admitted = artistEditReadAdmitted;
        artistEditReadAdmitted = nil;
        if (image && admitted) admitted();
        done(image, originalInkRect, error);
    });
}

#define SGArtistLogoReadOriginal readForEditor
@implementation SGArtistLogoEdit (EditorWriteFixture)
- (BOOL)workerRemove:(NSError **)error {
    HARNESS_CHECK(!NSThread.isMainThread);
    return [self remove:error];
}
- (BOOL)workerSaveAdjustments:(SGArtistLogoAdjustments)a error:(NSError **)error {
    HARNESS_CHECK(!NSThread.isMainThread);
    return [self saveAdjustments:a error:error];
}
@end
#define remove workerRemove
#define saveAdjustments workerSaveAdjustments
#ifdef HARNESS_EDITOR_SOURCE
#import HARNESS_EDITOR_SOURCE
#else
#import "Redesigned/Artist/ArtistLogoEditor.m"
#endif
