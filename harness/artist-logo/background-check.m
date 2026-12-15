#import "../harness-fail.h"
#import "../artist-artwork/photo-fixtures.h"
#import "SGArtistLogoMedia.h"
#import "SGArtistLogos.h"

static NSURL *root;
NSURL *SGDataRoot(NSSearchPathDirectory directory) { return root; }
static NSString *const uri = @"spotify:artist:0000000000000000000001";
static SGArtistLogoEdit *snapshot(void) {
    SGArtistLogoEdit *edit = [SGArtistLogoEdit beginForArtist:uri error:nil];
    HARNESS_CHECK(edit);
    return edit;
}

static void checkSaved(NSData *original) {
    SGArtistLogoEdit *on = snapshot();
    SGArtistLogoRead(on, ^(UIImage *cut, NSError *error) {
        HARNESS_CHECK(!error && cut && on.trimRect.size.width < 1 && on.trimRect.size.width > 0);
        SGArtistLogoAdjustments a = on.adjustments;
        a.removeBackground = NO;
        HARNESS_CHECK([on saveAdjustments:a error:nil]);
        SGArtistLogoRead(snapshot(), ^(UIImage *off, NSError *why) {
            HARNESS_CHECK(!why && [UIImagePNGRepresentation(off) isEqual:original]);
            CFRunLoopStop(CFRunLoopGetMain());
        });
    });
}

int main(int argc, char **argv) { @autoreleasepool {
    root = [NSURL fileURLWithFileSystemRepresentation:argv[1] isDirectory:YES relativeToURL:nil];
    NSURL *file = [root URLByAppendingPathComponent:@"input.png"];
    HARNESS_CHECK([UIImagePNGRepresentation(largeFacePhoto()) writeToURL:file atomically:YES]);
    CGRect full = CGRectMake(0,0,1,1);
    UIImage *blank = photo(^(CGContextRef c, CGFloat side){ paint(c, CGRectMake(0,0,side,side), 1,1,1); });
    NSProgress *obsolete = SGArtistLogoPreviewForeground(blank, full, ^(UIImage *image, CGRect ink){
        HARNESS_FAIL(@"Cancelled selection overwrote the new preview");
    });
    dispatch_semaphore_t queued = dispatch_semaphore_create(0);
    SGArtistLogoPerformMedia(^{ dispatch_semaphore_signal(queued); });
    HARNESS_CHECK(!dispatch_semaphore_wait(queued, dispatch_time(DISPATCH_TIME_NOW, 30*NSEC_PER_SEC)));
    [obsolete cancel];
    SGArtistLogoPreviewForeground(blank, full, ^(UIImage *image, CGRect ink){
        HARNESS_CHECK(image == blank && CGRectEqualToRect(ink,full));
        [snapshot() importFile:file progress:nil done:^(NSError *error){
            HARNESS_CHECK(!error);
            SGArtistLogoEdit *edit = snapshot();
            SGArtistLogoRead(edit, ^(UIImage *before, NSError *why){
                HARNESS_CHECK(before && !why);
                NSData *original = UIImagePNGRepresentation(before);
                SGArtistLogoAdjustments a = edit.adjustments;
                a.removeBackground = YES;
                HARNESS_CHECK([edit saveAdjustments:a error:nil]);
                checkSaved(original);
            });
        }];
    });
    HARNESS_CHECK(CFRunLoopRunInMode(kCFRunLoopDefaultMode, 60, false) == kCFRunLoopRunStopped);
    puts("[harness] PASS foreground, fallback, restored master and cancelled selection");
    return 0;
}}
